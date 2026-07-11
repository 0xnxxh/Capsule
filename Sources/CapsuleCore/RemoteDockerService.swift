import Foundation

public protocol RemoteDockerExecuting: Sendable {
    func execute(
        request: RemoteDockerReadRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerReadResult
    func cancel(requestID: UUID) async
    func cancelAll() async
    func activity() async -> RemoteDockerActivity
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
}

extension RemoteDockerService: RemoteDockerExecuting {}
