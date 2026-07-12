import CapsuleCore
import Foundation

extension AppModel {
    enum TerminalSecurityPrompt: Equatable, Identifiable {
        case trust(UUID)
        case passphrase(UUID)

        var id: String {
            switch self {
            case .trust(let requestID): "trust-\(requestID.uuidString)"
            case .passphrase(let requestID): "passphrase-\(requestID.uuidString)"
            }
        }
    }

}

extension AppModel {
    func openTerminal(for host: CapsuleCore.Host) async {
        guard ensureWritable() else { return }
        guard vaultState == .unlocked else {
            show(CapsuleError.vaultLocked)
            return
        }
        guard terminalPresentation == nil else {
            alertMessage = CapsuleCopy.localized(
                "terminal.error.alreadyOpen",
                locale: AppPreferenceStore().language.locale
            )
            return
        }
        do {
            let request = try TerminalRequestFactory.make(for: host)
            terminalPendingSize = nil
            terminalPresentation = TerminalPresentation(request: request)
            await startTerminal(request: request, unsavedPassphrase: nil)
        } catch {
            show(error)
        }
    }

    func startTerminal(
        request: SSHTerminalSessionRequest,
        unsavedPassphrase: String?
    ) async {
        guard ensureWritable() else { return }
        guard vaultState == .unlocked else {
            show(CapsuleError.vaultLocked)
            return
        }
        if terminalPresentation?.request.id != request.id {
            terminalPresentation = TerminalPresentation(request: request)
        }
        prepareTerminalPresentationForStart()

        do {
            let stream = try await connectTerminal(
                request: request,
                unsavedPassphrase: unsavedPassphrase
            )
            forwardTerminalEvents(stream, requestID: request.id)
        } catch let error as CapsuleError {
            await handleTerminalStartFailure(error, request: request)
        } catch {
            await handleTerminalStartFailure(
                .terminalEmulatorFailed,
                request: request
            )
        }
    }

    private func prepareTerminalPresentationForStart() {
        terminalPresentation?.state = .connecting
        terminalPresentation?.outcome = nil
        terminalPresentation?.emulatorFailure = nil
        terminalPresentation?.startFailure = nil
        terminalPresentation?.pasteCandidate = nil
    }

    private func connectTerminal(
        request: SSHTerminalSessionRequest,
        unsavedPassphrase: String?
    ) async throws -> AsyncStream<SSHTerminalCoordinatorEvent> {
        let adapter = try makeTerminalAdapter(for: request)
        terminalAdapter = adapter
        try await adapter.load()
        await adapter.focus()
        let stream = try await terminalCoordinator.start(
            request: request,
            unsavedPassphrase: unsavedPassphrase.map { Data($0.utf8) }
        )
        terminalSecurityPrompt = nil
        if let terminalPendingSize {
            try await terminalCoordinator.resize(
                requestID: request.id,
                size: terminalPendingSize
            )
        }
        return stream
    }

    private func forwardTerminalEvents(
        _ stream: AsyncStream<SSHTerminalCoordinatorEvent>,
        requestID: UUID
    ) {
        terminalEventTask?.cancel()
        terminalEventTask = Task { [weak self] in
            for await event in stream {
                guard !Task.isCancelled else { return }
                await self?.handleTerminalCoordinatorEvent(
                    event,
                    requestID: requestID
                )
            }
        }
    }

    private func handleTerminalStartFailure(
        _ error: CapsuleError,
        request: SSHTerminalSessionRequest
    ) async {
        if error == .credentialPassphraseRequired {
            await terminalAdapter?.dispose()
            terminalAdapter = nil
            terminalPresentation?.state = .awaitingCredential
            pendingPassphrase = .terminal(request)
            terminalSecurityPrompt = .passphrase(request.id)
            return
        }
        terminalPresentation?.state = .failed(terminalFailureCategory(error))
        await terminalAdapter?.dispose()
        terminalAdapter = nil
        terminalPresentation?.emulatorFailure = nil
        terminalPresentation?.startFailure = error
    }

    func disconnectTerminal() async {
        guard let requestID = terminalPresentation?.request.id else { return }
        terminalPresentation?.state = .closing
        await terminalCoordinator.close(requestID: requestID)
    }

    func reconnectTerminal() async {
        guard let previous = terminalPresentation,
              previous.isTerminal else { return }
        do {
            await terminalAdapter?.dispose()
            terminalAdapter = nil
            let request = try TerminalRequestFactory.reconnect(
                from: previous.request,
                initialSize: previous.currentSize
            )
            terminalPendingSize = nil
            terminalPresentation = TerminalPresentation(request: request)
            await startTerminal(request: request, unsavedPassphrase: nil)
        } catch {
            show(error)
        }
    }

    func cancelTerminal(for hostID: UUID) async {
        guard terminalPresentation?.request.host.id == hostID else { return }
        await cancelTerminal()
    }

    func cancelTerminal() async {
        terminalEventTask?.cancel()
        terminalEventTask = nil
        await terminalCoordinator.cancelAll()
        await terminalAdapter?.dispose()
        terminalAdapter = nil
        if case .terminal = pendingPassphrase { pendingPassphrase = nil }
        if pendingTrust?.terminalRequest != nil { pendingTrust = nil }
        terminalSecurityPrompt = nil
        terminalPendingSize = nil
        terminalPresentation = nil
    }

    func dismissTerminal() async {
        guard terminalPresentation?.isTerminal == true else { return }
        await terminalAdapter?.dispose()
        terminalAdapter = nil
        terminalEventTask?.cancel()
        terminalEventTask = nil
        terminalPendingSize = nil
        terminalPresentation = nil
    }

    func abortPendingTerminal() async {
        guard terminalPresentation?.outcome == nil else { return }
        await cancelTerminal()
    }

    func resizeTerminalViewport(_ size: CGSize) async {
        guard let adapter = terminalAdapter,
              terminalPresentation?.outcome == nil else { return }
        let columns = min(500, max(2, Int((size.width - 16) / 9)))
        let rows = min(300, max(1, Int((size.height - 16) / 18)))
        do {
            let terminalSize = try TerminalSize(columns: columns, rows: rows)
            terminalPendingSize = terminalSize
            terminalPresentation?.latestSize = terminalSize
            try await adapter.resize(terminalSize)
        } catch {
            await failTerminal(error as? CapsuleError ?? .terminalResizeFailed)
        }
    }

    func confirmTerminalPaste() async {
        guard let candidate = terminalPresentation?.pasteCandidate else { return }
        terminalPresentation?.pasteCandidate = nil
        await sendTerminalInput(TerminalPasteSafetyPolicy.confirm(candidate))
    }

    func rejectTerminalPaste() {
        terminalPresentation?.pasteCandidate = nil
    }

    func abortTerminalSecurityPrompt() {
        pendingTrust = nil
        if case .terminal = pendingPassphrase { pendingPassphrase = nil }
        terminalSecurityPrompt = nil
    }

    func requestTerminalHandoff() {
        terminalPresentation?.handoffConfirmationRequested = true
    }

    func performTerminalHandoff() {
        guard let host = terminalPresentation?.request.host else { return }
        terminalPresentation?.handoffConfirmationRequested = false
        do {
            try TerminalSystemHandoff.open(host)
        } catch {
            show(error)
        }
    }

    func prepareForTermination() async {
        await stopBackgroundRefresh()
        await cancelTerminal()
        await cancelAllRemoteCommands()
        await cancelRemoteDocker()
        await cancelLocalRuntimeOperation()
        await cancelLocalRuntimeResources()
        await refreshCoordinator.cancelAll()
    }

    func failTerminalPresentation(_ error: CapsuleError) async {
        guard terminalPresentation?.startFailure == nil else { return }
        await failTerminal(error)
    }

    private func makeTerminalAdapter(
        for request: SSHTerminalSessionRequest
    ) throws -> TerminalEmulatorAdapter {
        try TerminalEmulatorAdapter(
            sessionID: request.id,
            initialSize: request.initialSize,
            maximumChunkBytes: request.streamPolicy.maximumInboundChunkBytes,
            onEvent: { [weak self] event in
                Task { @MainActor [weak self] in
                    await self?.handleTerminalEmulatorEvent(
                        event,
                        requestID: request.id
                    )
                }
            }
        )
    }

    private func handleTerminalCoordinatorEvent(
        _ event: SSHTerminalCoordinatorEvent,
        requestID: UUID
    ) async {
        guard terminalPresentation?.request.id == requestID else { return }
        switch event {
        case .state(let state):
            terminalPresentation?.state = state
        case .output(let chunk):
            guard let adapter = terminalAdapter else {
                await failTerminal(.terminalEmulatorFailed)
                return
            }
            do {
                try await adapter.write(token: chunk.token, bytes: chunk.bytes)
                try await terminalCoordinator.acknowledgeOutput(
                    requestID: requestID,
                    token: chunk.token
                )
            } catch {
                await failTerminal(
                    error as? CapsuleError ?? .terminalEmulatorFailed
                )
            }
        case .terminated(let outcome):
            await handleTerminalOutcome(outcome, requestID: requestID)
        }
    }

    private func handleTerminalEmulatorEvent(
        _ event: TerminalEmulatorAdapter.Event,
        requestID: UUID
    ) async {
        guard terminalPresentation?.request.id == requestID else { return }
        switch event {
        case .ready, .acknowledged:
            return
        case .input(let bytes):
            await sendTerminalInput(bytes)
        case .resize(let size):
            terminalPendingSize = size
            terminalPresentation?.latestSize = size
            do {
                try await terminalCoordinator.resize(
                    requestID: requestID,
                    size: size
                )
            } catch let error as CapsuleError where error == .terminalSessionNotFound {
                return
            } catch {
                await failTerminal(error as? CapsuleError ?? .terminalResizeFailed)
            }
        case .paste(let candidate):
            if candidate.summary.requiresConfirmation {
                terminalPresentation?.pasteCandidate = candidate
            } else {
                await sendTerminalInput(candidate.bytes)
            }
        case .scrollbackTruncated:
            terminalPresentation?.isScrollbackTruncated = true
        case .failed(let error):
            guard terminalPresentation?.startFailure == nil else { return }
            terminalPresentation?.emulatorFailure = error
            await failTerminal(error)
        }
    }

    private func sendTerminalInput(_ bytes: Data) async {
        guard let requestID = terminalPresentation?.request.id else { return }
        do {
            try await terminalCoordinator.sendInput(
                requestID: requestID,
                bytes: bytes
            )
        } catch {
            await failTerminal(error as? CapsuleError ?? .connectionFailed(.transport))
        }
    }

    private func failTerminal(_ error: CapsuleError) async {
        guard terminalPresentation?.startFailure == nil,
              let requestID = terminalPresentation?.request.id else { return }
        terminalPresentation?.emulatorFailure = error
        await terminalCoordinator.fail(requestID: requestID, error: error)
    }

    private func handleTerminalOutcome(
        _ outcome: SSHTerminalCoordinatedOutcome,
        requestID: UUID
    ) async {
        guard terminalPresentation?.request.id == requestID else { return }
        switch outcome.terminal {
        case .completed:
            terminalPresentation?.state = .closed
            terminalPresentation?.outcome = outcome
            terminalPresentation?.emulatorFailure = nil
        case .failed(let failure):
            switch failure.error {
            case .trustRequired(let presentation):
                await suspendTerminalForTrust(
                    requestID: requestID,
                    previous: nil,
                    presented: presentation
                )
                return
            case .hostKeyChanged(let previous, let presented):
                await suspendTerminalForTrust(
                    requestID: requestID,
                    previous: previous,
                    presented: presented
                )
                do {
                    try await store.appendAudit(
                        AuditRecord(
                            kind: .knownHostChanged,
                            hostID: terminalPresentation?.request.host.id,
                            outcome: .blocked,
                            summary: "Changed SSH host key blocked"
                        )
                    )
                } catch {
                    show(error)
                }
                return
            default:
                terminalPresentation?.state = .failed(failure.failure)
                terminalPresentation?.outcome = outcome
            }
        }
        await terminalAdapter?.dispose()
        terminalAdapter = nil
    }

    private func suspendTerminalForTrust(
        requestID: UUID,
        previous: HostKeyPresentation?,
        presented: HostKeyPresentation
    ) async {
        guard let request = terminalPresentation?.request,
              request.id == requestID else { return }
        terminalPresentation?.state = .awaitingTrust
        terminalPresentation?.outcome = nil
        await terminalAdapter?.dispose()
        terminalAdapter = nil
        pendingTrust = PendingTrust(
            hostID: request.host.id,
            previous: previous,
            presented: presented,
            remoteCommandRequest: nil,
            terminalRequest: request,
            remoteDockerRefreshRequest: nil,
            remoteDockerReadRequest: nil
        )
        terminalSecurityPrompt = .trust(request.id)
    }

    private func terminalFailureCategory(_ error: CapsuleError) -> SSHTerminalFailure {
        switch error {
        case .credentialPassphraseRequired, .vaultLocked, .vaultMissing,
             .credentialMissing, .missingCredentialReference:
            .credential
        case .terminalResourceMissing, .terminalResourceIntegrityFailed,
             .terminalEmulatorFailed, .invalidTerminalBridgeMessage:
            .emulation
        case .storageReadFailed, .storageWriteFailed:
            .persistence
        default:
            .transport
        }
    }
}
