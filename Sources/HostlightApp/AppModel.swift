import Foundation
import HostlightCore
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    enum Destination: Hashable {
        case allHosts
        case unhealthy
        case audit
        case settings
    }

    struct PendingTrust: Identifiable {
        let id = UUID()
        let hostID: UUID
        let previous: HostKeyPresentation?
        let presented: HostKeyPresentation
    }

    @Published var document = MetadataDocument()
    @Published var destination: Destination = .allHosts
    @Published var selectedHostID: UUID?
    @Published var vaultState: EncryptedCredentialVault.State = .missing
    @Published var pendingTrust: PendingTrust?
    @Published var pendingPassphraseHostID: UUID?
    @Published var activeProbeHostIDs: Set<UUID> = []
    @Published var alertMessage: String?
    @Published var startupBlocker: String?
    @Published var isReady = false

    let paths: ApplicationPaths
    private let store: MetadataStore
    private let vault: EncryptedCredentialVault
    private let probeService = SSHProbeService()
    private var lastKnownAuditHostID: UUID?

    init() {
        let setup: (ApplicationPaths, MetadataStore, EncryptedCredentialVault, String?)
        do {
            let resolvedPaths = try ApplicationPaths.current()
            setup = (
                resolvedPaths,
                try MetadataStore(fileURL: resolvedPaths.metadataURL),
                EncryptedCredentialVault(fileURL: resolvedPaths.vaultURL),
                nil
            )
        } catch {
            let blockedPaths = (try? ApplicationPaths.current())
                ?? ApplicationPaths(dataDirectory: FileManager.default.temporaryDirectory)
            let blockedStoreURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("Hostlight-Blocked-\(UUID().uuidString).json")
            setup = (
                blockedPaths,
                MetadataStore(emptyFileURL: blockedStoreURL),
                EncryptedCredentialVault(fileURL: blockedPaths.vaultURL),
                "Hostlight blocked writes because the existing metadata format could not be read. Data path: \(blockedPaths.metadataURL.path)"
            )
        }
        paths = setup.0
        store = setup.1
        vault = setup.2
        startupBlocker = setup.3
        Task { await reload() }
    }

    var selectedHost: HostlightCore.Host? {
        document.hosts.first { $0.id == selectedHostID }
    }

    var visibleHosts: [HostlightCore.Host] {
        let hosts = destination == .unhealthy
            ? document.hosts.filter { health(for: $0).isUnhealthy }
            : document.hosts
        return hosts.sorted { lhs, rhs in
            let left = health(for: lhs).sortOrder
            let right = health(for: rhs).sortOrder
            return left == right ? lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending : left < right
        }
    }

    func snapshot(for hostID: UUID) -> HostSnapshot? {
        document.snapshots.first { $0.hostID == hostID }
    }

    func credentialReference(for host: HostlightCore.Host) -> CredentialReference? {
        document.credentialReferences.first { $0.id == host.credentialReferenceID }
    }

    func health(for host: HostlightCore.Host) -> HostHealth {
        HostHealth(snapshot: snapshot(for: host.id))
    }

    func reload() async {
        document = await store.currentDocument()
        vaultState = await vault.state()
        if selectedHostID == nil || !document.hosts.contains(where: { $0.id == selectedHostID }) {
            selectedHostID = document.hosts.first?.id
        }
        isReady = true
    }

    func selectHost(_ id: UUID?) {
        selectedHostID = id
        guard let id, lastKnownAuditHostID != id, snapshot(for: id)?.failure != nil else { return }
        lastKnownAuditHostID = id
        Task {
            do {
                try await store.appendAudit(
                    AuditRecord(
                        kind: .lastKnownViewed,
                        hostID: id,
                        outcome: .success,
                        summary: "Last-known Host state viewed"
                    )
                )
                await reload()
            } catch {
                show(error)
            }
        }
    }

    func createVault(masterPassword: String) async {
        guard ensureWritable() else { return }
        await perform {
            try await vault.create(masterPassword: Data(masterPassword.utf8))
            try await store.appendAudit(
                AuditRecord(kind: .vaultCreated, outcome: .success, summary: "Encrypted credential Vault created")
            )
        }
    }

    func unlockVault(masterPassword: String) async {
        guard ensureWritable() else { return }
        await perform {
            try await vault.unlock(masterPassword: Data(masterPassword.utf8))
            try await store.appendAudit(
                AuditRecord(kind: .vaultUnlocked, outcome: .success, summary: "Encrypted credential Vault unlocked")
            )
        }
    }

    func lockVault() async {
        guard ensureWritable() else { return }
        await vault.lock()
        await perform {
            try await store.appendAudit(
                AuditRecord(kind: .vaultLocked, outcome: .success, summary: "Encrypted credential Vault locked")
            )
        }
    }

    func changeMasterPassword(_ password: String) async {
        guard ensureWritable() else { return }
        await perform {
            try await vault.changeMasterPassword(to: Data(password.utf8))
            try await store.appendAudit(
                AuditRecord(
                    kind: .vaultMasterPasswordChanged,
                    outcome: .success,
                    summary: "Vault master password changed"
                )
            )
        }
    }

    func addHost(_ draft: HostDraft) async -> Bool {
        guard ensureWritable() else { return false }
        var createdEntryID: UUID?
        do {
            guard vaultState == .unlocked else { throw HostlightError.vaultLocked }
            let secret = try draft.credential.makeSecret()
            try CredentialValidation.validate(try draft.credential.makeValidationSecret())
            let entry = try await vault.addCredential(
                displayName: draft.credential.displayName,
                secret: secret
            )
            createdEntryID = entry.id
            let reference = CredentialReference(
                kind: draft.credential.kind,
                vaultEntryID: entry.id,
                displayName: draft.credential.displayName
            )
            let host = draft.makeHost(credentialReferenceID: reference.id)
            try await store.addHost(host, credentialReference: reference)
            selectedHostID = host.id
            await reload()
            return true
        } catch {
            if let createdEntryID {
                do {
                    try await vault.deleteCredential(id: createdEntryID)
                } catch {
                    show(HostlightError.storageWriteFailed)
                    return false
                }
            }
            show(error)
            return false
        }
    }

    func updateHost(_ draft: HostDraft) async -> Bool {
        guard ensureWritable() else { return false }
        do {
            guard let id = draft.hostID,
                  let existing = document.hosts.first(where: { $0.id == id }) else {
                throw HostlightError.storageWriteFailed
            }
            var host = draft.makeHost(credentialReferenceID: existing.credentialReferenceID)
            host.createdAt = existing.createdAt
            try HostValidator.validate(
                host,
                existingHosts: document.hosts,
                credentialReferences: document.credentialReferences
            )
            if draft.replaceCredential {
                guard vaultState == .unlocked,
                      let reference = credentialReference(for: existing) else {
                    throw HostlightError.vaultLocked
                }
                let oldEntry = try await vault.credentialEntry(id: reference.vaultEntryID)
                let validationSecret = try draft.credential.makeValidationSecret()
                let newSecret = try draft.credential.makeSecret()
                try CredentialValidation.validate(validationSecret)
                do {
                    try await vault.updateCredential(
                        id: reference.vaultEntryID,
                        displayName: draft.credential.displayName,
                        secret: newSecret
                    )
                    var updatedReference = reference
                    updatedReference.kind = draft.credential.kind
                    updatedReference.displayName = draft.credential.displayName
                    try await store.updateHost(host, credentialReference: updatedReference)
                } catch {
                    try await vault.restoreCredential(oldEntry)
                    throw error
                }
            } else {
                try await store.updateHost(host)
            }
            await reload()
            return true
        } catch {
            show(error)
            return false
        }
    }

    func deleteHost(_ host: HostlightCore.Host, deleteCredential: Bool) async {
        guard ensureWritable() else { return }
        await perform {
            let reference = credentialReference(for: host)
            if deleteCredential, let reference {
                let oldEntry = try await vault.credentialEntry(id: reference.vaultEntryID)
                try await vault.deleteCredential(id: reference.vaultEntryID)
                do {
                    try await store.deleteHost(
                        id: host.id,
                        credentialReferenceID: reference.id
                    )
                } catch {
                    try await vault.restoreCredential(oldEntry)
                    throw error
                }
            } else {
                try await store.deleteHost(id: host.id)
            }
            selectedHostID = nil
        }
    }

    func refreshSelectedHost() async {
        guard let host = selectedHost else { return }
        await refresh(hostID: host.id, unsavedPassphrase: nil)
    }

    func refresh(hostID: UUID, unsavedPassphrase: String?) async {
        guard ensureWritable() else { return }
        guard let host = document.hosts.first(where: { $0.id == hostID }),
              let reference = credentialReference(for: host) else {
            show(HostlightError.missingCredentialReference)
            return
        }
        guard vaultState == .unlocked else {
            show(HostlightError.vaultLocked)
            return
        }
        do {
            let secret = try await vault.credential(id: reference.vaultEntryID)
            if case .privateKey(_, let savedPassphrase) = secret,
               reference.kind == .privateKeyWithPassphrase,
               savedPassphrase == nil,
               unsavedPassphrase == nil {
                pendingPassphraseHostID = hostID
                return
            }
            activeProbeHostIDs.insert(hostID)
            try await store.appendAudit(
                AuditRecord(
                    kind: .connectionAttempt,
                    hostID: hostID,
                    outcome: .success,
                    summary: "SSH connection attempted",
                    details: ["credentialKind": reference.kind.rawValue]
                )
            )
            try await store.appendAudit(
                AuditRecord(kind: .probeStarted, hostID: hostID, outcome: .success, summary: "Read-only probe started")
            )
            let snapshot = try await probeService.probe(
                host: host,
                credential: secret,
                unsavedPassphrase: unsavedPassphrase.map { Data($0.utf8) },
                knownHost: await store.knownHost(for: hostID),
                timeoutSeconds: document.settings.probeTimeoutSeconds
            )
            try await store.saveSnapshot(snapshot)
            try await store.appendAudit(
                AuditRecord(kind: .probeSucceeded, hostID: hostID, outcome: .success, summary: "Read-only probe succeeded")
            )
        } catch let HostlightError.trustRequired(presentation) {
            pendingTrust = PendingTrust(hostID: hostID, previous: nil, presented: presentation)
        } catch let HostlightError.hostKeyChanged(previous, presented) {
            pendingTrust = PendingTrust(hostID: hostID, previous: previous, presented: presented)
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
        } catch {
            let hostlight = error as? HostlightError ?? .connectionFailed(.tcp)
            let displaysLastKnown = snapshot(for: hostID) != nil
            let failure = ProbeFailure(
                stage: failureStage(for: hostlight),
                code: String(describing: hostlight),
                message: hostlight.localizedDescription
            )
            do {
                try await store.saveProbeFailure(hostID: hostID, failure: failure)
                try await store.appendAudit(
                    AuditRecord(
                        kind: .connectionFailed,
                        hostID: hostID,
                        outcome: hostlight == .operationCancelled ? .cancelled : .failure,
                        summary: failure.message,
                        details: ["stage": failure.stage.rawValue]
                    )
                )
                try await store.appendAudit(
                    AuditRecord(kind: .probeFailed, hostID: hostID, outcome: .failure, summary: failure.message)
                )
                if displaysLastKnown {
                    lastKnownAuditHostID = hostID
                    try await store.appendAudit(
                        AuditRecord(
                            kind: .lastKnownViewed,
                            hostID: hostID,
                            outcome: .success,
                            summary: "Last-known Host state viewed"
                        )
                    )
                }
                show(hostlight)
            } catch {
                show(error)
            }
        }
        activeProbeHostIDs.remove(hostID)
        await reload()
    }

    func acceptPendingTrust() async {
        guard ensureWritable() else { return }
        guard let pendingTrust else { return }
        let record = KnownHostRecord(
            hostID: pendingTrust.hostID,
            algorithm: pendingTrust.presented.algorithm,
            openSSHKey: pendingTrust.presented.openSSHKey,
            fingerprint: pendingTrust.presented.fingerprint
        )
        do {
            try await store.saveKnownHost(record)
            try await store.appendAudit(
                AuditRecord(
                    kind: .knownHostAccepted,
                    hostID: pendingTrust.hostID,
                    outcome: .success,
                    summary: pendingTrust.previous == nil ? "SSH host key accepted" : "Changed SSH host key replaced"
                )
            )
            let hostID = pendingTrust.hostID
            self.pendingTrust = nil
            await reload()
            await refresh(hostID: hostID, unsavedPassphrase: nil)
        } catch {
            show(error)
        }
    }

    func rejectPendingTrust() async {
        guard ensureWritable() else { return }
        guard let pendingTrust else { return }
        do {
            try await store.appendAudit(
                AuditRecord(
                    kind: .knownHostRejected,
                    hostID: pendingTrust.hostID,
                    outcome: .blocked,
                    summary: "SSH host key rejected"
                )
            )
            self.pendingTrust = nil
            await reload()
        } catch {
            show(error)
        }
    }

    func saveSettings(_ settings: AppSettings) async {
        guard ensureWritable() else { return }
        await perform { try await store.updateSettings(settings) }
    }

    func clearAudit() async {
        guard ensureWritable() else { return }
        await perform { try await store.clearAudit() }
    }

    private func perform(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            await reload()
        } catch {
            show(error)
        }
    }

    private func failureStage(for error: HostlightError) -> RemoteFailureStage {
        switch error {
        case .authenticationFailed: .authentication
        case .trustRequired, .hostKeyChanged: .knownHost
        case .operationTimedOut: .timeout
        case .operationCancelled: .cancelled
        case .probeOutputTooLarge, .probeParseFailed: .parse
        case .vaultLocked, .vaultMissing, .vaultAuthenticationFailed, .vaultDamaged, .credentialMissing: .vault
        case .connectionFailed(let stage): stage
        default: .probe
        }
    }

    private func show(_ error: Error) {
        alertMessage = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }

    @discardableResult
    private func ensureWritable() -> Bool {
        guard startupBlocker == nil else {
            alertMessage = startupBlocker
            return false
        }
        return true
    }
}
