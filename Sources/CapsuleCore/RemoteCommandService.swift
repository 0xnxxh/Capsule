import Foundation
import NIOCore
@preconcurrency import NIOSSH

public actor RemoteCommandService {
    private struct Operation {
        let connection: SSHConnectionBox
        let race: SSHOperationRace<RemoteCommandResult>
    }

    private var operations: [UUID: Operation] = [:]
    private var peakOperations = 0

    public init() {}

    public func execute(
        request: RemoteCommandExecutionRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data? = nil,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteCommandResult {
        let authentication = try SSHConnectionRuntime.makeAuthentication(
            host: request.host,
            credential: credential,
            unsavedPassphrase: unsavedPassphrase,
            knownHost: knownHost
        )
        guard !Task.isCancelled else { throw CapsuleError.operationCancelled }
        guard operations[request.id] == nil else {
            throw CapsuleError.connectionFailed(.transport)
        }

        let connection = SSHConnectionBox()
        let race = SSHOperationRace<RemoteCommandResult>()
        let operation = Operation(connection: connection, race: race)
        operations[request.id] = operation
        peakOperations = max(peakOperations, operations.count)

        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    race.install(continuation)
                    let worker = Task {
                        do {
                            let result = try await self.perform(
                                request: request,
                                authentication: authentication,
                                knownHost: knownHost,
                                connection: connection
                            )
                            race.resolve(.success(result))
                        } catch {
                            race.resolve(.failure(error))
                        }
                    }
                    let timeout = Task {
                        do {
                            try await Task.sleep(
                                for: .seconds(request.timeoutSeconds)
                            )
                        } catch {
                            return
                        }
                        await self.cancelOperation(
                            requestID: request.id,
                            operation: operation,
                            reason: .timeout
                        )
                    }
                    race.track([worker, timeout])
                }
            } onCancel: {
                Task {
                    await self.cancelOperation(
                        requestID: request.id,
                        operation: operation,
                        reason: .user
                    )
                }
            }
        } catch is CancellationError {
            throw CapsuleError.operationCancelled
        } catch {
            if Task.isCancelled { throw CapsuleError.operationCancelled }
            throw error
        }
    }

    public func cancel(requestID: UUID) async {
        guard let operation = operations[requestID] else { return }
        await cancelOperation(
            requestID: requestID,
            operation: operation,
            reason: .user
        )
    }

    public func cancelAll() async {
        let activeOperations = operations
        for (requestID, operation) in activeOperations {
            await cancelOperation(
                requestID: requestID,
                operation: operation,
                reason: .user
            )
        }
    }

    public func activity() -> RemoteCommandActivity {
        RemoteCommandActivity(
            activeOperations: operations.count,
            transportChannels: operations.values.filter(
                \.connection.hasTransportChannel
            ).count,
            sessionChannels: operations.values.filter(
                \.connection.hasSessionChannel
            ).count,
            peakOperations: peakOperations
        )
    }

    private func cancelOperation(
        requestID: UUID,
        operation: Operation,
        reason: CancellationReason
    ) async {
        await operation.connection.cancelAndWait(reason)
        if operations[requestID]?.connection === operation.connection {
            operations.removeValue(forKey: requestID)
        }
        switch reason {
        case .timeout:
            operation.race.resolve(.failure(CapsuleError.operationTimedOut))
        case .user:
            operation.race.resolve(.failure(CapsuleError.operationCancelled))
        }
    }

    private func perform(
        request: RemoteCommandExecutionRequest,
        authentication: SSHAuthenticationBox,
        knownHost: KnownHostRecord?,
        connection: SSHConnectionBox
    ) async throws -> RemoteCommandResult {
        defer {
            if operations[request.id]?.connection === connection {
                operations.removeValue(forKey: request.id)
            }
        }
        try SSHConnectionRuntime.throwIfCancelled(connection)
        let startedAt = ContinuousClock.now
        let channel = try await SSHConnectionRuntime.connect(
            host: request.host,
            authentication: authentication,
            knownHost: knownHost,
            timeoutSeconds: request.timeoutSeconds,
            connection: connection
        )

        do {
            let output = try await executeCommand(
                request: request,
                on: channel,
                connection: connection
            )
            await connection.closeAndWait()
            let result = RemoteCommandResult(
                requestID: request.id,
                standardOutput: output.standardOutput,
                standardError: output.standardError,
                exitStatus: output.exitStatus,
                durationMilliseconds: startedAt.duration(to: .now)
                    .capsuleMilliseconds
            )
            guard result.exitStatus == 0 else {
                throw CapsuleError.remoteCommandRemoteExit(result)
            }
            return result
        } catch {
            await connection.closeAndWait()
            if let reason = connection.cancellationReason {
                throw SSHConnectionRuntime.cancellationError(for: reason)
            }
            throw SSHConnectionRuntime.map(error, fallbackStage: .transport)
        }
    }

    private func executeCommand(
        request: RemoteCommandExecutionRequest,
        on channel: Channel,
        connection: SSHConnectionBox
    ) async throws -> RemoteCommandCapturedOutput {
        let childChannel = try await channel.eventLoop.flatSubmit {
            let sshHandler: NIOSSHHandler
            do {
                sshHandler = try channel.pipeline.syncOperations.handler(
                    type: NIOSSHHandler.self
                )
            } catch {
                return channel.eventLoop.makeFailedFuture(error)
                    as EventLoopFuture<Channel>
            }
            let channelPromise = channel.eventLoop.makePromise(of: Channel.self)
            sshHandler.createChannel(
                channelPromise,
                channelType: .session
            ) { child, _ in
                child.pipeline.addHandler(
                    RemoteCommandOutputHandler(
                        eventLoop: child.eventLoop,
                        policy: request.outputPolicy
                    )
                )
            }
            return channelPromise.futureResult
        }.get()
        connection.setSessionChannel(childChannel)
        let outputHandler = try await childChannel.pipeline.handler(
            type: RemoteCommandOutputHandler.self
        ).get()
        try await childChannel.triggerUserOutboundEvent(
            SSHChannelRequestEvent.ExecRequest(
                command: request.command,
                wantReply: true
            )
        ).get()
        return try await outputHandler.result.get()
    }
}
