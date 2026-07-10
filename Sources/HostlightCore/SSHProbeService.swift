import Citadel
import Crypto
import Foundation
import NIOConcurrencyHelpers
import NIOCore
import NIOPosix
@preconcurrency import NIOSSH

private enum TrustValidationError: Error, Sendable {
    case required(HostKeyPresentation)
    case changed(previous: HostKeyPresentation, presented: HostKeyPresentation)
}

private final class HostKeyValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private let expected: KnownHostRecord?

    init(expected: KnownHostRecord?) {
        self.expected = expected
    }

    func validateHostKey(
        hostKey: NIOSSHPublicKey,
        validationCompletePromise: EventLoopPromise<Void>
    ) {
        let presented = Self.presentation(for: hostKey)
        guard let expected else {
            validationCompletePromise.fail(TrustValidationError.required(presented))
            return
        }
        guard expected.openSSHKey == presented.openSSHKey else {
            let previous = HostKeyPresentation(
                algorithm: expected.algorithm,
                openSSHKey: expected.openSSHKey,
                fingerprint: expected.fingerprint
            )
            validationCompletePromise.fail(
                TrustValidationError.changed(previous: previous, presented: presented)
            )
            return
        }
        validationCompletePromise.succeed(())
    }

    private static func presentation(for key: NIOSSHPublicKey) -> HostKeyPresentation {
        let openSSHKey = String(openSSHPublicKey: key)
        let fields = openSSHKey.split(separator: " ")
        let algorithm = fields.first.map(String.init) ?? "unknown"
        let fingerprint: String
        if fields.count >= 2, let blob = Data(base64Encoded: String(fields[1])) {
            fingerprint = "SHA256:" + Data(SHA256.hash(data: blob))
                .base64EncodedString()
                .replacingOccurrences(of: "=", with: "")
        } else {
            fingerprint = "invalid"
        }
        return HostKeyPresentation(
            algorithm: algorithm,
            openSSHKey: openSSHKey,
            fingerprint: fingerprint
        )
    }
}

private final class SSHHandshakeHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = Any

    let authenticated: EventLoopFuture<Void>
    private let promise: EventLoopPromise<Void>
    private var completed = false

    init(eventLoop: EventLoop) {
        let promise = eventLoop.makePromise(of: Void.self)
        self.promise = promise
        self.authenticated = promise.futureResult
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is UserAuthSuccessEvent {
            complete(.success(()))
        }
        context.fireUserInboundEventTriggered(event)
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        complete(.failure(error))
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        complete(.failure(ChannelError.eof))
        context.fireChannelInactive()
    }

    private func complete(_ result: Result<Void, Error>) {
        guard !completed else { return }
        completed = true
        promise.completeWith(result)
    }
}

private final class ProbeOutputHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData

    let result: EventLoopFuture<ByteBuffer>
    private let promise: EventLoopPromise<ByteBuffer>
    private let maximumBytes: Int
    private var output = ByteBuffer()
    private var completed = false

    init(eventLoop: EventLoop, maximumBytes: Int) {
        let promise = eventLoop.makePromise(of: ByteBuffer.self)
        self.promise = promise
        self.result = promise.futureResult
        self.maximumBytes = maximumBytes
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let channelData = unwrapInboundIn(data)
        guard case .byteBuffer(var bytes) = channelData.data else { return }

        switch channelData.type {
        case .channel:
            guard output.readableBytes + bytes.readableBytes <= maximumBytes else {
                complete(.failure(HostlightError.probeOutputTooLarge))
                context.close(promise: nil)
                return
            }
            output.writeBuffer(&bytes)
        case .stdErr:
            complete(.failure(HostlightError.connectionFailed(.probe)))
            context.close(promise: nil)
        default:
            break
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case let status as SSHChannelRequestEvent.ExitStatus where status.exitStatus != 0:
            complete(.failure(HostlightError.connectionFailed(.probe)))
        case is ChannelFailureEvent:
            complete(.failure(HostlightError.connectionFailed(.probe)))
        default:
            context.fireUserInboundEventTriggered(event)
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        complete(.failure(error))
        context.close(promise: nil)
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        complete(.success(output))
    }

    private func complete(_ result: Result<ByteBuffer, Error>) {
        guard !completed else { return }
        completed = true
        promise.completeWith(result)
    }
}

private enum CancellationReason: Sendable {
    case timeout
    case user
}

private final class SSHConnectionBox: @unchecked Sendable {
    private struct State {
        var channel: Channel?
        var cancellationReason: CancellationReason?
    }

    private let state = NIOLockedValueBox(State())

    var cancellationReason: CancellationReason? {
        state.withLockedValue { $0.cancellationReason }
    }

    func setChannel(_ channel: Channel) {
        let shouldClose = state.withLockedValue { state in
            state.channel = channel
            return state.cancellationReason != nil
        }
        if shouldClose {
            channel.close(promise: nil)
        }
    }

    func cancel(_ reason: CancellationReason) {
        let channel = state.withLockedValue { state in
            if state.cancellationReason == nil {
                state.cancellationReason = reason
            }
            return state.channel
        }
        channel?.close(promise: nil)
    }

    func close() {
        let channel = state.withLockedValue { $0.channel }
        channel?.close(promise: nil)
    }
}

private final class ProbeRace: @unchecked Sendable {
    private struct State {
        var continuation: CheckedContinuation<HostSnapshot, Error>?
        var tasks: [Task<Void, Never>] = []
        var result: Result<HostSnapshot, Error>?
    }

    private let state = NIOLockedValueBox(State())

    func install(_ continuation: CheckedContinuation<HostSnapshot, Error>) {
        let result: Result<HostSnapshot, Error>? = state.withLockedValue { state in
            if let result = state.result {
                return result
            }
            state.continuation = continuation
            return nil
        }
        if let result {
            continuation.resume(with: result)
        }
    }

    func track(_ tasks: [Task<Void, Never>]) {
        let shouldCancel = state.withLockedValue { state in
            guard state.result == nil else { return true }
            state.tasks = tasks
            return false
        }
        if shouldCancel {
            tasks.forEach { $0.cancel() }
        }
    }

    func resolve(_ result: Result<HostSnapshot, Error>) {
        let completion = state.withLockedValue { state -> (
            CheckedContinuation<HostSnapshot, Error>?,
            [Task<Void, Never>]
        )? in
            guard state.result == nil else { return nil }
            state.result = result
            let completion = (state.continuation, state.tasks)
            state.continuation = nil
            state.tasks = []
            return completion
        }
        guard let completion else { return }
        completion.0?.resume(with: result)
        completion.1.forEach { $0.cancel() }
    }
}

public actor SSHProbeService {
    private var activeConnections: [UUID: SSHConnectionBox] = [:]

    public init() {}

    public func probe(
        host: Host,
        credential: CredentialSecret,
        unsavedPassphrase: Data? = nil,
        knownHost: KnownHostRecord?,
        timeoutSeconds: Int
    ) async throws -> HostSnapshot {
        let operationID = UUID()
        let connection = SSHConnectionBox()
        let race = ProbeRace()
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    race.install(continuation)
                    let worker = Task {
                        do {
                            let snapshot = try await self.performProbe(
                                operationID: operationID,
                                host: host,
                                credential: credential,
                                unsavedPassphrase: unsavedPassphrase,
                                knownHost: knownHost,
                                timeoutSeconds: timeoutSeconds,
                                connection: connection
                            )
                            race.resolve(.success(snapshot))
                        } catch {
                            race.resolve(.failure(error))
                        }
                    }
                    let timeout = Task {
                        do {
                            try await Task.sleep(for: .seconds(timeoutSeconds))
                        } catch {
                            return
                        }
                        connection.cancel(.timeout)
                        race.resolve(.failure(HostlightError.operationTimedOut))
                    }
                    race.track([worker, timeout])
                }
            } onCancel: {
                connection.cancel(.user)
                race.resolve(.failure(HostlightError.operationCancelled))
            }
        } catch is CancellationError {
            throw HostlightError.operationCancelled
        } catch {
            if Task.isCancelled {
                throw HostlightError.operationCancelled
            }
            throw error
        }
    }

    public func cancelAll() async {
        let identifiers = Array(activeConnections.keys)
        for identifier in identifiers {
            activeConnections[identifier]?.cancel(.user)
        }
    }

    private func performProbe(
        operationID: UUID,
        host: Host,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?,
        timeoutSeconds: Int,
        connection: SSHConnectionBox
    ) async throws -> HostSnapshot {
        let authentication = SSHAuthenticationBox(try authenticationMethod(
            username: host.username,
            credential: credential,
            unsavedPassphrase: unsavedPassphrase
        ))
        let startedAt = ContinuousClock.now
        activeConnections[operationID] = connection

        let channel: Channel
        do {
            channel = try await ClientBootstrap(group: MultiThreadedEventLoopGroup.singleton)
                .connectTimeout(.seconds(Int64(timeoutSeconds)))
                .channelInitializer { channel in
                    let configuration = SSHClientConfiguration(
                        userAuthDelegate: authentication.method,
                        serverAuthDelegate: HostKeyValidator(expected: knownHost)
                    )
                    let sshHandler = NIOSSHHandler(
                        role: .client(configuration),
                        allocator: channel.allocator,
                        inboundChildChannelInitializer: nil
                    )
                    do {
                        try channel.pipeline.syncOperations.addHandlers(
                            sshHandler,
                            SSHHandshakeHandler(eventLoop: channel.eventLoop)
                        )
                        return channel.eventLoop.makeSucceededVoidFuture()
                    } catch {
                        return channel.eventLoop.makeFailedFuture(error)
                    }
                }
                .connect(host: host.hostname, port: host.port)
                .get()
            connection.setChannel(channel)
            try throwIfCancelled(connection)
            let handshake = try await channel.pipeline.handler(type: SSHHandshakeHandler.self).get()
            try await handshake.authenticated.get()
            try throwIfCancelled(connection)
        } catch {
            connection.close()
            activeConnections.removeValue(forKey: operationID)
            if let reason = connection.cancellationReason {
                throw cancellationError(for: reason)
            }
            throw map(error)
        }
        let latency = startedAt.duration(to: .now).hostlightMilliseconds

        do {
            let output = try await executeProbe(on: channel)
            try await channel.close()
            activeConnections.removeValue(forKey: operationID)
            return try LinuxProbeParser.parse(
                Data(output.readableBytesView),
                hostID: host.id,
                latencyMilliseconds: latency
            )
        } catch {
            try? await channel.close()
            activeConnections.removeValue(forKey: operationID)
            if let reason = connection.cancellationReason {
                throw cancellationError(for: reason)
            }
            throw map(error)
        }
    }

    private func executeProbe(on channel: Channel) async throws -> ByteBuffer {
        let childChannel = try await channel.eventLoop.flatSubmit {
            let sshHandler: NIOSSHHandler
            do {
                sshHandler = try channel.pipeline.syncOperations.handler(
                    type: NIOSSHHandler.self
                )
            } catch {
                return channel.eventLoop.makeFailedFuture(error) as EventLoopFuture<Channel>
            }
            let channelPromise = channel.eventLoop.makePromise(of: Channel.self)
            sshHandler.createChannel(channelPromise, channelType: .session) { child, _ in
                child.pipeline.addHandler(
                    ProbeOutputHandler(
                        eventLoop: child.eventLoop,
                        maximumBytes: LinuxProbeDefinition.maximumOutputBytes
                    )
                )
            }
            return channelPromise.futureResult
        }.get()
        let outputHandler = try await childChannel.pipeline.handler(type: ProbeOutputHandler.self).get()
        let request = SSHChannelRequestEvent.ExecRequest(
            command: LinuxProbeDefinition.command,
            wantReply: true
        )
        try await childChannel.triggerUserOutboundEvent(request).get()
        return try await outputHandler.result.get()
    }

    private func throwIfCancelled(_ connection: SSHConnectionBox) throws {
        guard let reason = connection.cancellationReason else { return }
        throw cancellationError(for: reason)
    }

    private func cancellationError(for reason: CancellationReason) -> HostlightError {
        switch reason {
        case .timeout: .operationTimedOut
        case .user: .operationCancelled
        }
    }

    private func authenticationMethod(
        username: String,
        credential: CredentialSecret,
        unsavedPassphrase: Data?
    ) throws -> SSHAuthenticationMethod {
        switch credential {
        case .password(let password):
            guard let value = String(data: password, encoding: .utf8) else {
                throw HostlightError.authenticationFailed
            }
            return .passwordBased(username: username, password: value)
        case .privateKey(let data, let savedPassphrase):
            let passphrase = savedPassphrase ?? unsavedPassphrase
            do {
                let key = try Curve25519.Signing.PrivateKey(
                    sshEd25519: data,
                    decryptionKey: passphrase
                )
                return .ed25519(username: username, privateKey: key)
            } catch {
                throw HostlightError.unsupportedPrivateKey
            }
        }
    }

    private func map(_ error: Error) -> HostlightError {
        if let trust = error as? TrustValidationError {
            switch trust {
            case .required(let presentation): .trustRequired(presentation)
            case .changed(let previous, let presented): .hostKeyChanged(
                previous: previous,
                presented: presented
            )
            }
        } else if error is CancellationError {
            .operationCancelled
        } else if let hostlight = error as? HostlightError {
            hostlight
        } else if let client = error as? SSHClientError {
            switch client {
            case .allAuthenticationOptionsFailed, .unsupportedPasswordAuthentication,
                 .unsupportedPrivateKeyAuthentication, .unsupportedHostBasedAuthentication:
                .authenticationFailed
            case .channelCreationFailed:
                .connectionFailed(.handshake)
            }
        } else if error is InvalidHostKey {
            .connectionFailed(.knownHost)
        } else {
            .connectionFailed(.tcp)
        }
    }
}
