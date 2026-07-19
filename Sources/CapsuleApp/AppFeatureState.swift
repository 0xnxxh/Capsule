import CapsuleCore
import Foundation
import Observation

@MainActor
@Observable
final class WorkspaceFeatureState {
    var document = MetadataDocument()
    var destination: AppModel.Destination = .allHosts
    var shellCommand: WorkspaceShellCommand?
    var startupBlocker: String?
    var isReady = false
    var localDataRestoreInProgress = false
}

@MainActor
@Observable
final class HostFeatureState {
    var selectedHostID: UUID?
    var activeProbeHostIDs: Set<UUID> = []
    var freshnessNow = Date()
}

@MainActor
@Observable
final class SecurityPromptFeatureState {
    var vaultState: EncryptedCredentialVault.State = .missing
    var pendingTrust: AppModel.PendingTrust?
    var pendingPassphrase: AppModel.PendingPassphrase?
    var alertMessage: String?
}

@MainActor
@Observable
final class RemoteCommandFeatureState {
    var activeRequest: RemoteCommandExecutionRequest?
    var presentations: [UUID: RemoteCommandPresentation] = [:]
}

@MainActor
@Observable
final class TerminalFeatureState {
    var presentation: TerminalPresentation?
    var adapter: TerminalEmulatorAdapter?
    var securityPrompt: AppModel.TerminalSecurityPrompt?
}

@MainActor
@Observable
final class RemoteDockerFeatureState {
    var presentations: [UUID: RemoteDockerPresentation] = [:]
    var activeRequest: RemoteDockerActiveRequest?
    var cancelledRequestIDs: Set<UUID> = []
}

@MainActor
@Observable
final class LocalRuntimeFeatureState {
    var discovery: AppModel.LocalRuntimeDiscoveryState = .idle
    var update: AppModel.LocalRuntimeUpdateState = .idle
    var auditPersistenceFailed = false
    var historyPersistenceFailed = false
    var resources: AppModel.LocalRuntimeResourceState = .idle
    var detail: AppModel.LocalRuntimeDetailState = .idle
    var stats: LocalRuntimeResourceSnapshot<LocalContainerStats>?
    var resourceAction: AppModel.LocalRuntimeResourceActionState = .idle
    var operationTask: Task<Void, Never>?
    var resourceTask: Task<Void, Never>?
    var logTask: Task<Void, Never>?
}

@MainActor
@Observable
final class StreamingPresentationFeatureState {
    var localRuntimeActionProgress: AppModel.LocalRuntimeActionProgress?
    var localRuntimeLogs: AppModel.LocalRuntimeLogPresentation?
    var localRuntimeLogCoalescer: StreamPresentationCoalescer?
    var localRuntimeActionCoalescer: StreamPresentationCoalescer?
}
