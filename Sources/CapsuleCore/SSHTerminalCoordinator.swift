import Foundation

public protocol SSHTerminalMetadataStoring: Sendable {
    func currentDocument() async -> MetadataDocument
    func knownHost(for hostID: UUID) async -> KnownHostRecord?
    func appendAudit(_ record: AuditRecord) async throws
}

extension MetadataStore: SSHTerminalMetadataStoring {}

public struct SSHTerminalExecutor: Sendable {
    public typealias Start = @Sendable (
        SSHTerminalSessionRequest,
        CredentialSecret,
        Data?,
        KnownHostRecord?
    ) async throws -> AsyncStream<SSHTerminalEvent>

    let startOperation: Start
    let acknowledgeOperation: @Sendable (UUID, UInt64) async throws -> Void
    let inputOperation: @Sendable (UUID, Data) async throws -> Void
    let resizeOperation: @Sendable (UUID, TerminalSize) async throws -> Void
    let failOperation: @Sendable (UUID, CapsuleError) async -> Void
    let closeOperation: @Sendable (UUID) async -> Void
    let cancelOperation: @Sendable (UUID) async -> Void
    let cancelAllOperation: @Sendable () async -> Void
    let activityOperation: @Sendable () async -> SSHTerminalActivity

    public init(
        start: @escaping Start,
        acknowledgeOutput: @escaping @Sendable (UUID, UInt64) async throws -> Void,
        sendInput: @escaping @Sendable (UUID, Data) async throws -> Void,
        resize: @escaping @Sendable (UUID, TerminalSize) async throws -> Void,
        fail: @escaping @Sendable (UUID, CapsuleError) async -> Void,
        close: @escaping @Sendable (UUID) async -> Void,
        cancel: @escaping @Sendable (UUID) async -> Void,
        cancelAll: @escaping @Sendable () async -> Void,
        activity: @escaping @Sendable () async -> SSHTerminalActivity
    ) {
        startOperation = start
        acknowledgeOperation = acknowledgeOutput
        inputOperation = sendInput
        resizeOperation = resize
        failOperation = fail
        closeOperation = close
        cancelOperation = cancel
        cancelAllOperation = cancelAll
        activityOperation = activity
    }

    public init(service: SSHTerminalService) {
        self.init(
            start: { request, credential, passphrase, knownHost in
                try await service.start(
                    request: request,
                    credential: credential,
                    unsavedPassphrase: passphrase,
                    knownHost: knownHost
                )
            },
            acknowledgeOutput: { requestID, token in
                try await service.acknowledgeOutput(
                    requestID: requestID,
                    token: token
                )
            },
            sendInput: { requestID, bytes in
                try await service.sendInput(requestID: requestID, bytes: bytes)
            },
            resize: { requestID, size in
                try await service.resize(requestID: requestID, size: size)
            },
            fail: { requestID, error in
                await service.fail(requestID: requestID, error: error)
            },
            close: { requestID in await service.close(requestID: requestID) },
            cancel: { requestID in await service.cancel(requestID: requestID) },
            cancelAll: { await service.cancelAll() },
            activity: { await service.activity() }
        )
    }
}

public struct SSHTerminalCoordinatedOutcome: Equatable, Sendable {
    public let terminal: SSHTerminalOutcome
    public let auditPersistenceFailed: Bool

    public init(
        terminal: SSHTerminalOutcome,
        auditPersistenceFailed: Bool
    ) {
        self.terminal = terminal
        self.auditPersistenceFailed = auditPersistenceFailed
    }
}

public enum SSHTerminalCoordinatorEvent: Equatable, Sendable {
    case state(SSHTerminalState)
    case output(SSHTerminalOutputChunk)
    case terminated(SSHTerminalCoordinatedOutcome)
}

public actor SSHTerminalCoordinator {
    private final class Operation: @unchecked Sendable {
        let request: SSHTerminalSessionRequest
        let continuation: AsyncStream<SSHTerminalCoordinatorEvent>.Continuation
        var completionWaiters: [CheckedContinuation<Void, Never>] = []

        init(
            request: SSHTerminalSessionRequest,
            continuation: AsyncStream<SSHTerminalCoordinatorEvent>.Continuation
        ) {
            self.request = request
            self.continuation = continuation
        }
    }

    private let store: any SSHTerminalMetadataStoring
    private let vault: EncryptedCredentialVault
    private let executor: SSHTerminalExecutor
    private var operation: Operation?

    public init(
        store: any SSHTerminalMetadataStoring,
        vault: EncryptedCredentialVault,
        executor: SSHTerminalExecutor
    ) {
        self.store = store
        self.vault = vault
        self.executor = executor
    }

    public func start(
        request: SSHTerminalSessionRequest,
        unsavedPassphrase: Data? = nil
    ) async throws -> AsyncStream<SSHTerminalCoordinatorEvent> {
        if let operation {
            throw operation.request.id == request.id
                ? CapsuleError.terminalDuplicateSessionRequest
                : CapsuleError.terminalSessionAlreadyActive
        }
        let context = try await loadContext(
            request: request,
            unsavedPassphrase: unsavedPassphrase
        )
        do {
            try await store.appendAudit(startAudit(for: request))
        } catch {
            throw CapsuleError.storageWriteFailed
        }

        let source: AsyncStream<SSHTerminalEvent>
        do {
            source = try await executor.startOperation(
                request,
                context.credential,
                unsavedPassphrase,
                context.knownHost
            )
        } catch let error as CapsuleError {
            return await failedStartStream(request: request, error: error)
        } catch {
            return await failedStartStream(
                request: request,
                error: .connectionFailed(.transport)
            )
        }

        let pair = AsyncStream.makeStream(
            of: SSHTerminalCoordinatorEvent.self,
            bufferingPolicy: .bufferingOldest(16)
        )
        let operation = Operation(
            request: request,
            continuation: pair.continuation
        )
        self.operation = operation
        pair.continuation.onTermination = { [weak self] _ in
            Task { await self?.cancel(requestID: request.id) }
        }
        Task { await self.forward(source, operation: operation) }
        return pair.stream
    }

    public func validateRequestSnapshot(
        _ request: SSHTerminalSessionRequest
    ) async throws {
        _ = try await currentReference(for: request)
    }

    public func acknowledgeOutput(requestID: UUID, token: UInt64) async throws {
        try requireOperation(requestID: requestID)
        try await executor.acknowledgeOperation(requestID, token)
    }

    public func sendInput(requestID: UUID, bytes: Data) async throws {
        try requireOperation(requestID: requestID)
        try await executor.inputOperation(requestID, bytes)
    }

    public func resize(requestID: UUID, size: TerminalSize) async throws {
        try requireOperation(requestID: requestID)
        try await executor.resizeOperation(requestID, size)
    }

    public func fail(requestID: UUID, error: CapsuleError) async {
        guard operation?.request.id == requestID else { return }
        await executor.failOperation(requestID, error)
        await waitForCompletion(requestID: requestID)
    }

    public func close(requestID: UUID) async {
        guard operation?.request.id == requestID else { return }
        await executor.closeOperation(requestID)
        await waitForCompletion(requestID: requestID)
    }

    public func cancel(requestID: UUID) async {
        guard operation?.request.id == requestID else { return }
        await executor.cancelOperation(requestID)
        await waitForCompletion(requestID: requestID)
    }

    public func cancelAll() async {
        guard let requestID = operation?.request.id else { return }
        await executor.cancelAllOperation()
        await waitForCompletion(requestID: requestID)
    }

    public func activity() async -> SSHTerminalActivity {
        let value = await executor.activityOperation()
        guard operation != nil, value.activeOperations == 0 else { return value }
        return SSHTerminalActivity(
            activeOperations: 1,
            transportChannels: value.transportChannels,
            sessionChannels: value.sessionChannels,
            pendingReads: value.pendingReads,
            pendingWrites: value.pendingWrites,
            peakOperations: max(1, value.peakOperations)
        )
    }

    private func forward(
        _ source: AsyncStream<SSHTerminalEvent>,
        operation: Operation
    ) async {
        for await event in source {
            guard self.operation === operation else { return }
            switch event {
            case .state(let state):
                if !yield(.state(state), operation: operation) {
                    await executor.cancelOperation(operation.request.id)
                }
            case .output(let chunk):
                if !yield(.output(chunk), operation: operation) {
                    await executor.cancelOperation(operation.request.id)
                }
            case .terminated(let outcome):
                await publish(outcome, operation: operation)
                return
            }
        }
        guard self.operation === operation else { return }
        let failure = SSHTerminalFailureResult(
            requestID: operation.request.id,
            failure: .cleanup,
            error: .terminalCleanupFailed,
            exitStatus: nil,
            terminationReason: .failed(.cleanup),
            durationMilliseconds: 0
        )
        await publish(.failed(failure), operation: operation)
    }

    private func publish(
        _ terminal: SSHTerminalOutcome,
        operation: Operation
    ) async {
        let auditFailed: Bool
        do {
            try await store.appendAudit(
                terminalAudit(for: operation.request, terminal: terminal)
            )
            auditFailed = false
        } catch {
            auditFailed = true
        }
        _ = operation.continuation.yield(
            .terminated(
                SSHTerminalCoordinatedOutcome(
                    terminal: terminal,
                    auditPersistenceFailed: auditFailed
                )
            )
        )
        finish(operation)
    }

    private func yield(
        _ event: SSHTerminalCoordinatorEvent,
        operation: Operation
    ) -> Bool {
        switch operation.continuation.yield(event) {
        case .enqueued: true
        case .dropped, .terminated: false
        @unknown default: false
        }
    }

    private func finish(_ operation: Operation) {
        if self.operation === operation { self.operation = nil }
        operation.continuation.finish()
        operation.completionWaiters.forEach { $0.resume() }
        operation.completionWaiters = []
    }

    private func waitForCompletion(requestID: UUID) async {
        guard let operation, operation.request.id == requestID else { return }
        await withCheckedContinuation {
            operation.completionWaiters.append($0)
        }
    }

    private func requireOperation(requestID: UUID) throws {
        guard let operation, operation.request.id == requestID else {
            throw CapsuleError.terminalSessionNotFound
        }
    }

    private func loadContext(
        request: SSHTerminalSessionRequest,
        unsavedPassphrase: Data?
    ) async throws -> (credential: CredentialSecret, knownHost: KnownHostRecord?) {
        let reference = try await currentReference(for: request)
        let credential = try await vault.credential(id: reference.vaultEntryID)
        if case .privateKey(_, let savedPassphrase) = credential,
           reference.kind == .privateKeyWithPassphrase,
           savedPassphrase == nil,
           unsavedPassphrase == nil {
            throw CapsuleError.credentialPassphraseRequired
        }
        return (
            credential,
            await store.knownHost(for: request.host.id)
        )
    }

    private func currentReference(
        for request: SSHTerminalSessionRequest
    ) async throws -> CredentialReference {
        let document = await store.currentDocument()
        guard let host = document.hosts.first(where: { $0.id == request.host.id }),
              host == request.host,
              host.credentialReferenceID == request.credentialReferenceID else {
            throw CapsuleError.terminalSessionRequestStale
        }
        guard let reference = document.credentialReferences.first(where: {
            $0.id == request.credentialReferenceID
        }) else {
            throw CapsuleError.missingCredentialReference
        }
        return reference
    }

    private func failedStartStream(
        request: SSHTerminalSessionRequest,
        error: CapsuleError
    ) async -> AsyncStream<SSHTerminalCoordinatorEvent> {
        let failure = coordinatorFailure(for: error)
        let terminal = SSHTerminalOutcome.failed(
            SSHTerminalFailureResult(
                requestID: request.id,
                failure: failure,
                error: error,
                exitStatus: nil,
                terminationReason: .failed(failure),
                durationMilliseconds: 0
            )
        )
        let auditFailed: Bool
        do {
            try await store.appendAudit(
                terminalAudit(for: request, terminal: terminal)
            )
            auditFailed = false
        } catch {
            auditFailed = true
        }
        return AsyncStream { continuation in
            continuation.yield(
                .terminated(
                    SSHTerminalCoordinatedOutcome(
                        terminal: terminal,
                        auditPersistenceFailed: auditFailed
                    )
                )
            )
            continuation.finish()
        }
    }

    private func startAudit(for request: SSHTerminalSessionRequest) -> AuditRecord {
        AuditRecord(
            kind: .sshTerminalStarted,
            hostID: request.host.id,
            outcome: .success,
            summary: "SSH Terminal started",
            details: [
                "sessionID": request.id.uuidString,
                "terminalType": request.terminalType,
                "initialColumns": String(request.initialSize.columns),
                "initialRows": String(request.initialSize.rows)
            ]
        )
    }

    private func terminalAudit(
        for request: SSHTerminalSessionRequest,
        terminal: SSHTerminalOutcome
    ) -> AuditRecord {
        var details = ["sessionID": request.id.uuidString]
        switch terminal {
        case .completed(let result):
            details["terminationReason"] = terminationCode(result.terminationReason)
            details["durationMilliseconds"] = durationCode(result.durationMilliseconds)
            if let exitStatus = result.exitStatus {
                details["exitStatus"] = String(exitStatus)
            }
            let cancelled = result.terminationReason == .localCancel
            return AuditRecord(
                kind: .sshTerminalCompleted,
                hostID: request.host.id,
                outcome: cancelled ? .cancelled : .success,
                summary: cancelled ? "SSH Terminal cancelled" : "SSH Terminal completed",
                details: details
            )
        case .failed(let failure):
            details["terminationReason"] = terminationCode(failure.terminationReason)
            details["failureCode"] = failure.failure.rawValue
            details["durationMilliseconds"] = durationCode(failure.durationMilliseconds)
            if let exitStatus = failure.exitStatus {
                details["exitStatus"] = String(exitStatus)
            }
            return AuditRecord(
                kind: .sshTerminalFailed,
                hostID: request.host.id,
                outcome: .failure,
                summary: "SSH Terminal failed",
                details: details
            )
        }
    }

    private func durationCode(_ value: Double) -> String {
        String(Int(value.rounded()))
    }

    private func terminationCode(_ reason: SSHTerminalTerminationReason) -> String {
        switch reason {
        case .localClose: "local_close"
        case .localCancel: "local_cancel"
        case .remoteExit: "remote_exit"
        case .networkDisconnect: "network_disconnect"
        case .keepaliveFailure: "keepalive_failure"
        case .failed(let failure): "failed_\(failure.rawValue)"
        }
    }

    private func coordinatorFailure(for error: CapsuleError) -> SSHTerminalFailure {
        switch error {
        case .trustRequired, .hostKeyChanged, .knownHostMismatch: .trust
        case .credentialPassphraseRequired, .unsupportedPrivateKey,
             .credentialMissing, .missingCredentialReference,
             .vaultLocked, .vaultMissing: .credential
        case .authenticationFailed: .authentication
        case .storageReadFailed, .storageWriteFailed: .persistence
        case .terminalResourceMissing, .terminalResourceIntegrityFailed,
             .terminalEmulatorFailed, .invalidTerminalBridgeMessage: .emulation
        case .terminalSessionRequestStale: .validation
        default: .transport
        }
    }
}
