import Crypto
import Foundation
import NIOConcurrencyHelpers
import NIOCore
@preconcurrency import NIOSSH

enum TrustValidationError: Error, Sendable {
    case required(HostKeyPresentation)
    case changed(previous: HostKeyPresentation, presented: HostKeyPresentation)
}

final class HostKeyValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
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
            validationCompletePromise.fail(
                TrustValidationError.changed(
                    previous: HostKeyPresentation(
                        algorithm: expected.algorithm,
                        openSSHKey: expected.openSSHKey,
                        fingerprint: expected.fingerprint
                    ),
                    presented: presented
                )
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

final class SSHHandshakeHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = Any

    let authenticated: EventLoopFuture<Void>
    private let promise: EventLoopPromise<Void>
    private var completed = false

    init(eventLoop: EventLoop) {
        let promise = eventLoop.makePromise(of: Void.self)
        self.promise = promise
        authenticated = promise.futureResult
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is UserAuthSuccessEvent { complete(.success(())) }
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

final class ProbeOutputHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData

    let result: EventLoopFuture<ByteBuffer>
    private let promise: EventLoopPromise<ByteBuffer>
    private var accumulator: ProbeOutputAccumulator
    private var completed = false

    init(eventLoop: EventLoop, maximumBytes: Int) {
        let promise = eventLoop.makePromise(of: ByteBuffer.self)
        self.promise = promise
        result = promise.futureResult
        accumulator = ProbeOutputAccumulator(maximumBytes: maximumBytes)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let channelData = unwrapInboundIn(data)
        guard case .byteBuffer(let bytes) = channelData.data else { return }
        apply(context: context) {
            switch channelData.type {
            case .channel: try accumulator.appendStdout(Data(bytes.readableBytesView))
            case .stdErr: try accumulator.receiveStderr(Data(bytes.readableBytesView))
            default: break
            }
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case let status as SSHChannelRequestEvent.ExitStatus:
            apply(context: context) { try accumulator.receiveExitStatus(status.exitStatus) }
        case is ChannelFailureEvent:
            complete(.failure(CapsuleError.connectionFailed(.probe)))
        default:
            context.fireUserInboundEventTriggered(event)
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        complete(.failure(error))
        context.close(promise: nil)
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        do {
            let data = try accumulator.finish()
            var buffer = context.channel.allocator.buffer(capacity: data.count)
            buffer.writeBytes(data)
            complete(.success(buffer))
        } catch {
            complete(.failure(error))
        }
    }

    private func apply(context: ChannelHandlerContext, operation: () throws -> Void) {
        do {
            try operation()
        } catch {
            complete(.failure(error))
            context.close(promise: nil)
        }
    }

    private func complete(_ result: Result<ByteBuffer, Error>) {
        guard !completed else { return }
        completed = true
        promise.completeWith(result)
    }
}

enum CancellationReason: Sendable {
    case timeout
    case user
}

final class SSHConnectionBox: @unchecked Sendable {
    private struct State {
        var transportChannel: Channel?
        var sessionChannel: Channel?
        var cancellationReason: CancellationReason?
    }

    private let state = NIOLockedValueBox(State())

    var cancellationReason: CancellationReason? {
        state.withLockedValue { $0.cancellationReason }
    }

    var hasTransportChannel: Bool {
        state.withLockedValue { $0.transportChannel != nil }
    }

    var hasSessionChannel: Bool {
        state.withLockedValue { $0.sessionChannel != nil }
    }

    func setChannel(_ channel: Channel) {
        set(channel, keyPath: \.transportChannel)
    }

    func setSessionChannel(_ channel: Channel) {
        set(channel, keyPath: \.sessionChannel)
    }

    func cancelAndWait(_ reason: CancellationReason) async {
        let channels = channelsForCancellation(reason)
        if let session = channels.0 { try? await session.close().get() }
        if let transport = channels.1 { try? await transport.close().get() }
    }

    func closeAndWait() async {
        let channels = state.withLockedValue { ($0.sessionChannel, $0.transportChannel) }
        if let session = channels.0 { try? await session.close().get() }
        if let transport = channels.1 { try? await transport.close().get() }
    }

    private func set(_ channel: Channel, keyPath: WritableKeyPath<State, Channel?>) {
        let shouldClose = state.withLockedValue { state in
            state[keyPath: keyPath] = channel
            return state.cancellationReason != nil
        }
        if shouldClose { channel.close(promise: nil) }
    }

    private func channelsForCancellation(
        _ reason: CancellationReason
    ) -> (Channel?, Channel?) {
        state.withLockedValue { state in
            if state.cancellationReason == nil { state.cancellationReason = reason }
            return (state.sessionChannel, state.transportChannel)
        }
    }
}

final class ProbeRace: @unchecked Sendable {
    private struct State {
        var continuation: CheckedContinuation<HostSnapshot, Error>?
        var tasks: [Task<Void, Never>] = []
        var result: Result<HostSnapshot, Error>?
    }

    private let state = NIOLockedValueBox(State())

    func install(_ continuation: CheckedContinuation<HostSnapshot, Error>) {
        let result = state.withLockedValue { state -> Result<HostSnapshot, Error>? in
            if let result = state.result { return result }
            state.continuation = continuation
            return nil
        }
        if let result { continuation.resume(with: result) }
    }

    func track(_ tasks: [Task<Void, Never>]) {
        let shouldCancel = state.withLockedValue { state in
            guard state.result == nil else { return true }
            state.tasks = tasks
            return false
        }
        if shouldCancel { tasks.forEach { $0.cancel() } }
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
