import Foundation

public protocol RemoteCommandExecuting: Sendable {
    func execute(
        request: RemoteCommandExecutionRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteCommandResult
    func cancel(requestID: UUID) async
    func cancelAll() async
    func activity() async -> RemoteCommandActivity
}

extension RemoteCommandService: RemoteCommandExecuting {}

public protocol RemoteCommandMetadataStoring: Sendable {
    func currentDocument() async -> MetadataDocument
    func knownHost(for hostID: UUID) async -> KnownHostRecord?
    func appendAudit(_ record: AuditRecord) async throws
}

extension MetadataStore: RemoteCommandMetadataStoring {}

public actor RemoteCommandCoordinator {
    private let store: any RemoteCommandMetadataStoring
    private let vault: EncryptedCredentialVault
    private let executor: any RemoteCommandExecuting
    private var activeRequestIDs: Set<UUID> = []
    private var cancelledRequestIDs: Set<UUID> = []
    private var completionWaiters: [
        UUID: [CheckedContinuation<Void, Never>]
    ] = [:]

    public init(
        store: any RemoteCommandMetadataStoring,
        vault: EncryptedCredentialVault,
        executor: any RemoteCommandExecuting
    ) {
        self.store = store
        self.vault = vault
        self.executor = executor
    }

    public func execute(
        request: RemoteCommandExecutionRequest,
        confirmation: RemoteCommandConfirmation,
        unsavedPassphrase: Data? = nil
    ) async throws -> RemoteCommandExecutionOutcome {
        try RemoteCommandConfirmation.validate(
            request: request,
            confirmation: confirmation
        )
        guard activeRequestIDs.insert(request.id).inserted else {
            throw CapsuleError.connectionFailed(.transport)
        }
        defer { finishExecution(requestID: request.id) }

        let context = try await loadContext(
            request: request,
            unsavedPassphrase: unsavedPassphrase
        )
        try throwIfCancelled(requestID: request.id)
        try await store.appendAudit(startAudit(for: request))
        let startedAt = ContinuousClock.now

        let terminal: RemoteCommandTerminalOutcome
        if cancelledRequestIDs.contains(request.id) {
            terminal = .failed(.operationCancelled)
        } else {
            terminal = await executeRemote(
                request: request,
                context: context,
                unsavedPassphrase: unsavedPassphrase
            )
        }

        let auditFailed: Bool
        do {
            try await store.appendAudit(
                terminalAudit(
                    for: request,
                    terminal: terminal,
                    durationMilliseconds: startedAt.duration(to: .now)
                        .capsuleMilliseconds
                )
            )
            auditFailed = false
        } catch {
            auditFailed = true
        }
        return RemoteCommandExecutionOutcome(
            terminal: terminal,
            auditPersistenceFailed: auditFailed
        )
    }

    public func cancel(requestID: UUID) async {
        guard activeRequestIDs.contains(requestID) else { return }
        cancelledRequestIDs.insert(requestID)
        await executor.cancel(requestID: requestID)
        await waitForCompletion(requestID: requestID)
    }

    public func cancelAll() async {
        let requestIDs = activeRequestIDs
        cancelledRequestIDs.formUnion(requestIDs)
        await executor.cancelAll()
        for requestID in requestIDs {
            await waitForCompletion(requestID: requestID)
        }
    }

    public func activity() async -> RemoteCommandActivity {
        await executor.activity()
    }

    private func executeRemote(
        request: RemoteCommandExecutionRequest,
        context: (
            credential: CredentialSecret,
            knownHost: KnownHostRecord?
        ),
        unsavedPassphrase: Data?
    ) async -> RemoteCommandTerminalOutcome {
        do {
            let result = try await executor.execute(
                request: request,
                credential: context.credential,
                unsavedPassphrase: unsavedPassphrase,
                knownHost: context.knownHost
            )
            return .succeeded(result)
        } catch let error as CapsuleError {
            return .failed(
                Task.isCancelled ? .operationCancelled : error
            )
        } catch is CancellationError {
            return .failed(.operationCancelled)
        } catch {
            return .failed(.connectionFailed(.transport))
        }
    }

    private func throwIfCancelled(requestID: UUID) throws {
        guard !cancelledRequestIDs.contains(requestID) else {
            throw CapsuleError.operationCancelled
        }
    }

    private func waitForCompletion(requestID: UUID) async {
        guard activeRequestIDs.contains(requestID) else { return }
        await withCheckedContinuation {
            completionWaiters[requestID, default: []].append($0)
        }
    }

    private func finishExecution(requestID: UUID) {
        activeRequestIDs.remove(requestID)
        cancelledRequestIDs.remove(requestID)
        let waiters = completionWaiters.removeValue(forKey: requestID) ?? []
        waiters.forEach { $0.resume() }
    }

    private func loadContext(
        request: RemoteCommandExecutionRequest,
        unsavedPassphrase: Data?
    ) async throws -> (
        credential: CredentialSecret,
        knownHost: KnownHostRecord?
    ) {
        let document = await store.currentDocument()
        guard let currentHost = document.hosts.first(where: {
            $0.id == request.host.id
        }) else {
            throw CapsuleError.remoteCommandRequestStale
        }
        guard request.allowedEnvironments.contains(currentHost.environment) else {
            throw CapsuleError.remoteCommandEnvironmentBlocked
        }
        guard currentHost == request.host else {
            throw CapsuleError.remoteCommandRequestStale
        }
        guard let reference = document.credentialReferences.first(where: {
            $0.id == currentHost.credentialReferenceID
        }) else {
            throw CapsuleError.missingCredentialReference
        }
        let credential = try await vault.credential(id: reference.vaultEntryID)
        if case .privateKey(_, let savedPassphrase) = credential,
           reference.kind == .privateKeyWithPassphrase,
           savedPassphrase == nil,
           unsavedPassphrase == nil {
            throw CapsuleError.credentialPassphraseRequired
        }
        return (
            credential,
            await store.knownHost(for: currentHost.id)
        )
    }

    private func startAudit(
        for request: RemoteCommandExecutionRequest
    ) -> AuditRecord {
        AuditRecord(
            kind: .remoteCommandStarted,
            hostID: request.host.id,
            outcome: .success,
            summary: "Remote Command started",
            details: baseAuditDetails(for: request)
        )
    }

    private func terminalAudit(
        for request: RemoteCommandExecutionRequest,
        terminal: RemoteCommandTerminalOutcome,
        durationMilliseconds: Double
    ) -> AuditRecord {
        var details = baseAuditDetails(for: request)
        details["durationMilliseconds"] = String(
            Int(durationMilliseconds.rounded())
        )
        switch terminal {
        case .succeeded(let result):
            details["exitStatus"] = String(result.exitStatus)
            details["durationMilliseconds"] = String(
                Int(result.durationMilliseconds.rounded())
            )
            return AuditRecord(
                kind: .remoteCommandSucceeded,
                hostID: request.host.id,
                outcome: .success,
                summary: "Remote Command succeeded",
                details: details
            )
        case .failed(let error):
            details["failureCode"] = failureCode(for: error)
            if case .remoteCommandRemoteExit(let result) = error {
                details["exitStatus"] = String(result.exitStatus)
                details["durationMilliseconds"] = String(
                    Int(result.durationMilliseconds.rounded())
                )
            }
            let cancelled = error == .operationCancelled
            return AuditRecord(
                kind: .remoteCommandFailed,
                hostID: request.host.id,
                outcome: cancelled ? .cancelled : .failure,
                summary: cancelled
                    ? "Remote Command cancelled"
                    : "Remote Command failed",
                details: details
            )
        }
    }

    private func baseAuditDetails(
        for request: RemoteCommandExecutionRequest
    ) -> [String: String] {
        var details = [
            "requestID": request.id.uuidString,
            "source": request.source.auditLabel,
            "riskLevel": request.riskLevel.rawValue,
            "environment": request.host.environment.rawValue,
            "timeoutSeconds": String(request.timeoutSeconds),
            "stdoutLimitBytes": String(
                request.outputPolicy.maximumStandardOutputBytes
            ),
            "stderrLimitBytes": String(
                request.outputPolicy.maximumStandardErrorBytes
            ),
            "combinedLimitBytes": String(
                request.outputPolicy.maximumCombinedOutputBytes
            )
        ]
        if case .snippet(let snippetID) = request.source {
            details["snippetID"] = snippetID.uuidString
        }
        return details
    }

    private func failureCode(for error: CapsuleError) -> String {
        switch error {
        case .remoteCommandRemoteExit: "remote_command_remote_exit"
        case .remoteCommandOutputLimitExceeded: "remote_command_output_limit_exceeded"
        case .remoteCommandInvalidEncoding: "remote_command_invalid_encoding"
        case .remoteCommandMissingExitStatus: "remote_command_missing_exit_status"
        case .operationTimedOut: "operation_timed_out"
        case .operationCancelled: "operation_cancelled"
        case .authenticationFailed: "authentication_failed"
        case .trustRequired: "trust_required"
        case .hostKeyChanged: "host_key_changed"
        case .connectionFailed(let stage): "connection_failed_\(stage.rawValue)"
        case .credentialPassphraseRequired: "credential_passphrase_required"
        case .vaultLocked: "vault_locked"
        default: "remote_command_failed"
        }
    }
}

private extension RemoteCommandSource {
    var auditLabel: String {
        switch self {
        case .manual: "manual"
        case .snippet: "snippet"
        }
    }
}
