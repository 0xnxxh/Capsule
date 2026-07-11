import Foundation

public protocol RemoteDockerExecuting: Sendable {
    func execute(
        request: RemoteDockerReadRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerReadResult
    func execute(
        request: RemoteDockerMutationRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerMutationRemoteResult
    func cancel(requestID: UUID) async
    func cancelAll() async
    func activity() async -> RemoteDockerActivity
}

public extension RemoteDockerExecuting {
    func execute(
        request: RemoteDockerMutationRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerMutationRemoteResult {
        throw RemoteDockerFailure.invalidRequest
    }
}

public actor RemoteDockerService {
    private let adapter: RemoteDockerAdapter
    private let executor: any RemoteCommandExecuting

    public init(
        adapter: RemoteDockerAdapter = RemoteDockerAdapter(),
        executor: any RemoteCommandExecuting = RemoteCommandService()
    ) {
        self.adapter = adapter
        self.executor = executor
    }

    public func execute(
        request: RemoteDockerReadRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data? = nil,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerReadResult {
        let rendered = try adapter.render(request)
        let commandRequest = try RemoteCommandExecutionRequest(
            id: request.id,
            host: request.host,
            command: rendered.command,
            displayCommand: rendered.command,
            timeoutSeconds: request.timeoutSeconds,
            outputPolicy: rendered.outputPolicy,
            riskLevel: .low,
            allowedEnvironments: [request.host.environment],
            source: .manual,
            operationSummary: "Read remote Docker/Compose state",
            requiresElevatedConfirmation: false
        )
        do {
            let result = try await executor.execute(
                request: commandRequest,
                credential: credential,
                unsavedPassphrase: unsavedPassphrase,
                knownHost: knownHost
            )
            return try adapter.parse(
                request,
                result: result,
                sampledAt: request.sampledAt
            )
        } catch let error as RemoteDockerFailure {
            throw error
        } catch let error as CapsuleError {
            throw map(error, operation: request.operation)
        } catch is CancellationError {
            throw RemoteDockerFailure.ssh(.operationCancelled)
        } catch {
            throw RemoteDockerFailure.ssh(.connectionFailed(.transport))
        }
    }

    public func execute(
        request: RemoteDockerMutationRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data? = nil,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerMutationRemoteResult {
        guard !Task.isCancelled else {
            throw RemoteDockerMutationExecutionFailure(
                failure: .ssh(.operationCancelled),
                dispatchState: .notDispatched
            )
        }
        let commandRequest: RemoteCommandExecutionRequest
        do {
            let rendered = try adapter.render(request)
            commandRequest = try RemoteCommandExecutionRequest(
                id: request.id,
                host: request.host,
                command: rendered.command,
                displayCommand: rendered.command,
                timeoutSeconds: request.timeoutSeconds,
                outputPolicy: rendered.outputPolicy,
                riskLevel: .high,
                allowedEnvironments: [request.host.environment],
                source: .manual,
                operationSummary: "Mutate remote Docker/Compose state",
                requiresElevatedConfirmation: false
            )
        } catch let failure as RemoteDockerFailure {
            throw RemoteDockerMutationExecutionFailure(
                failure: failure,
                dispatchState: .notDispatched
            )
        } catch let error as CapsuleError {
            throw RemoteDockerMutationExecutionFailure(
                failure: .ssh(error),
                dispatchState: .notDispatched
            )
        }
        do {
            let result = try await executor.execute(
                request: commandRequest,
                credential: credential,
                unsavedPassphrase: unsavedPassphrase,
                knownHost: knownHost
            )
            return try mutationResult(request: request, result: result)
        } catch let error as CapsuleError {
            if case .remoteCommandRemoteExit(let result) = error {
                return try mutationResult(request: request, result: result)
            }
            throw RemoteDockerMutationExecutionFailure(
                failure: .ssh(error),
                dispatchState: error.mutationDispatchState
            )
        } catch is CancellationError {
            throw RemoteDockerMutationExecutionFailure(
                failure: .ssh(.operationCancelled),
                dispatchState: .outcomeUnknown
            )
        } catch let error as RemoteDockerFailure {
            throw RemoteDockerMutationExecutionFailure(
                failure: error,
                dispatchState: .outcomeUnknown
            )
        } catch {
            throw RemoteDockerMutationExecutionFailure(
                failure: .ssh(.connectionFailed(.transport)),
                dispatchState: .outcomeUnknown
            )
        }
    }

    public func cancel(requestID: UUID) async {
        await executor.cancel(requestID: requestID)
    }

    public func cancelAll() async {
        await executor.cancelAll()
    }

    public func activity() async -> RemoteDockerActivity {
        let activity = await executor.activity()
        return RemoteDockerActivity(
            activeOperations: activity.activeOperations,
            transportChannels: activity.transportChannels,
            sessionChannels: activity.sessionChannels,
            peakOperations: activity.peakOperations
        )
    }

    private func map(
        _ error: CapsuleError,
        operation: RemoteDockerReadOperation
    ) -> RemoteDockerFailure {
        guard case .remoteCommandRemoteExit(let result) = error else {
            return .ssh(error)
        }
        let evidence = (result.standardError + "\n" + result.standardOutput).lowercased()
        if result.exitStatus == 127
            || evidence.contains("docker: not found")
            || evidence.contains("docker: command not found") {
            return .binaryMissing
        }
        if evidence.contains("permission denied")
            || evidence.contains("permission denied while trying to connect") {
            return .permissionDenied
        }
        if evidence.contains("cannot connect to the docker daemon")
            || evidence.contains("is the docker daemon running")
            || evidence.contains("failed to connect to the docker api") {
            return .daemonUnavailable
        }
        if evidence.contains("unknown flag")
            || evidence.contains("unknown command")
            || evidence.contains("is not a docker command") {
            if case .composeVersion = operation {
                return .composeUnavailable
            }
            return .unsupportedOutput
        }
        if case .composeVersion = operation {
            return .unsupportedVersion
        }
        return .ssh(error)
    }

    private func mutationResult(
        request: RemoteDockerMutationRequest,
        result: RemoteCommandResult
    ) throws -> RemoteDockerMutationRemoteResult {
        guard request.id == result.requestID else {
            throw RemoteDockerFailure.requestMismatch
        }
        return RemoteDockerMutationRemoteResult(
            requestID: request.id,
            hostID: request.hostID,
            standardOutput: result.standardOutput,
            standardError: result.standardError,
            exitStatus: result.exitStatus,
            durationMilliseconds: result.durationMilliseconds
        )
    }
}

private extension CapsuleError {
    var mutationDispatchState: RemoteDockerMutationDispatchState {
        switch remoteCommandFailureCategory {
        case .authentication, .trust, .credential, .validation, .persistence:
            .notDispatched
        case .nonZeroExit, .timeout, .cancellation, .transport, .outputLimit,
             .encoding, .missingExitStatus:
            .outcomeUnknown
        }
    }
}

extension RemoteDockerService: RemoteDockerExecuting {}
