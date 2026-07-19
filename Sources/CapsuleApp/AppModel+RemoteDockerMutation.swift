import CapsuleCore
import Foundation

extension AppModel {
    func prepareRemoteDockerMutation(
        _ action: RemoteDockerMutationAction,
        hostID: UUID
    ) async {
        guard let host = document.hosts.first(where: { $0.id == hostID }) else {
            show(RemoteDockerFailure.requestStale)
            return
        }
        do {
            let intent = try RemoteDockerMutationIntent(
                host: host,
                action: action,
                timeoutSeconds: 30
            )
            await prepareRemoteDockerMutation(
                intent: intent,
                unsavedPassphrase: nil
            )
        } catch {
            show(error)
        }
    }

    func prepareRemoteDockerMutation(
        intent: RemoteDockerMutationIntent,
        unsavedPassphrase: String?
    ) async {
        guard ensureWritable(), vaultState == .unlocked else {
            if vaultState != .unlocked { show(CapsuleError.vaultLocked) }
            return
        }
        guard activeRemoteDockerRequest == nil else {
            alertMessage = CapsuleCopy.localized(
                "docker.error.active",
                locale: AppPreferenceStore().language.locale
            )
            return
        }
        guard await prepareRemoteDockerCredential(
            host: intent.host,
            passphrase: unsavedPassphrase,
            pending: .remoteDockerMutationPreparation(intent)
        ) else { return }
        updateDockerMutation(
            host: intent.host,
            mutation: .preparing(intent)
        )

        activeRemoteDockerRequest = .mutationPreparation(intent)
        cancelledRemoteDockerRequestIDs.remove(intent.id)
        defer {
            if activeRemoteDockerRequest?.id == intent.id {
                activeRemoteDockerRequest = nil
            }
            cancelledRemoteDockerRequestIDs.remove(intent.id)
        }

        do {
            let plan = try await remoteDockerCoordinator.prepare(
                intent: intent,
                unsavedPassphrase: unsavedPassphrase.map { Data($0.utf8) }
            )
            guard !cancelledRemoteDockerRequestIDs.contains(intent.id),
                  plan.request.id == intent.id,
                  plan.request.hostID == intent.host.id else { return }
            await updateDockerStateFromCoordinator(host: intent.host)
            updateDockerMutation(host: intent.host, mutation: .reviewing(plan))
        } catch let failure as RemoteDockerFailure {
            if cancelledRemoteDockerRequestIDs.contains(intent.id) {
                updateDockerMutation(host: intent.host, mutation: .idle)
                return
            }
            await handleRemoteDockerMutationFailure(
                failure,
                intent: intent,
                execution: nil
            )
        } catch {
            updateDockerMutation(
                host: intent.host,
                mutation: .failed(.ssh(.connectionFailed(.transport)))
            )
            show(error)
        }
    }

    func executeRemoteDockerMutation(
        plan: RemoteDockerMutationPlan,
        elevatedConfirmed: Bool
    ) async {
        let confirmation = RemoteDockerMutationConfirmation(
            plan: plan,
            previewConfirmed: true,
            elevatedConfirmed: elevatedConfirmed
        )
        await executeRemoteDockerMutation(
            execution: PendingRemoteDockerMutationExecution(
                plan: plan,
                confirmation: confirmation
            ),
            unsavedPassphrase: nil
        )
    }

    func executeRemoteDockerMutation(
        execution: PendingRemoteDockerMutationExecution,
        unsavedPassphrase: String?
    ) async {
        let plan = execution.plan
        guard ensureWritable(), vaultState == .unlocked else {
            if vaultState != .unlocked { show(CapsuleError.vaultLocked) }
            return
        }
        guard activeRemoteDockerRequest == nil else {
            alertMessage = CapsuleCopy.localized(
                "docker.error.active",
                locale: AppPreferenceStore().language.locale
            )
            return
        }
        guard currentMutationPlan(hostID: plan.request.hostID) == plan else {
            show(RemoteDockerFailure.confirmationMismatch)
            return
        }
        guard await prepareRemoteDockerCredential(
            host: plan.request.host,
            passphrase: unsavedPassphrase,
            pending: .remoteDockerMutationExecution(execution)
        ) else { return }
        updateDockerMutation(
            host: plan.request.host,
            mutation: .executing(plan)
        )

        activeRemoteDockerRequest = .mutationExecution(plan)
        cancelledRemoteDockerRequestIDs.remove(plan.request.id)
        defer {
            if activeRemoteDockerRequest?.id == plan.request.id {
                activeRemoteDockerRequest = nil
            }
            cancelledRemoteDockerRequestIDs.remove(plan.request.id)
        }

        do {
            let outcome = try await remoteDockerCoordinator.mutate(
                plan: plan,
                confirmation: execution.confirmation,
                unsavedPassphrase: unsavedPassphrase.map { Data($0.utf8) }
            )
            guard outcome.requestID == plan.request.id,
                  outcome.hostID == plan.request.hostID else {
                throw RemoteDockerFailure.requestMismatch
            }
            await updateDockerStateFromCoordinator(host: plan.request.host)
            updateDockerMutation(
                host: plan.request.host,
                mutation: .finished(plan, outcome),
                auditPersistenceFailed: outcome.auditPersistenceFailed
            )
        } catch let failure as RemoteDockerFailure {
            await updateDockerStateFromCoordinator(host: plan.request.host)
            await handleRemoteDockerMutationFailure(
                failure,
                intent: nil,
                execution: execution
            )
        } catch {
            updateDockerMutation(
                host: plan.request.host,
                mutation: .failed(.ssh(.connectionFailed(.transport)))
            )
            show(error)
        }
    }

    func dismissRemoteDockerMutation(hostID: UUID) {
        guard activeRemoteDockerRequest?.hostID != hostID,
              let host = document.hosts.first(where: { $0.id == hostID }) else {
            return
        }
        updateDockerMutation(host: host, mutation: .idle)
    }

    private func currentMutationPlan(
        hostID: UUID
    ) -> RemoteDockerMutationPlan? {
        guard let presentation = remoteDockerPresentations[hostID] else {
            return nil
        }
        switch presentation.mutation {
        case .reviewing(let plan), .executing(let plan),
             .finished(let plan, _):
            return plan
        default:
            return nil
        }
    }

    private func updateDockerStateFromCoordinator(
        host: CapsuleCore.Host
    ) async {
        let state = await remoteDockerCoordinator.state(for: host.id)
        guard var presentation = remoteDockerPresentations[host.id],
              presentation.host == host else {
            remoteDockerPresentations[host.id] = RemoteDockerPresentation(
                host: host,
                state: state
            )
            freshnessNow = Date()
            return
        }
        presentation.state = state
        remoteDockerPresentations[host.id] = presentation
        freshnessNow = Date()
    }

    private func updateDockerMutation(
        host: CapsuleCore.Host,
        mutation: RemoteDockerPresentation.Mutation,
        auditPersistenceFailed: Bool? = nil
    ) {
        var presentation = remoteDockerPresentations[host.id]
            ?? RemoteDockerPresentation(host: host)
        guard presentation.host == host else { return }
        presentation.mutation = mutation
        if let auditPersistenceFailed {
            presentation.auditPersistenceFailed = auditPersistenceFailed
        }
        remoteDockerPresentations[host.id] = presentation
    }

    private func handleRemoteDockerMutationFailure(
        _ failure: RemoteDockerFailure,
        intent: RemoteDockerMutationIntent?,
        execution: PendingRemoteDockerMutationExecution?
    ) async {
        let host = intent?.host ?? execution?.plan.request.host
        guard let host else { return }
        switch failure {
        case .ssh(.trustRequired(let presented)):
            pendingTrust = PendingTrust(
                hostID: host.id,
                previous: nil,
                presented: presented,
                remoteCommandRequest: nil,
                terminalRequest: nil,
                remoteDockerRefreshRequest: nil,
                remoteDockerReadRequest: nil,
                remoteDockerMutationIntent: intent,
                remoteDockerMutationExecution: execution
            )
        case .ssh(.hostKeyChanged(let previous, let presented)):
            pendingTrust = PendingTrust(
                hostID: host.id,
                previous: previous,
                presented: presented,
                remoteCommandRequest: nil,
                terminalRequest: nil,
                remoteDockerRefreshRequest: nil,
                remoteDockerReadRequest: nil,
                remoteDockerMutationIntent: intent,
                remoteDockerMutationExecution: execution
            )
            do {
                try await store.appendAudit(
                    AuditRecord(
                        kind: .knownHostChanged,
                        hostID: host.id,
                        outcome: .blocked,
                        summary: "Changed SSH host key blocked"
                    )
                )
            } catch {
                show(error)
            }
        case .ssh(.credentialPassphraseRequired):
            if let intent {
                pendingPassphrase = .remoteDockerMutationPreparation(intent)
            } else if let execution {
                pendingPassphrase = .remoteDockerMutationExecution(execution)
            }
        default:
            updateDockerMutation(host: host, mutation: .failed(failure))
            if failure != .ssh(.operationCancelled) { show(failure) }
        }
    }
}
