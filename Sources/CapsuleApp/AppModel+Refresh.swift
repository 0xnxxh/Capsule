import CapsuleCore
import Foundation
import SwiftUI

extension AppModel {
    func refreshSelectedHost() async {
        guard let host = selectedHost else { return }
        await refresh(hostID: host.id, unsavedPassphrase: nil)
    }

    func refresh(hostID: UUID, unsavedPassphrase: String?) async {
        guard ensureWritable() else { return }
        guard let host = document.hosts.first(where: { $0.id == hostID }),
              let reference = credentialReference(for: host) else {
            show(CapsuleError.missingCredentialReference)
            return
        }
        guard vaultState == .unlocked else {
            show(CapsuleError.vaultLocked)
            return
        }

        do {
            let secret = try await vault.credential(id: reference.vaultEntryID)
            if case .privateKey(_, let savedPassphrase) = secret,
               reference.kind == .privateKeyWithPassphrase,
               savedPassphrase == nil,
               unsavedPassphrase == nil {
                pendingPassphrase = .refresh(hostID)
                return
            }
        } catch {
            show(error)
            return
        }

        activeProbeHostIDs.insert(hostID)
        let outcome = await refreshCoordinator.refresh(
            hostID: hostID,
            trigger: .manual,
            unsavedPassphrase: unsavedPassphrase.map { Data($0.utf8) }
        )
        await handle(outcome, hostID: hostID, allowUserInteraction: true)
        activeProbeHostIDs = await refreshCoordinator.activeHostIDs()
        await reload()
    }

    func handleScenePhase(_ phase: ScenePhase) async {
        sceneIsActive = phase == .active
        if sceneIsActive {
            startFreshnessTicker()
        } else {
            stopFreshnessTicker()
            await cancelRemoteDocker()
        }
        await updateBackgroundRefresh()
    }

    func updateBackgroundRefresh() async {
        guard sceneIsActive,
              vaultState == .unlocked,
              startupBlocker == nil,
              !localDataRestoreInProgress else {
            await stopBackgroundRefresh()
            return
        }
        await backgroundRefreshScheduler.start { [weak self] in
            await self?.refreshAllHostsInBackground()
        }
    }

    func stopBackgroundRefresh() async {
        await backgroundRefreshScheduler.stop { [refreshCoordinator] in
            await refreshCoordinator.cancelAll()
        }
        activeProbeHostIDs = []
    }

    private func startFreshnessTicker() {
        guard freshnessTicker == nil else { return }
        freshnessNow = Date()
        freshnessTicker = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(60))
                } catch {
                    break
                }
                self?.freshnessNow = Date()
            }
        }
    }

    private func stopFreshnessTicker() {
        freshnessTicker?.cancel()
        freshnessTicker = nil
    }

    private func refreshAllHostsInBackground() async {
        let hostIDs = document.hosts.map(\.id)
        guard !hostIDs.isEmpty else { return }
        activeProbeHostIDs.formUnion(hostIDs)

        let outcomes = await withTaskCancellationHandler {
            await refreshCoordinator.refreshAll(
                hostIDs: hostIDs,
                trigger: .background
            )
        } onCancel: { [refreshCoordinator] in
            Task { await refreshCoordinator.cancelAll() }
        }

        for (hostID, outcome) in outcomes {
            await handle(outcome, hostID: hostID, allowUserInteraction: false)
        }
        activeProbeHostIDs = await refreshCoordinator.activeHostIDs()
        await reload()
    }

    private func handle(
        _ outcome: HostRefreshOutcome,
        hostID: UUID,
        allowUserInteraction: Bool
    ) async {
        switch outcome {
        case .succeeded, .alreadyRunning, .cancelled:
            return
        case .failed(let error):
            if allowUserInteraction { show(error) }
        case .userActionRequired(let error):
            guard allowUserInteraction else { return }
            switch error {
            case .trustRequired(let presentation):
                pendingTrust = PendingTrust(
                    hostID: hostID,
                    previous: nil,
                    presented: presentation,
                    remoteCommandRequest: nil,
                    terminalRequest: nil,
                    remoteDockerRefreshRequest: nil,
                    remoteDockerReadRequest: nil
                )
            case .hostKeyChanged(let previous, let presented):
                pendingTrust = PendingTrust(
                    hostID: hostID,
                    previous: previous,
                    presented: presented,
                    remoteCommandRequest: nil,
                    terminalRequest: nil,
                    remoteDockerRefreshRequest: nil,
                    remoteDockerReadRequest: nil
                )
                do {
                    try await store.appendAudit(
                        AuditRecord(
                            kind: .knownHostChanged,
                            hostID: hostID,
                            outcome: .blocked,
                            summary: "Changed SSH host key blocked"
                        )
                    )
                } catch {
                    show(error)
                }
            case .credentialPassphraseRequired:
                pendingPassphrase = .refresh(hostID)
            default:
                show(error)
            }
        }
    }
}
