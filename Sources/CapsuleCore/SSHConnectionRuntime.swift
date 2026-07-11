import Citadel
import Crypto
import Darwin
import Foundation
import NIOCore
import NIOPosix
@preconcurrency import NIOSSH

enum SSHConnectionRuntime {
    static func makeAuthentication(
        host: Host,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) throws -> SSHAuthenticationBox {
        try HostValidator.validateConnection(host)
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
        return SSHAuthenticationBox(
            try authenticationMethod(
                username: host.username,
                credential: credential,
                unsavedPassphrase: unsavedPassphrase
            )
        )
    }

    static func connect(
        host: Host,
        authentication: SSHAuthenticationBox,
        knownHost: KnownHostRecord?,
        timeoutSeconds: Int,
        keepalivePolicy: TerminalKeepalivePolicy? = nil,
        maximumPacketSize: Int? = nil,
        connection: SSHConnectionBox
    ) async throws -> Channel {
        do {
            var bootstrap = ClientBootstrap(
                group: MultiThreadedEventLoopGroup.singleton
            )
            .connectTimeout(.seconds(Int64(timeoutSeconds)))
            .channelInitializer { channel in
                var configuration = SSHClientConfiguration(
                    userAuthDelegate: authentication.method,
                    serverAuthDelegate: HostKeyValidator(expected: knownHost)
                )
                if let maximumPacketSize {
                    configuration.maximumPacketSize = maximumPacketSize
                }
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
            if let keepalivePolicy {
                bootstrap = bootstrap
                    .channelOption(
                        ChannelOptions.socketOption(.so_keepalive),
                        value: 1
                    )
                    .channelOption(
                        ChannelOptions.tcpOption(
                            NIOBSDSocket.Option(rawValue: TCP_KEEPALIVE)
                        ),
                        value: SocketOptionValue(keepalivePolicy.idleSeconds)
                    )
                    .channelOption(
                        ChannelOptions.tcpOption(
                            NIOBSDSocket.Option(rawValue: TCP_KEEPINTVL)
                        ),
                        value: SocketOptionValue(keepalivePolicy.intervalSeconds)
                    )
                    .channelOption(
                        ChannelOptions.tcpOption(
                            NIOBSDSocket.Option(rawValue: TCP_KEEPCNT)
                        ),
                        value: SocketOptionValue(keepalivePolicy.probeCount)
                    )
            }
            let channel = try await bootstrap
                .connect(host: host.hostname, port: host.port)
            .get()
            connection.setChannel(channel)
            try throwIfCancelled(connection)
            let handshake = try await channel.pipeline.handler(
                type: SSHHandshakeHandler.self
            ).get()
            try await handshake.authenticated.get()
            try throwIfCancelled(connection)
            return channel
        } catch {
            await connection.closeAndWait()
            if let reason = connection.cancellationReason {
                throw cancellationError(for: reason)
            }
            throw map(error, fallbackStage: .tcp)
        }
    }

    static func throwIfCancelled(_ connection: SSHConnectionBox) throws {
        guard let reason = connection.cancellationReason else { return }
        throw cancellationError(for: reason)
    }

    static func maximumPacketSize(
        for policy: TerminalStreamPolicy
    ) -> Int {
        _ = policy
        return 128 * 1_024
    }

    static func cancellationError(for reason: CancellationReason) -> CapsuleError {
        switch reason {
        case .timeout: .operationTimedOut
        case .user: .operationCancelled
        }
    }

    static func map(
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

    private static func authenticationMethod(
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
            do {
                let key = try Curve25519.Signing.PrivateKey(
                    sshEd25519: data,
                    decryptionKey: savedPassphrase ?? unsavedPassphrase
                )
                return .ed25519(username: username, privateKey: key)
            } catch {
                throw CapsuleError.unsupportedPrivateKey
            }
        }
    }
}
