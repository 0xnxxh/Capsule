import Foundation
import CapsuleCore
import Observation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    let workspaceState = WorkspaceFeatureState()
    let hostState = HostFeatureState()
    let securityState = SecurityPromptFeatureState()
    let remoteCommandState = RemoteCommandFeatureState()
    let terminalState = TerminalFeatureState()
    let remoteDockerState = RemoteDockerFeatureState()
    let localRuntimeState = LocalRuntimeFeatureState()
    let streamingState = StreamingPresentationFeatureState()

    var document: MetadataDocument {
        get { workspaceState.document }
        set { workspaceState.document = newValue }
    }
    var destination: Destination {
        get { workspaceState.destination }
        set { workspaceState.destination = newValue }
    }
    var selectedHostID: UUID? {
        get { hostState.selectedHostID }
        set { hostState.selectedHostID = newValue }
    }
    var shellCommand: WorkspaceShellCommand? {
        get { workspaceState.shellCommand }
        set { workspaceState.shellCommand = newValue }
    }
    var vaultState: EncryptedCredentialVault.State {
        get { securityState.vaultState }
        set { securityState.vaultState = newValue }
    }
    var pendingTrust: PendingTrust? {
        get { securityState.pendingTrust }
        set { securityState.pendingTrust = newValue }
    }
    var pendingPassphrase: PendingPassphrase? {
        get { securityState.pendingPassphrase }
        set { securityState.pendingPassphrase = newValue }
    }
    var activeProbeHostIDs: Set<UUID> {
        get { hostState.activeProbeHostIDs }
        set { hostState.activeProbeHostIDs = newValue }
    }
    var activeRemoteCommandRequest: RemoteCommandExecutionRequest? {
        get { remoteCommandState.activeRequest }
        set { remoteCommandState.activeRequest = newValue }
    }
    var remoteCommandPresentations: [UUID: RemoteCommandPresentation] {
        get { remoteCommandState.presentations }
        set { remoteCommandState.presentations = newValue }
    }
    var terminalPresentation: TerminalPresentation? {
        get { terminalState.presentation }
        set { terminalState.presentation = newValue }
    }
    var terminalAdapter: TerminalEmulatorAdapter? {
        get { terminalState.adapter }
        set { terminalState.adapter = newValue }
    }
    var terminalSecurityPrompt: TerminalSecurityPrompt? {
        get { terminalState.securityPrompt }
        set { terminalState.securityPrompt = newValue }
    }
    var remoteDockerPresentations: [UUID: RemoteDockerPresentation] {
        get { remoteDockerState.presentations }
        set { remoteDockerState.presentations = newValue }
    }
    var activeRemoteDockerRequest: RemoteDockerActiveRequest? {
        get { remoteDockerState.activeRequest }
        set { remoteDockerState.activeRequest = newValue }
    }
    var localRuntimeDiscovery: LocalRuntimeDiscoveryState {
        get { localRuntimeState.discovery }
        set { localRuntimeState.discovery = newValue }
    }
    var localRuntimeUpdate: LocalRuntimeUpdateState {
        get { localRuntimeState.update }
        set { localRuntimeState.update = newValue }
    }
    var localRuntimeAuditPersistenceFailed: Bool {
        get { localRuntimeState.auditPersistenceFailed }
        set { localRuntimeState.auditPersistenceFailed = newValue }
    }
    var localRuntimeHistoryPersistenceFailed: Bool {
        get { localRuntimeState.historyPersistenceFailed }
        set { localRuntimeState.historyPersistenceFailed = newValue }
    }
    var localRuntimeResources: LocalRuntimeResourceState {
        get { localRuntimeState.resources }
        set { localRuntimeState.resources = newValue }
    }
    var localRuntimeDetail: LocalRuntimeDetailState {
        get { localRuntimeState.detail }
        set { localRuntimeState.detail = newValue }
    }
    var localRuntimeStats: LocalRuntimeResourceSnapshot<LocalContainerStats>? {
        get { localRuntimeState.stats }
        set { localRuntimeState.stats = newValue }
    }
    var localRuntimeResourceAction: LocalRuntimeResourceActionState {
        get { localRuntimeState.resourceAction }
        set { localRuntimeState.resourceAction = newValue }
    }
    var localRuntimeActionProgress: LocalRuntimeActionProgress? {
        get { streamingState.localRuntimeActionProgress }
        set { streamingState.localRuntimeActionProgress = newValue }
    }
    var localRuntimeLogs: LocalRuntimeLogPresentation? {
        get { streamingState.localRuntimeLogs }
        set { streamingState.localRuntimeLogs = newValue }
    }
    var freshnessNow: Date {
        get { hostState.freshnessNow }
        set { hostState.freshnessNow = newValue }
    }
    var alertMessage: String? {
        get { securityState.alertMessage }
        set { securityState.alertMessage = newValue }
    }
    var startupBlocker: String? {
        get { workspaceState.startupBlocker }
        set { workspaceState.startupBlocker = newValue }
    }
    var isReady: Bool {
        get { workspaceState.isReady }
        set { workspaceState.isReady = newValue }
    }
    var localDataRestoreInProgress: Bool {
        get { workspaceState.localDataRestoreInProgress }
        set { workspaceState.localDataRestoreInProgress = newValue }
    }

    let paths: ApplicationPaths
    let store: MetadataStore
    let vault: EncryptedCredentialVault
    let refreshCoordinator: HostRefreshCoordinator
    let remoteCommandCoordinator: RemoteCommandCoordinator
    let terminalCoordinator: SSHTerminalCoordinator
    let remoteDockerCoordinator: RemoteDockerCoordinator
    let backupService: LocalBackupService
    let localRuntimeDependencies: LocalRuntimeDependencies
    let localRuntimeCoreDependencies: LocalRuntimeCoreDependencies
    let backgroundRefreshScheduler = BackgroundRefreshScheduler(
        cadence: HostRefreshPolicy.cadence
    )
    var sceneIsActive = false
    var freshnessTicker: Task<Void, Never>?
    var terminalEventTask: Task<Void, Never>?
    var terminalPendingSize: TerminalSize?
    var cancelledRemoteDockerRequestIDs: Set<UUID> {
        get { remoteDockerState.cancelledRequestIDs }
        set { remoteDockerState.cancelledRequestIDs = newValue }
    }
    var localRuntimeOperationTask: Task<Void, Never>? {
        get { localRuntimeState.operationTask }
        set { localRuntimeState.operationTask = newValue }
    }
    var localRuntimeResourceTask: Task<Void, Never>? {
        get { localRuntimeState.resourceTask }
        set { localRuntimeState.resourceTask = newValue }
    }
    var localRuntimeLogTask: Task<Void, Never>? {
        get { localRuntimeState.logTask }
        set { localRuntimeState.logTask = newValue }
    }
    var localRuntimeLogCoalescer: StreamPresentationCoalescer? {
        get { streamingState.localRuntimeLogCoalescer }
        set { streamingState.localRuntimeLogCoalescer = newValue }
    }
    var localRuntimeActionCoalescer: StreamPresentationCoalescer? {
        get { streamingState.localRuntimeActionCoalescer }
        set { streamingState.localRuntimeActionCoalescer = newValue }
    }
    private var lastKnownAuditHostID: UUID?

    convenience init() {
        self.init(autoReload: true)
    }

    convenience init(autoReload: Bool) {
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
                .appendingPathComponent("Capsule-Blocked-\(UUID().uuidString).json")
            setup = (
                blockedPaths,
                MetadataStore(emptyFileURL: blockedStoreURL),
                EncryptedCredentialVault(fileURL: blockedPaths.vaultURL),
                "Capsule blocked writes because the existing metadata format could not be read. Data path: \(blockedPaths.metadataURL.path)"
            )
        }
        let localRuntimeDependencies: LocalRuntimeDependencies
        let localRuntimeBlocker: String?
        do {
            localRuntimeDependencies = try .current()
            localRuntimeBlocker = nil
        } catch {
            localRuntimeDependencies = .production()
            localRuntimeBlocker = "Capsule blocked Local Runtime fixture mode because its paths or files were unsafe."
        }
        let refreshCoordinator = HostRefreshCoordinator(
            store: setup.1,
            vault: setup.2,
            probe: SSHProbeService(),
            concurrencyLimit: HostRefreshPolicy.concurrencyLimit
        )
        let remoteCommandCoordinator = RemoteCommandCoordinator(
            store: setup.1,
            vault: setup.2,
            executor: RemoteCommandService()
        )
        let terminalService = SSHTerminalService()
        let terminalCoordinator = SSHTerminalCoordinator(
            store: setup.1,
            vault: setup.2,
            executor: SSHTerminalExecutor(service: terminalService)
        )
        let remoteDockerCoordinator = RemoteDockerCoordinator(
            store: setup.1,
            vault: setup.2,
            executor: RemoteDockerService()
        )
        self.init(
            paths: setup.0,
            store: setup.1,
            vault: setup.2,
            refreshCoordinator: refreshCoordinator,
            remoteCommandCoordinator: remoteCommandCoordinator,
            terminalCoordinator: terminalCoordinator,
            remoteDockerCoordinator: remoteDockerCoordinator,
            backupService: LocalBackupService(
                store: setup.1,
                vault: setup.2
            ),
            localRuntimeDependencies: localRuntimeDependencies,
            localRuntimeCoreDependencies: localRuntimeDependencies.makeCoreDependencies(
                store: setup.1
            ),
            startupBlocker: setup.3 ?? localRuntimeBlocker,
            autoReload: autoReload
        )
    }

    init(
        paths: ApplicationPaths,
        store: MetadataStore,
        vault: EncryptedCredentialVault,
        refreshCoordinator: HostRefreshCoordinator,
        remoteCommandCoordinator: RemoteCommandCoordinator,
        terminalCoordinator: SSHTerminalCoordinator,
        remoteDockerCoordinator: RemoteDockerCoordinator? = nil,
        backupService: LocalBackupService,
        localRuntimeDependencies: LocalRuntimeDependencies = .production(),
        localRuntimeCoreDependencies: LocalRuntimeCoreDependencies? = nil,
        startupBlocker: String? = nil,
        autoReload: Bool = false
    ) {
        self.paths = paths
        self.store = store
        self.vault = vault
        self.refreshCoordinator = refreshCoordinator
        self.remoteCommandCoordinator = remoteCommandCoordinator
        self.terminalCoordinator = terminalCoordinator
        self.remoteDockerCoordinator = remoteDockerCoordinator
            ?? RemoteDockerCoordinator(
                store: store,
                vault: vault,
                executor: RemoteDockerService()
            )
        self.backupService = backupService
        self.localRuntimeDependencies = localRuntimeDependencies
        self.localRuntimeCoreDependencies = localRuntimeCoreDependencies
            ?? .production(store: store)
        self.startupBlocker = startupBlocker
        if localRuntimeDependencies.runsUISmoke {
            destination = .localRuntime
        }
        if autoReload { Task { await reload() } }
    }

    isolated deinit {
        freshnessTicker?.cancel()
        localRuntimeOperationTask?.cancel()
        localRuntimeResourceTask?.cancel()
        localRuntimeLogTask?.cancel()
        localRuntimeLogCoalescer?.cancel()
        localRuntimeActionCoalescer?.cancel()
        let scheduler = backgroundRefreshScheduler
        let coordinator = refreshCoordinator
        let remoteCommands = remoteCommandCoordinator
        let terminals = terminalCoordinator
        let remoteDocker = remoteDockerCoordinator
        let localRuntimeCore = localRuntimeCoreDependencies
        Task {
            await scheduler.stop {
                await coordinator.cancelAll()
            }
            await remoteCommands.cancelAll()
            await terminals.cancelAll()
            await remoteDocker.cancelAll()
            await localRuntimeCore.cancelAll()
        }
    }

    func reload() async {
        document = await store.currentDocument()
        vaultState = await vault.state()
        if selectedHostID == nil || !document.hosts.contains(where: { $0.id == selectedHostID }) {
            selectedHostID = document.hosts.first?.id
        }
        isReady = true
    }

    func selectHost(_ id: UUID?) async {
        if terminalPresentation?.request.host.id != id {
            await cancelTerminal()
        }
        if activeRemoteDockerRequest?.hostID != id {
            await cancelRemoteDocker()
        }
        selectedHostID = id
        guard let id,
              lastKnownAuditHostID != id,
              SnapshotFreshness(snapshot: snapshot(for: id), now: freshnessNow).state == .lastKnown else {
            return
        }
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
        await updateBackgroundRefresh()
    }

    func unlockVault(masterPassword: String) async {
        guard ensureWritable() else { return }
        await perform {
            try await vault.unlock(masterPassword: Data(masterPassword.utf8))
            try await store.appendAudit(
                AuditRecord(kind: .vaultUnlocked, outcome: .success, summary: "Encrypted credential Vault unlocked")
            )
        }
        await updateBackgroundRefresh()
    }

    func lockVault() async {
        guard ensureWritable() else { return }
        await stopBackgroundRefresh()
        await cancelTerminal()
        await cancelAllRemoteCommands()
        await cancelRemoteDocker()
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
            guard vaultState == .unlocked else { throw CapsuleError.vaultLocked }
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
                    show(CapsuleError.storageWriteFailed)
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
                throw CapsuleError.storageWriteFailed
            }
            var host = draft.makeHost(credentialReferenceID: existing.credentialReferenceID)
            host.createdAt = existing.createdAt
            try HostValidator.validate(
                host,
                existingHosts: document.hosts,
                credentialReferences: document.credentialReferences
            )
            await cancelTerminal(for: id)
            await cancelRemoteCommand(for: id)
            await cancelRemoteDocker(for: id)
            if draft.replaceCredential {
                guard vaultState == .unlocked,
                      let reference = credentialReference(for: existing) else {
                    throw CapsuleError.vaultLocked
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

    func deleteHost(_ host: CapsuleCore.Host, deleteCredential: Bool) async {
        guard ensureWritable() else { return }
        await refreshCoordinator.cancel(hostID: host.id)
        await cancelTerminal(for: host.id)
        await cancelRemoteCommand(for: host.id)
        await cancelRemoteDocker(for: host.id)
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
            if let terminalRequest = pendingTrust.terminalRequest {
                try await terminalCoordinator.validateRequestSnapshot(
                    terminalRequest
                )
            }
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
            let request = pendingTrust.remoteCommandRequest
            let terminalRequest = pendingTrust.terminalRequest
            let dockerRefreshRequest = pendingTrust.remoteDockerRefreshRequest
            let dockerReadRequest = pendingTrust.remoteDockerReadRequest
            let dockerMutationIntent = pendingTrust.remoteDockerMutationIntent
            let dockerMutationExecution = pendingTrust
                .remoteDockerMutationExecution
            self.pendingTrust = nil
            await reload()
            if let terminalRequest {
                await startTerminal(
                    request: terminalRequest,
                    unsavedPassphrase: nil
                )
            } else if let request {
                await executeRemoteCommand(request, unsavedPassphrase: nil)
            } else if let dockerRefreshRequest {
                await refreshRemoteDocker(
                    request: dockerRefreshRequest,
                    unsavedPassphrase: nil
                )
            } else if let dockerReadRequest {
                await readRemoteDocker(
                    request: dockerReadRequest,
                    unsavedPassphrase: nil
                )
            } else if let dockerMutationIntent {
                await prepareRemoteDockerMutation(
                    intent: dockerMutationIntent,
                    unsavedPassphrase: nil
                )
            } else if let dockerMutationExecution {
                await executeRemoteDockerMutation(
                    execution: dockerMutationExecution,
                    unsavedPassphrase: nil
                )
            } else {
                await refresh(hostID: hostID, unsavedPassphrase: nil)
            }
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
            if let terminalRequest = pendingTrust.terminalRequest,
               terminalPresentation?.request.id == terminalRequest.id {
                terminalPresentation = nil
                terminalSecurityPrompt = nil
            }
            if pendingTrust.remoteDockerMutationIntent != nil
                || pendingTrust.remoteDockerMutationExecution != nil {
                dismissRemoteDockerMutation(hostID: pendingTrust.hostID)
            }
            await reload()
        } catch {
            show(error)
        }
    }

}
