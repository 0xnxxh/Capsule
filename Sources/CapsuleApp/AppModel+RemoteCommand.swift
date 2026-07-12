import CapsuleCore
import Foundation

extension AppModel {
    func remoteCommandPresentation(
        for hostID: UUID
    ) -> RemoteCommandPresentation? {
        remoteCommandPresentations[hostID]
    }

    func submitRemoteCommand(
        _ request: RemoteCommandExecutionRequest,
        confirmation: RemoteCommandConfirmation
    ) async {
        do {
            try RemoteCommandConfirmation.validate(
                request: request,
                confirmation: confirmation
            )
            await executeRemoteCommand(request, unsavedPassphrase: nil)
        } catch {
            show(error)
        }
    }

    func executeRemoteCommand(
        _ request: RemoteCommandExecutionRequest,
        unsavedPassphrase: String?
    ) async {
        guard ensureWritable() else { return }
        guard vaultState == .unlocked else {
            show(CapsuleError.vaultLocked)
            return
        }
        guard activeRemoteCommandRequest == nil else {
            alertMessage = CapsuleCopy.localized(
                "command.error.active",
                locale: AppPreferenceStore().language.locale
            )
            return
        }

        activeRemoteCommandRequest = request
        remoteCommandPresentations[request.host.id] = makePresentation(
            for: request,
            state: .running,
            auditFailed: false
        )
        defer {
            if activeRemoteCommandRequest?.id == request.id {
                activeRemoteCommandRequest = nil
            }
        }

        do {
            let outcome = try await remoteCommandCoordinator.execute(
                request: request,
                confirmation: RemoteCommandConfirmation(
                    previewConfirmed: true,
                    elevatedConfirmed: true
                ),
                unsavedPassphrase: unsavedPassphrase.map { Data($0.utf8) }
            )
            remoteCommandPresentations[request.host.id] = makePresentation(
                for: request,
                state: presentationState(for: outcome.terminal),
                auditFailed: outcome.auditPersistenceFailed
            )
            await handleRemoteCommandTerminal(
                outcome.terminal,
                request: request
            )
            await reload()
        } catch let error as CapsuleError {
            if error == .credentialPassphraseRequired {
                remoteCommandPresentations.removeValue(forKey: request.host.id)
                pendingPassphrase = .remoteCommand(request)
                return
            }
            remoteCommandPresentations[request.host.id] = makePresentation(
                for: request,
                state: .failed(error),
                auditFailed: false
            )
        } catch {
            show(error)
        }
    }

    func cancelActiveRemoteCommand() async {
        guard let request = activeRemoteCommandRequest else { return }
        await remoteCommandCoordinator.cancel(requestID: request.id)
    }

    func cancelRemoteCommand(for hostID: UUID) async {
        guard activeRemoteCommandRequest?.host.id == hostID else { return }
        await cancelActiveRemoteCommand()
    }

    func cancelAllRemoteCommands() async {
        await remoteCommandCoordinator.cancelAll()
        activeRemoteCommandRequest = nil
        if case .remoteCommand = pendingPassphrase {
            pendingPassphrase = nil
        }
    }

    func saveCommandSnippet(_ draft: CommandSnippetDraft) async -> Bool {
        guard ensureWritable() else { return false }
        do {
            let snippet = try draft.makeSnippet()
            if draft.isNew {
                try await store.createCommandSnippet(snippet)
            } else {
                try await store.updateCommandSnippet(snippet)
            }
            await reload()
            return true
        } catch {
            show(error)
            return false
        }
    }

    func deleteCommandSnippet(_ snippet: CommandSnippet) async {
        guard ensureWritable() else { return }
        do {
            try await store.deleteCommandSnippet(id: snippet.id)
            await reload()
        } catch {
            show(error)
        }
    }

    private func presentationState(
        for terminal: RemoteCommandTerminalOutcome
    ) -> RemoteCommandPresentation.State {
        switch terminal {
        case .succeeded(let result): .succeeded(result)
        case .failed(let error): .failed(error)
        }
    }

    private func makePresentation(
        for request: RemoteCommandExecutionRequest,
        state: RemoteCommandPresentation.State,
        auditFailed: Bool
    ) -> RemoteCommandPresentation {
        RemoteCommandPresentation(
            requestID: request.id,
            hostID: request.host.id,
            displayCommand: request.displayCommand,
            timeoutSeconds: request.timeoutSeconds,
            outputPolicy: request.outputPolicy,
            riskLevel: request.riskLevel,
            state: state,
            auditPersistenceFailed: auditFailed
        )
    }

    private func handleRemoteCommandTerminal(
        _ terminal: RemoteCommandTerminalOutcome,
        request: RemoteCommandExecutionRequest
    ) async {
        guard case .failed(let error) = terminal else { return }
        switch error {
        case .trustRequired(let presentation):
            pendingTrust = PendingTrust(
                hostID: request.host.id,
                previous: nil,
                presented: presentation,
                remoteCommandRequest: request,
                terminalRequest: nil,
                remoteDockerRefreshRequest: nil,
                remoteDockerReadRequest: nil
            )
        case .hostKeyChanged(let previous, let presented):
            pendingTrust = PendingTrust(
                hostID: request.host.id,
                previous: previous,
                presented: presented,
                remoteCommandRequest: request,
                terminalRequest: nil,
                remoteDockerRefreshRequest: nil,
                remoteDockerReadRequest: nil
            )
            do {
                try await store.appendAudit(
                    AuditRecord(
                        kind: .knownHostChanged,
                        hostID: request.host.id,
                        outcome: .blocked,
                        summary: "Changed SSH host key blocked"
                    )
                )
            } catch {
                show(error)
            }
        default:
            return
        }
    }
}
