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

    enum LocalRuntimeResourceState: Equatable {
        case idle
        case refreshing
        case loaded(LocalRuntimeResourceInventory)
        case failed(
            lastKnown: LocalRuntimeResourceInventory?,
            failure: LocalRuntimeActionFailure
        )
    }

    enum LocalRuntimeDetailState: Equatable {
        case idle
        case loading(String)
        case container(LocalContainerDetail)
        case image(LocalImageDetail)
        case failed(LocalRuntimeActionFailure)
    }

    enum LocalRuntimeActionPlanState: Equatable {
        case container(LocalRuntimeActionPlan)
        case image(LocalRuntimeImageActionPlan)
        case system(LocalRuntimeSystemActionPlan)
    }

    enum LocalRuntimeActionIntentState {
        case container(LocalRuntimeActionIntent)
        case image(LocalRuntimeImageActionIntent)
        case system(LocalRuntimeSystemActionIntent)
    }

    enum LocalRuntimeActionOutcomeState: Equatable {
        case container(LocalRuntimeActionOutcome)
        case image(LocalRuntimeImageActionOutcome)
        case system(LocalRuntimeSystemActionOutcome)
    }

    enum LocalRuntimeResourceActionState: Equatable {
        case idle
        case preparing
        case reviewing(LocalRuntimeActionPlanState)
        case executing(LocalRuntimeActionPlanState)
        case finished(LocalRuntimeActionPlanState, LocalRuntimeActionOutcomeState)
        case failed(LocalRuntimeActionPlanState?, LocalRuntimeActionFailure)
    }

    struct LocalRuntimeLogPresentation: Equatable {
        let requestID: UUID
        let containerID: LocalContainerResourceID
        var output = ""
        var standardOutputBytes = 0
        var standardErrorBytes = 0
        var truncatedStreams: Set<LocalProcessOutputStream> = []
        var result: LocalStreamingProcessResult?
    }

    struct LocalRuntimeActionProgress: Equatable {
        var output = ""
        var truncatedStreams: Set<LocalProcessOutputStream> = []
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
    let coreFactory: (@Sendable (MetadataStore) -> LocalRuntimeCoreDependencies)?

    init(
        discover: @escaping @Sendable () async -> LocalRuntimeDiscoverySnapshot,
        versionManager: AppleContainerVersionManager,
        isFixture: Bool = false,
        fixtureRootURL: URL? = nil,
        uiSmokeOutputURL: URL? = nil,
        runsUISmoke: Bool = false,
        coreFactory: (@Sendable (MetadataStore) -> LocalRuntimeCoreDependencies)? = nil
    ) {
        self.discover = discover
        self.versionManager = versionManager
        self.isFixture = isFixture
        self.fixtureRootURL = fixtureRootURL
        self.uiSmokeOutputURL = uiSmokeOutputURL
        self.runsUISmoke = runsUISmoke
        self.coreFactory = coreFactory
    }

    init(
        coordinator: AppleContainerCoordinator,
        versionManager: AppleContainerVersionManager,
        isFixture: Bool = false,
        fixtureRootURL: URL? = nil,
        uiSmokeOutputURL: URL? = nil,
        runsUISmoke: Bool = false,
        coreFactory: (@Sendable (MetadataStore) -> LocalRuntimeCoreDependencies)? = nil
    ) {
        self.init(
            discover: { await coordinator.discover() },
            versionManager: versionManager,
            isFixture: isFixture,
            fixtureRootURL: fixtureRootURL,
            uiSmokeOutputURL: uiSmokeOutputURL,
            runsUISmoke: runsUISmoke,
            coreFactory: coreFactory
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

    func makeCoreDependencies(store: MetadataStore) -> LocalRuntimeCoreDependencies {
        coreFactory?(store) ?? .production(store: store)
    }
}

struct LocalRuntimeCoreDependencies {
    let refresh: @Sendable (Date, Double) async throws -> LocalRuntimeResourceInventory
    let inspectContainer: @Sendable (LocalContainerIdentity, Date, Double) async throws -> LocalContainerDetail
    let inspectImage: @Sendable (LocalImageIdentity, Date, Double) async throws -> LocalImageDetail
    let stats: @Sendable (AppleContainerObservationRequest) async throws -> LocalRuntimeResourceSnapshot<LocalContainerStats>
    let logs: @Sendable (AppleContainerObservationRequest) async throws -> LocalStreamingProcessSession
    let prepareContainer: @Sendable (LocalRuntimeActionIntent, Date) async throws -> LocalRuntimeActionPlan
    let executeContainer: @Sendable (LocalRuntimeActionPlan, LocalRuntimeActionConfirmation, Date, Date) async throws -> LocalRuntimeActionOutcome
    let prepareImage: @Sendable (LocalRuntimeImageActionIntent, Date) async throws -> LocalRuntimeImageActionPlan
    let executeImage: @Sendable (LocalRuntimeImageActionPlan, LocalRuntimeImageActionConfirmation, Date, Date, @escaping @Sendable (LocalProcessStreamEvent) async -> Void) async throws -> LocalRuntimeImageActionOutcome
    let prepareSystem: @Sendable (LocalRuntimeSystemActionIntent, Date) async throws -> LocalRuntimeSystemActionPlan
    let executeSystem: @Sendable (LocalRuntimeSystemActionPlan, LocalRuntimeSystemActionConfirmation, Date, Date) async throws -> LocalRuntimeSystemActionOutcome
    let cancelAll: @Sendable () async -> Void

    static func production(
        store: MetadataStore,
        discovery: AppleContainerCoordinator = AppleContainerCoordinator(),
        resources: AppleContainerResourceCoordinator = AppleContainerResourceCoordinator()
    ) -> Self {
        let truth = AppleContainerLocalRuntimeTruthReader(
            discovery: discovery,
            resources: resources
        )
        let containerService = LocalRuntimeActionService()
        let imageService = AppleContainerImageActionService()
        let systemService = AppleContainerSystemActionService()
        let observation = AppleContainerObservationService()
        let container = LocalRuntimeActionCoordinator(
            truth: truth,
            executor: containerService,
            auditStore: store
        )
        let image = AppleContainerImageActionCoordinator(
            truth: truth,
            executor: imageService,
            auditStore: store
        )
        let system = AppleContainerSystemActionCoordinator(
            truth: AppleContainerSystemTruthReader(
                discovery: discovery,
                resources: resources
            ),
            readiness: SystemLocalRuntimeStartReadinessProvider(),
            executor: systemService,
            auditStore: store
        )
        return Self(
            refresh: { try await truth.capture(sampledAt: $0, timeoutSeconds: $1) },
            inspectContainer: { try await truth.inspectContainer($0, sampledAt: $1, timeoutSeconds: $2) },
            inspectImage: { try await truth.inspectImage($0, sampledAt: $1, timeoutSeconds: $2) },
            stats: { try await observation.stats($0) },
            logs: { try await observation.logs($0) },
            prepareContainer: { try await container.prepare(intent: $0, sampledAt: $1) },
            executeContainer: { try await container.execute(plan: $0, confirmation: $1, revalidationSampledAt: $2, verificationSampledAt: $3) },
            prepareImage: { try await image.prepare(intent: $0, sampledAt: $1) },
            executeImage: { try await image.execute(plan: $0, confirmation: $1, revalidationSampledAt: $2, verificationSampledAt: $3, onEvent: $4) },
            prepareSystem: { try await system.prepare(intent: $0, sampledAt: $1) },
            executeSystem: { try await system.execute(plan: $0, confirmation: $1, revalidationSampledAt: $2, verificationSampledAt: $3) },
            cancelAll: {
                await truth.cancelAll()
                await observation.cancelAll()
                await containerService.cancelAll()
                await imageService.cancelAll()
                await systemService.cancelAll()
            }
        )
    }
}
