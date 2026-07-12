import CapsuleCore
import Foundation

extension AppModel {
    func remoteDockerPresentation(
        for host: CapsuleCore.Host
    ) -> RemoteDockerPresentation {
        guard let presentation = remoteDockerPresentations[host.id],
              presentation.host == host else {
            return RemoteDockerPresentation(host: host)
        }
        return presentation
    }

    func refreshRemoteDocker(hostID: UUID) async {
        guard let host = document.hosts.first(where: { $0.id == hostID }) else {
            show(RemoteDockerFailure.requestStale)
            return
        }
        do {
            let request = try RemoteDockerRefreshRequest(
                host: host,
                timeoutSeconds: 30
            )
            await refreshRemoteDocker(request: request, unsavedPassphrase: nil)
        } catch {
            show(error)
        }
    }

    func refreshRemoteDocker(
        request: RemoteDockerRefreshRequest,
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
            host: request.host,
            passphrase: unsavedPassphrase,
            pending: .remoteDockerRefresh(request)
        ) else { return }

        activeRemoteDockerRequest = .refresh(request)
        cancelledRemoteDockerRequestIDs.remove(request.id)
        defer {
            if activeRemoteDockerRequest?.id == request.id {
                activeRemoteDockerRequest = nil
            }
            cancelledRemoteDockerRequestIDs.remove(request.id)
        }

        do {
            let outcome = try await remoteDockerCoordinator.refresh(
                request: request,
                unsavedPassphrase: unsavedPassphrase.map { Data($0.utf8) }
            )
            guard !cancelledRemoteDockerRequestIDs.contains(request.id),
                  outcome.requestID == request.id,
                  outcome.hostID == request.host.id else { return }
            remoteDockerPresentations[request.host.id] = RemoteDockerPresentation(
                host: request.host,
                state: outcome.state,
                detail: remoteDockerPresentations[request.host.id]?.detail ?? .idle,
                mutation: remoteDockerPresentations[request.host.id]?.mutation ?? .idle,
                auditPersistenceFailed: outcome.auditPersistenceFailed
            )
            freshnessNow = Date()
            if let failure = outcome.terminalFailure {
                await handleRemoteDockerFailure(
                    failure,
                    refreshRequest: request,
                    readRequest: nil
                )
            }
        } catch let failure as RemoteDockerFailure {
            guard !cancelledRemoteDockerRequestIDs.contains(request.id) else {
                return
            }
            await handleRemoteDockerFailure(
                failure,
                refreshRequest: request,
                readRequest: nil
            )
        } catch {
            show(error)
        }
    }

    func readRemoteDocker(
        _ operation: RemoteDockerReadOperation,
        hostID: UUID
    ) async {
        guard let host = document.hosts.first(where: { $0.id == hostID }),
              let snapshot = remoteDockerPresentations[hostID]?.state.lastSuccess else {
            show(RemoteDockerFailure.requestStale)
            return
        }
        do {
            let request = try RemoteDockerReadRequest(
                host: host,
                operation: operation,
                capabilityVersion: snapshot.capabilityVersion,
                sampledAt: Date(),
                timeoutSeconds: 30
            )
            await readRemoteDocker(request: request, unsavedPassphrase: nil)
        } catch {
            show(error)
        }
    }

    func readRemoteDocker(
        request: RemoteDockerReadRequest,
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
            host: request.host,
            passphrase: unsavedPassphrase,
            pending: .remoteDockerRead(request)
        ) else { return }

        activeRemoteDockerRequest = .read(request)
        cancelledRemoteDockerRequestIDs.remove(request.id)
        updateDockerDetail(hostID: request.hostID, detail: .running(request.operation))
        defer {
            if activeRemoteDockerRequest?.id == request.id {
                activeRemoteDockerRequest = nil
            }
            cancelledRemoteDockerRequestIDs.remove(request.id)
        }

        do {
            let outcome = try await remoteDockerCoordinator.read(
                request: request,
                unsavedPassphrase: unsavedPassphrase.map { Data($0.utf8) }
            )
            guard !cancelledRemoteDockerRequestIDs.contains(request.id),
                  outcome.requestID == request.id,
                  outcome.hostID == request.hostID else { return }
            switch outcome.terminal {
            case .succeeded(let result):
                updateDockerDetail(hostID: request.hostID, detail: .succeeded(result))
            case .failed(let failure):
                updateDockerDetail(hostID: request.hostID, detail: .failed(failure))
                await handleRemoteDockerFailure(
                    failure,
                    refreshRequest: nil,
                    readRequest: request
                )
            }
            updateDockerAuditFailure(
                hostID: request.hostID,
                value: outcome.auditPersistenceFailed
            )
        } catch let failure as RemoteDockerFailure {
            guard !cancelledRemoteDockerRequestIDs.contains(request.id) else {
                return
            }
            updateDockerDetail(hostID: request.hostID, detail: .failed(failure))
            await handleRemoteDockerFailure(
                failure,
                refreshRequest: nil,
                readRequest: request
            )
        } catch {
            show(error)
        }
    }

    func cancelRemoteDocker(for hostID: UUID) async {
        if activeRemoteDockerRequest?.hostID == hostID {
            await cancelRemoteDocker()
            return
        }
        clearPendingDockerHost(hostID)
        dismissRemoteDockerMutation(hostID: hostID)
    }

    func cancelRemoteDocker() async {
        guard let active = activeRemoteDockerRequest else {
            if let hostID = selectedHostID {
                clearPendingDockerHost(hostID)
                dismissRemoteDockerMutation(hostID: hostID)
            }
            return
        }
        cancelledRemoteDockerRequestIDs.insert(active.id)
        await remoteDockerCoordinator.cancel(requestID: active.id)
        if activeRemoteDockerRequest?.id == active.id {
            activeRemoteDockerRequest = nil
        }
        if case .read = active {
            updateDockerDetail(hostID: active.hostID, detail: .idle)
        }
        clearPendingDockerRequest(active.id)
    }

    func prepareRemoteDockerCredential(
        host: CapsuleCore.Host,
        passphrase: String?,
        pending: PendingPassphrase
    ) async -> Bool {
        guard let current = document.hosts.first(where: { $0.id == host.id }),
              current == host,
              let reference = credentialReference(for: current) else {
            show(RemoteDockerFailure.requestStale)
            return false
        }
        do {
            let secret = try await vault.credential(id: reference.vaultEntryID)
            if case .privateKey(_, let savedPassphrase) = secret,
               reference.kind == .privateKeyWithPassphrase,
               savedPassphrase == nil,
               passphrase == nil {
                pendingPassphrase = pending
                return false
            }
            return true
        } catch {
            show(error)
            return false
        }
    }

    private func handleRemoteDockerFailure(
        _ failure: RemoteDockerFailure,
        refreshRequest: RemoteDockerRefreshRequest?,
        readRequest: RemoteDockerReadRequest?
    ) async {
        switch failure {
        case .ssh(.trustRequired(let presentation)):
            pendingTrust = PendingTrust(
                hostID: refreshRequest?.host.id ?? readRequest?.hostID ?? UUID(),
                previous: nil,
                presented: presentation,
                remoteCommandRequest: nil,
                terminalRequest: nil,
                remoteDockerRefreshRequest: refreshRequest,
                remoteDockerReadRequest: readRequest
            )
        case .ssh(.hostKeyChanged(let previous, let presented)):
            pendingTrust = PendingTrust(
                hostID: refreshRequest?.host.id ?? readRequest?.hostID ?? UUID(),
                previous: previous,
                presented: presented,
                remoteCommandRequest: nil,
                terminalRequest: nil,
                remoteDockerRefreshRequest: refreshRequest,
                remoteDockerReadRequest: readRequest
            )
            do {
                try await store.appendAudit(
                    AuditRecord(
                        kind: .knownHostChanged,
                        hostID: pendingTrust?.hostID,
                        outcome: .blocked,
                        summary: "Changed SSH host key blocked"
                    )
                )
            } catch {
                show(error)
            }
        case .ssh(.credentialPassphraseRequired):
            if let refreshRequest {
                pendingPassphrase = .remoteDockerRefresh(refreshRequest)
            } else if let readRequest {
                pendingPassphrase = .remoteDockerRead(readRequest)
            }
        case .ssh(.operationCancelled):
            return
        default:
            show(failure)
        }
    }

    private func updateDockerDetail(
        hostID: UUID,
        detail: RemoteDockerPresentation.Detail
    ) {
        guard var presentation = remoteDockerPresentations[hostID] else {
            return
        }
        presentation.detail = detail
        remoteDockerPresentations[hostID] = presentation
    }

    private func updateDockerAuditFailure(hostID: UUID, value: Bool) {
        guard var presentation = remoteDockerPresentations[hostID] else {
            return
        }
        presentation.auditPersistenceFailed = value
        remoteDockerPresentations[hostID] = presentation
    }

    private func clearPendingDockerRequest(_ requestID: UUID) {
        if pendingTrust?.remoteDockerRefreshRequest?.id == requestID
            || pendingTrust?.remoteDockerReadRequest?.id == requestID
            || pendingTrust?.remoteDockerMutationIntent?.id == requestID
            || pendingTrust?.remoteDockerMutationExecution?.plan.request.id
                == requestID {
            pendingTrust = nil
        }
        switch pendingPassphrase {
        case .remoteDockerRefresh(let request) where request.id == requestID:
            pendingPassphrase = nil
        case .remoteDockerRead(let request) where request.id == requestID:
            pendingPassphrase = nil
        case .remoteDockerMutationPreparation(let intent)
            where intent.id == requestID:
            pendingPassphrase = nil
        case .remoteDockerMutationExecution(let execution)
            where execution.plan.request.id == requestID:
            pendingPassphrase = nil
        default:
            break
        }
    }

    private func clearPendingDockerHost(_ hostID: UUID) {
        if pendingTrust?.hostID == hostID,
           pendingTrust?.remoteDockerRefreshRequest != nil
            || pendingTrust?.remoteDockerReadRequest != nil
            || pendingTrust?.remoteDockerMutationIntent != nil
            || pendingTrust?.remoteDockerMutationExecution != nil {
            pendingTrust = nil
        }
        switch pendingPassphrase {
        case .remoteDockerRefresh(let request) where request.host.id == hostID:
            pendingPassphrase = nil
        case .remoteDockerRead(let request) where request.hostID == hostID:
            pendingPassphrase = nil
        case .remoteDockerMutationPreparation(let intent)
            where intent.host.id == hostID:
            pendingPassphrase = nil
        case .remoteDockerMutationExecution(let execution)
            where execution.plan.request.hostID == hostID:
            pendingPassphrase = nil
        default:
            break
        }
    }
}

private extension AppModel {
    func show(_ failure: RemoteDockerFailure) {
        alertMessage = failure.localizedMessage(
            locale: AppPreferenceStore().language.locale
        )
    }
}
