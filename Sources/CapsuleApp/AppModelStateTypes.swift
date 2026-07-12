import CapsuleCore
import Foundation

extension AppModel {
    enum Destination: Hashable {
        case allHosts
        case unhealthy
        case localRuntime
        case snippets
        case audit
        case settings
    }

    enum LocalRuntimeDiscoveryState: Equatable {
        case idle
        case loading
        case loaded(LocalRuntimeDiscoverySnapshot)
    }

    enum LocalRuntimeUpdateFailure: Equatable {
        case runtime(RuntimeUpdateFailure)
        case auditPersistence
        case unexpected
    }

    enum LocalRuntimeUpdateState: Equatable {
        case idle
        case preparing
        case reviewing(RuntimeUpdatePlan)
        case executing(RuntimeUpdatePlan)
        case finished(RuntimeUpdatePlan, RuntimeUpdateOutcome)
        case failed(RuntimeUpdatePlan?, LocalRuntimeUpdateFailure)
    }

    struct PendingTrust: Identifiable {
        let id = UUID()
        let hostID: UUID
        let previous: HostKeyPresentation?
        let presented: HostKeyPresentation
        let remoteCommandRequest: RemoteCommandExecutionRequest?
        let terminalRequest: SSHTerminalSessionRequest?
        let remoteDockerRefreshRequest: RemoteDockerRefreshRequest?
        let remoteDockerReadRequest: RemoteDockerReadRequest?
        let remoteDockerMutationIntent: RemoteDockerMutationIntent?
        let remoteDockerMutationExecution: PendingRemoteDockerMutationExecution?

        init(
            hostID: UUID,
            previous: HostKeyPresentation?,
            presented: HostKeyPresentation,
            remoteCommandRequest: RemoteCommandExecutionRequest?,
            terminalRequest: SSHTerminalSessionRequest?,
            remoteDockerRefreshRequest: RemoteDockerRefreshRequest?,
            remoteDockerReadRequest: RemoteDockerReadRequest?,
            remoteDockerMutationIntent: RemoteDockerMutationIntent? = nil,
            remoteDockerMutationExecution: PendingRemoteDockerMutationExecution? = nil
        ) {
            self.hostID = hostID
            self.previous = previous
            self.presented = presented
            self.remoteCommandRequest = remoteCommandRequest
            self.terminalRequest = terminalRequest
            self.remoteDockerRefreshRequest = remoteDockerRefreshRequest
            self.remoteDockerReadRequest = remoteDockerReadRequest
            self.remoteDockerMutationIntent = remoteDockerMutationIntent
            self.remoteDockerMutationExecution = remoteDockerMutationExecution
        }
    }

    struct PendingRemoteDockerMutationExecution: Equatable {
        let plan: RemoteDockerMutationPlan
        let confirmation: RemoteDockerMutationConfirmation
    }

    enum PendingPassphrase: Equatable {
        case refresh(UUID)
        case remoteCommand(RemoteCommandExecutionRequest)
        case terminal(SSHTerminalSessionRequest)
        case remoteDockerRefresh(RemoteDockerRefreshRequest)
        case remoteDockerRead(RemoteDockerReadRequest)
        case remoteDockerMutationPreparation(RemoteDockerMutationIntent)
        case remoteDockerMutationExecution(PendingRemoteDockerMutationExecution)
    }
}

struct LocalRuntimeDependencies {
    let discover: @Sendable () async -> LocalRuntimeDiscoverySnapshot
    let versionManager: AppleContainerVersionManager
    let isFixture: Bool
    let fixtureRootURL: URL?
    let uiSmokeOutputURL: URL?
    let runsUISmoke: Bool

    init(
        discover: @escaping @Sendable () async -> LocalRuntimeDiscoverySnapshot,
        versionManager: AppleContainerVersionManager,
        isFixture: Bool = false,
        fixtureRootURL: URL? = nil,
        uiSmokeOutputURL: URL? = nil,
        runsUISmoke: Bool = false
    ) {
        self.discover = discover
        self.versionManager = versionManager
        self.isFixture = isFixture
        self.fixtureRootURL = fixtureRootURL
        self.uiSmokeOutputURL = uiSmokeOutputURL
        self.runsUISmoke = runsUISmoke
    }

    init(
        coordinator: AppleContainerCoordinator,
        versionManager: AppleContainerVersionManager,
        isFixture: Bool = false,
        fixtureRootURL: URL? = nil,
        uiSmokeOutputURL: URL? = nil,
        runsUISmoke: Bool = false
    ) {
        self.init(
            discover: { await coordinator.discover() },
            versionManager: versionManager,
            isFixture: isFixture,
            fixtureRootURL: fixtureRootURL,
            uiSmokeOutputURL: uiSmokeOutputURL,
            runsUISmoke: runsUISmoke
        )
    }

    static func production() -> Self {
        let coordinator = AppleContainerCoordinator()
        return Self(
            coordinator: coordinator,
            versionManager: AppleContainerVersionManager(
                metadata: AppleOfficialReleaseClient(),
                environment: SystemRuntimeUpdateEnvironment()
            )
        )
    }
}
