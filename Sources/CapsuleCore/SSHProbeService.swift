import Citadel
import Crypto
import Foundation
import NIOCore
import NIOPosix
@preconcurrency import NIOSSH

public actor SSHProbeService: SSHProbing {
    private var activeConnections: [UUID: SSHConnectionBox] = [:]
    private var peakOperations = 0

    public init() {}

    public func probe(
        host: Host,
        credential: CredentialSecret,
        unsavedPassphrase: Data? = nil,
        knownHost: KnownHostRecord?,
        timeoutSeconds: Int
    ) async throws -> HostSnapshot {
        try validateInput(
            host: host,
            credential: credential,
            unsavedPassphrase: unsavedPassphrase,
            knownHost: knownHost,
            timeoutSeconds: timeoutSeconds
        )
        guard !Task.isCancelled else { throw CapsuleError.operationCancelled }
        let operationID = UUID()
        let connection = SSHConnectionBox()
        let race = ProbeRace()
        activeConnections[operationID] = connection
        peakOperations = max(peakOperations, activeConnections.count)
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
                        await self.cancelOperation(
                            operationID: operationID,
                            connection: connection,
                            reason: .timeout
                        )
                        race.resolve(.failure(CapsuleError.operationTimedOut))
                    }
                    race.track([worker, timeout])
                }
            } onCancel: {
                Task {
                    await self.cancelOperation(
                        operationID: operationID,
                        connection: connection,
                        reason: .user
                    )
                    race.resolve(.failure(CapsuleError.operationCancelled))
                }
            }
        } catch is CancellationError {
            throw CapsuleError.operationCancelled
        } catch {
            if Task.isCancelled {
                throw CapsuleError.operationCancelled
            }
            throw error
        }
    }

    public func cancelAll() async {
        let connections = activeConnections
        for (identifier, connection) in connections {
            await cancelOperation(
                operationID: identifier,
                connection: connection,
                reason: .user
            )
        }
    }

    private func cancelOperation(
        operationID: UUID,
        connection: SSHConnectionBox,
        reason: CancellationReason
    ) async {
        await connection.cancelAndWait(reason)
        if activeConnections[operationID] === connection {
            activeConnections.removeValue(forKey: operationID)
        }
    }

    private func validateInput(
        host: Host,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?,
        timeoutSeconds: Int
    ) throws {
        try HostValidator.validateConnection(host)
        guard (1...60).contains(timeoutSeconds) else {
            throw CapsuleError.invalidProbeTimeout
        }
        guard knownHost == nil || knownHost?.hostID == host.id else {
            throw CapsuleError.knownHostMismatch
        }
        let validationSecret: CredentialSecret
        switch credential {
        case .password:
            guard unsavedPassphrase == nil else {
                throw CapsuleError.authenticationFailed
            }
            validationSecret = credential
        case .privateKey(let key, let savedPassphrase):
            validationSecret = .privateKey(
                key,
                savedPassphrase: savedPassphrase ?? unsavedPassphrase
            )
        }
        try CredentialValidation.validate(validationSecret)
    }

    public func activity() async -> SSHProbeActivity {
        SSHProbeActivity(
            activeOperations: activeConnections.count,
            transportChannels: activeConnections.values.filter(\.hasTransportChannel).count,
            sessionChannels: activeConnections.values.filter(\.hasSessionChannel).count,
            peakOperations: peakOperations
        )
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
        defer {
            if activeConnections[operationID] === connection {
                activeConnections.removeValue(forKey: operationID)
            }
        }
        try throwIfCancelled(connection)
        let authentication = SSHAuthenticationBox(try authenticationMethod(
            username: host.username,
            credential: credential,
            unsavedPassphrase: unsavedPassphrase
        ))
        let startedAt = ContinuousClock.now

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
            await connection.closeAndWait()
            if let reason = connection.cancellationReason {
                throw cancellationError(for: reason)
            }
            throw map(error, fallbackStage: .tcp)
        }
        let latency = startedAt.duration(to: .now).capsuleMilliseconds

        do {
            let output = try await executeProbe(on: channel, connection: connection)
            await connection.closeAndWait()
            return try LinuxProbeParser.parse(
                Data(output.readableBytesView),
                hostID: host.id,
                latencyMilliseconds: latency
            )
        } catch {
            await connection.closeAndWait()
            if let reason = connection.cancellationReason {
                throw cancellationError(for: reason)
            }
            throw map(error, fallbackStage: .probe)
        }
    }

    private func executeProbe(
        on channel: Channel,
        connection: SSHConnectionBox
    ) async throws -> ByteBuffer {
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
        connection.setSessionChannel(childChannel)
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

    private func cancellationError(for reason: CancellationReason) -> CapsuleError {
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
                throw CapsuleError.authenticationFailed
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
                throw CapsuleError.unsupportedPrivateKey
            }
        }
    }

    private func map(
        _ error: Error,
        fallbackStage: RemoteFailureStage
    ) -> CapsuleError {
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
        } else if let capsule = error as? CapsuleError {
            capsule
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
            .connectionFailed(fallbackStage)
        }
    }
}
