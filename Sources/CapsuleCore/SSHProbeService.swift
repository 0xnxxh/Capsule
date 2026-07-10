import Foundation
import NIOCore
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
        guard (1...60).contains(timeoutSeconds) else {
            throw CapsuleError.invalidProbeTimeout
        }
        let authentication = try SSHConnectionRuntime.makeAuthentication(
            host: host,
            credential: credential,
            unsavedPassphrase: unsavedPassphrase,
            knownHost: knownHost
        )
        guard !Task.isCancelled else { throw CapsuleError.operationCancelled }
        let operationID = UUID()
        let connection = SSHConnectionBox()
        let race = SSHOperationRace<HostSnapshot>()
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
                                authentication: authentication,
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
        authentication: SSHAuthenticationBox,
        connection: SSHConnectionBox
    ) async throws -> HostSnapshot {
        defer {
            if activeConnections[operationID] === connection {
                activeConnections.removeValue(forKey: operationID)
            }
        }
        try SSHConnectionRuntime.throwIfCancelled(connection)
        let startedAt = ContinuousClock.now

        let channel = try await SSHConnectionRuntime.connect(
            host: host,
            authentication: authentication,
            knownHost: knownHost,
            timeoutSeconds: timeoutSeconds,
            connection: connection
        )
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
                throw SSHConnectionRuntime.cancellationError(for: reason)
            }
            throw SSHConnectionRuntime.map(error, fallbackStage: .probe)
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

}
