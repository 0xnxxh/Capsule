import Foundation

public enum HostRefreshPolicy {
    public static let concurrencyLimit = 8
    public static let cadence: Duration = .seconds(300)
    public static let staleInterval: TimeInterval = 600
    public static let benchmarkRoundP95Milliseconds = 1_500.0
}

public enum HostRefreshTrigger: Sendable {
    case manual
    case background
}

public enum HostRefreshOutcome: Equatable, Sendable {
    case succeeded(HostSnapshot)
    case alreadyRunning
    case cancelled
    case userActionRequired(CapsuleError)
    case failed(CapsuleError)
}

public actor HostRefreshCoordinator {
    private struct Job {
        let token: UUID
        let task: Task<HostRefreshOutcome, Never>
    }

    private let store: MetadataStore
    private let vault: EncryptedCredentialVault
    private let probe: any SSHProbing
    private let limiter: RefreshLimiter
    private var jobs: [UUID: Job] = [:]
    private var isCancellingAll = false
    private var cancelAllWaiters: [CheckedContinuation<Void, Never>] = []

    public init(
        store: MetadataStore,
        vault: EncryptedCredentialVault,
        probe: any SSHProbing,
        concurrencyLimit: Int
    ) {
        precondition(concurrencyLimit > 0)
        self.store = store
        self.vault = vault
        self.probe = probe
        limiter = RefreshLimiter(limit: concurrencyLimit)
    }

    public func refresh(
        hostID: UUID,
        trigger: HostRefreshTrigger,
        unsavedPassphrase: Data? = nil
    ) async -> HostRefreshOutcome {
        guard !Task.isCancelled else { return .cancelled }
        guard !isCancellingAll else { return .cancelled }
        guard jobs[hostID] == nil else { return .alreadyRunning }

        let token = UUID()
        let task = Task { [store, vault, probe, limiter] in
            await Self.run(
                hostID: hostID,
                trigger: trigger,
                unsavedPassphrase: unsavedPassphrase,
                store: store,
                vault: vault,
                probe: probe,
                limiter: limiter
            )
        }
        jobs[hostID] = Job(token: token, task: task)
        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if jobs[hostID]?.token == token {
            jobs.removeValue(forKey: hostID)
        }
        return outcome
    }

    public func refreshAll(
        hostIDs: [UUID],
        trigger: HostRefreshTrigger
    ) async -> [UUID: HostRefreshOutcome] {
        await withTaskGroup(of: (UUID, HostRefreshOutcome).self) { group in
            for hostID in hostIDs {
                group.addTask {
                    (hostID, await self.refresh(hostID: hostID, trigger: trigger))
                }
            }
            var outcomes: [UUID: HostRefreshOutcome] = [:]
            for await (hostID, outcome) in group {
                outcomes[hostID] = outcome
            }
            return outcomes
        }
    }

    public func cancel(hostID: UUID) async {
        guard let job = jobs[hostID] else { return }
        job.task.cancel()
        _ = await job.task.value
    }

    public func cancelAll() async {
        if isCancellingAll {
            await withCheckedContinuation { cancelAllWaiters.append($0) }
            return
        }
        isCancellingAll = true
        let activeJobs = Array(jobs.values)
        activeJobs.forEach { $0.task.cancel() }
        await probe.cancelAll()
        for job in activeJobs {
            _ = await job.task.value
        }
        isCancellingAll = false
        let waiters = cancelAllWaiters
        cancelAllWaiters = []
        waiters.forEach { $0.resume() }
    }

    public func activeHostIDs() -> Set<UUID> {
        Set(jobs.keys)
    }

    private static func run(
        hostID: UUID,
        trigger: HostRefreshTrigger,
        unsavedPassphrase: Data?,
        store: MetadataStore,
        vault: EncryptedCredentialVault,
        probe: any SSHProbing,
        limiter: RefreshLimiter
    ) async -> HostRefreshOutcome {
        let permit: UUID
        do {
            permit = try await limiter.acquire()
        } catch {
            return .cancelled
        }

        let outcome = await perform(
            hostID: hostID,
            trigger: trigger,
            unsavedPassphrase: unsavedPassphrase,
            store: store,
            vault: vault,
            probe: probe
        )
        await limiter.release(permit)
        return outcome
    }

    private static func perform(
        hostID: UUID,
        trigger: HostRefreshTrigger,
        unsavedPassphrase: Data?,
        store: MetadataStore,
        vault: EncryptedCredentialVault,
        probe: any SSHProbing
    ) async -> HostRefreshOutcome {
        var started = false
        do {
            try Task.checkCancellation()
            let document = await store.currentDocument()
            guard let host = document.hosts.first(where: { $0.id == hostID }),
                  let reference = document.credentialReferences.first(where: {
                      $0.id == host.credentialReferenceID
                  }) else {
                return .failed(.missingCredentialReference)
            }
            let secret = try await vault.credential(id: reference.vaultEntryID)
            if case .privateKey(_, let savedPassphrase) = secret,
               reference.kind == .privateKeyWithPassphrase,
               savedPassphrase == nil,
               unsavedPassphrase == nil {
                return await recordUserActionFailure(
                    .credentialPassphraseRequired,
                    hostID: hostID,
                    store: store
                )
            }

            try Task.checkCancellation()
            try await store.appendAudit(
                AuditRecord(
                    kind: .connectionAttempt,
                    hostID: hostID,
                    outcome: .success,
                    summary: "SSH connection attempted",
                    details: [
                        "credentialKind": reference.kind.rawValue,
                        "trigger": trigger == .manual ? "manual" : "background"
                    ]
                )
            )
            try await store.appendAudit(
                AuditRecord(
                    kind: .probeStarted,
                    hostID: hostID,
                    outcome: .success,
                    summary: "Read-only probe started"
                )
            )
            started = true

            let snapshot = try await probe.probe(
                host: host,
                credential: secret,
                unsavedPassphrase: unsavedPassphrase,
                knownHost: await store.knownHost(for: hostID),
                timeoutSeconds: document.settings.probeTimeoutSeconds
            )
            try Task.checkCancellation()
            try await store.recordProbeSuccess(snapshot)
            return .succeeded(snapshot)
        } catch let error as CapsuleError {
            if error == .operationCancelled || Task.isCancelled {
                return await cancellationOutcome(
                    started: started,
                    hostID: hostID,
                    store: store
                )
            }
            if case .trustRequired = error {
                return await recordUserActionFailure(
                    error,
                    started: started,
                    hostID: hostID,
                    store: store
                )
            }
            if case .hostKeyChanged = error {
                return await recordUserActionFailure(
                    error,
                    started: started,
                    hostID: hostID,
                    store: store
                )
            }
            do {
                try await recordFailure(error, hostID: hostID, store: store)
                return .failed(error)
            } catch is CancellationError {
                return await cancellationOutcome(
                    started: started,
                    hostID: hostID,
                    store: store
                )
            } catch {
                return .failed(.storageWriteFailed)
            }
        } catch is CancellationError {
            return await cancellationOutcome(
                started: started,
                hostID: hostID,
                store: store
            )
        } catch {
            let mapped = CapsuleError.storageWriteFailed
            return .failed(mapped)
        }
    }

    private static func cancellationOutcome(
        started: Bool,
        hostID: UUID,
        store: MetadataStore
    ) async -> HostRefreshOutcome {
        guard started else { return .cancelled }
        do {
            try await store.appendAudit(
                AuditRecord(
                    kind: .probeFailed,
                    hostID: hostID,
                    outcome: .cancelled,
                    summary: CapsuleError.operationCancelled.localizedDescription
                )
            )
            return .cancelled
        } catch {
            return .failed(.storageWriteFailed)
        }
    }

    private static func recordFailure(
        _ error: CapsuleError,
        hostID: UUID,
        store: MetadataStore
    ) async throws {
        let failure = ProbeFailure(
            stage: failureStage(for: error),
            code: failureCode(for: error),
            message: error.localizedDescription
        )
        try await store.recordProbeFailure(hostID: hostID, failure: failure)
    }

    private static func recordUserActionFailure(
        _ error: CapsuleError,
        started: Bool = false,
        hostID: UUID,
        store: MetadataStore
    ) async -> HostRefreshOutcome {
        do {
            try await recordFailure(error, hostID: hostID, store: store)
            return .userActionRequired(error)
        } catch is CancellationError {
            return await cancellationOutcome(
                started: started,
                hostID: hostID,
                store: store
            )
        } catch {
            return .failed(.storageWriteFailed)
        }
    }

    private static func failureStage(for error: CapsuleError) -> RemoteFailureStage {
        switch error {
        case .authenticationFailed: .authentication
        case .trustRequired, .hostKeyChanged: .knownHost
        case .operationTimedOut: .timeout
        case .operationCancelled: .cancelled
        case .probeOutputTooLarge, .probeParseFailed: .parse
        case .probeStandardError, .probeRemoteExit, .probeMissingExitStatus: .probe
        case .invalidRemoteCommand, .invalidRemoteCommandTimeout,
             .invalidRemoteCommandOutputPolicy, .remoteCommandEnvironmentBlocked,
             .remoteCommandOutputLimitExceeded, .remoteCommandInvalidEncoding,
             .remoteCommandMissingExitStatus, .remoteCommandRemoteExit,
             .invalidCommandSnippet, .invalidCommandSnippetTemplate,
             .commandSnippetVariableMissing, .invalidCommandSnippetVariable,
             .duplicateCommandSnippet, .commandSnippetMissing,
             .remoteCommandConfirmationRequired,
             .remoteCommandRequestStale: .transport
        case .vaultLocked, .vaultMissing, .vaultAuthenticationFailed,
             .credentialPassphraseRequired,
             .vaultDamaged, .credentialMissing: .vault
        case .connectionFailed(let stage): stage
        default: .probe
        }
    }

    private static func failureCode(for error: CapsuleError) -> String {
        switch error {
        case .invalidHostName: "invalid_host_name"
        case .invalidHostname: "invalid_hostname"
        case .invalidPort: "invalid_port"
        case .invalidUsername: "invalid_username"
        case .invalidProbeTimeout: "invalid_probe_timeout"
        case .knownHostMismatch: "known_host_mismatch"
        case .duplicateHost: "duplicate_host"
        case .missingCredentialReference: "missing_credential_reference"
        case .unsupportedMetadataVersion: "unsupported_metadata_version"
        case .storageReadFailed: "storage_read_failed"
        case .storageWriteFailed: "storage_write_failed"
        case .vaultMissing: "vault_missing"
        case .vaultAlreadyExists: "vault_already_exists"
        case .vaultLocked: "vault_locked"
        case .vaultAuthenticationFailed: "vault_authentication_failed"
        case .vaultDamaged: "vault_damaged"
        case .vaultCredentialMismatch: "vault_credential_mismatch"
        case .invalidBackup: "invalid_backup"
        case .unsupportedBackupVersion: "unsupported_backup_version"
        case .credentialMissing: "credential_missing"
        case .credentialPassphraseRequired: "credential_passphrase_required"
        case .unsupportedPrivateKey: "unsupported_private_key"
        case .trustRequired: "trust_required"
        case .hostKeyChanged: "host_key_changed"
        case .authenticationFailed: "authentication_failed"
        case .connectionFailed(let stage): "connection_failed_\(stage.rawValue)"
        case .operationTimedOut: "operation_timed_out"
        case .operationCancelled: "operation_cancelled"
        case .probeOutputTooLarge: "probe_output_too_large"
        case .probeStandardError: "probe_standard_error"
        case .probeRemoteExit(let status): "probe_remote_exit_\(status)"
        case .probeMissingExitStatus: "probe_missing_exit_status"
        case .probeParseFailed: "probe_parse_failed"
        case .invalidRemoteCommand: "invalid_remote_command"
        case .invalidRemoteCommandTimeout: "invalid_remote_command_timeout"
        case .invalidRemoteCommandOutputPolicy: "invalid_remote_command_output_policy"
        case .remoteCommandEnvironmentBlocked: "remote_command_environment_blocked"
        case .remoteCommandOutputLimitExceeded: "remote_command_output_limit_exceeded"
        case .remoteCommandInvalidEncoding: "remote_command_invalid_encoding"
        case .remoteCommandMissingExitStatus: "remote_command_missing_exit_status"
        case .remoteCommandRemoteExit: "remote_command_remote_exit"
        case .invalidCommandSnippet: "invalid_command_snippet"
        case .invalidCommandSnippetTemplate: "invalid_command_snippet_template"
        case .commandSnippetVariableMissing: "command_snippet_variable_missing"
        case .invalidCommandSnippetVariable: "invalid_command_snippet_variable"
        case .duplicateCommandSnippet: "duplicate_command_snippet"
        case .commandSnippetMissing: "command_snippet_missing"
        case .remoteCommandConfirmationRequired: "remote_command_confirmation_required"
        case .remoteCommandRequestStale: "remote_command_request_stale"
        case .invalidTerminalSize: "invalid_terminal_size"
        case .invalidTerminalKeepalivePolicy: "invalid_terminal_keepalive_policy"
        case .invalidTerminalStreamPolicy: "invalid_terminal_stream_policy"
        case .invalidTerminalType: "invalid_terminal_type"
        case .invalidTerminalConnectionTimeout: "invalid_terminal_connection_timeout"
        case .invalidTerminalStateTransition: "invalid_terminal_state_transition"
        case .invalidTerminalOutputAcknowledgement: "invalid_terminal_output_acknowledgement"
        case .terminalStreamBackpressure: "terminal_stream_backpressure"
        case .terminalDuplicateExitStatus: "terminal_duplicate_exit_status"
        case .terminalRequestReplyInProgress: "terminal_request_reply_in_progress"
        case .terminalPTYAllocationFailed: "terminal_pty_allocation_failed"
        case .terminalShellStartupFailed: "terminal_shell_startup_failed"
        case .terminalSessionAlreadyActive: "terminal_session_already_active"
        case .terminalDuplicateSessionRequest: "terminal_duplicate_session_request"
        case .terminalSessionRequestStale: "terminal_session_request_stale"
        case .terminalSessionNotFound: "terminal_session_not_found"
        case .terminalSessionNotActive: "terminal_session_not_active"
        case .terminalInputTooLarge: "terminal_input_too_large"
        case .terminalInputQueueExceeded: "terminal_input_queue_exceeded"
        case .terminalResizeFailed: "terminal_resize_failed"
        case .terminalKeepaliveTimedOut: "terminal_keepalive_timed_out"
        case .terminalEventStreamOverflow: "terminal_event_stream_overflow"
        case .terminalCleanupFailed: "terminal_cleanup_failed"
        case .invalidTerminalPasteEncoding: "invalid_terminal_paste_encoding"
        case .terminalPasteTooLarge: "terminal_paste_too_large"
        case .invalidTerminalBridgeMessage: "invalid_terminal_bridge_message"
        case .terminalEmulatorBusy: "terminal_emulator_busy"
        case .terminalEmulatorChunkTooLarge: "terminal_emulator_chunk_too_large"
        case .terminalEmulatorFailed: "terminal_emulator_failed"
        case .terminalResourceMissing: "terminal_resource_missing"
        case .terminalResourceIntegrityFailed: "terminal_resource_integrity_failed"
        }
    }
}

private actor RefreshLimiter {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<UUID, Error>
    }

    private let limit: Int
    private var active = 0
    private var waiters: [Waiter] = []
    private var acquired: Set<UUID> = []

    init(limit: Int) {
        self.limit = limit
    }

    func acquire() async throws -> UUID {
        let id = UUID()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                if active < limit {
                    active += 1
                    acquired.insert(id)
                    continuation.resume(returning: id)
                } else {
                    waiters.append(Waiter(id: id, continuation: continuation))
                }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    func release(_ id: UUID) {
        guard acquired.remove(id) != nil else { return }
        active -= 1
        resumeNext()
    }

    private func cancel(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(throwing: CancellationError())
    }

    private func resumeNext() {
        guard active < limit, !waiters.isEmpty else { return }
        let waiter = waiters.removeFirst()
        active += 1
        acquired.insert(waiter.id)
        waiter.continuation.resume(returning: waiter.id)
    }
}
