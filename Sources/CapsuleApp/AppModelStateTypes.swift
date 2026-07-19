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
        case loading(previous: LocalRuntimeDiscoverySnapshot?)
        case loaded(LocalRuntimeDiscoverySnapshot)

        var snapshot: LocalRuntimeDiscoverySnapshot? {
            switch self {
            case .idle: nil
            case .loading(let previous): previous
            case .loaded(let snapshot): snapshot
            }
        }

        var isRefreshing: Bool {
            if case .loading = self { true } else { false }
        }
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
        case refreshing(previous: LocalRuntimeResourceInventory?)
        case loaded(LocalRuntimeResourceInventory)
        case failed(
            lastKnown: LocalRuntimeResourceInventory?,
            failure: LocalRuntimeActionFailure
        )

        var inventory: LocalRuntimeResourceInventory? {
            switch self {
            case .idle: nil
            case .refreshing(let previous): previous
            case .loaded(let inventory): inventory
            case .failed(let lastKnown, _): lastKnown
            }
        }

        var isRefreshing: Bool {
            if case .refreshing = self { true } else { false }
        }

        var allowsMutation: Bool {
            if case .loaded = self { true } else { false }
        }
    }

    enum LocalRuntimeDetailState: Equatable {
        case idle
        case loading(String)
        case container(LocalContainerDetail)
        case image(LocalImageDetail)
        case volume(LocalVolumeDetail)
        case network(LocalNetworkDetail)
        case failed(LocalRuntimeActionFailure)
    }

    enum LocalRuntimeActionPlanState: Equatable {
        case container(LocalRuntimeActionPlan)
        case image(LocalRuntimeImageActionPlan)
        case system(LocalRuntimeSystemActionPlan)
        case resource(LocalResourceActionPlan)
        case registry(LocalRegistryActionPlan)
    }

    enum LocalRuntimeActionIntentState {
        case container(LocalRuntimeActionIntent)
        case image(LocalRuntimeImageActionIntent)
        case system(LocalRuntimeSystemActionIntent)
        case resource(LocalResourceActionIntent)
        case registry(LocalRegistryActionIntent)
    }

    enum LocalRuntimeActionOutcomeState: Equatable {
        case container(LocalRuntimeActionOutcome)
        case image(LocalRuntimeImageActionOutcome)
        case system(LocalRuntimeSystemActionOutcome)
        case resource(LocalResourceActionOutcome)
        case registry(LocalRegistryActionOutcome)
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
    let prepareUISmokeUpdate: (@Sendable () throws -> Void)?
    let coreFactory: (@Sendable (MetadataStore) -> LocalRuntimeCoreDependencies)?

    init(
        discover: @escaping @Sendable () async -> LocalRuntimeDiscoverySnapshot,
        versionManager: AppleContainerVersionManager,
        isFixture: Bool = false,
        fixtureRootURL: URL? = nil,
        uiSmokeOutputURL: URL? = nil,
        runsUISmoke: Bool = false,
        prepareUISmokeUpdate: (@Sendable () throws -> Void)? = nil,
        coreFactory: (@Sendable (MetadataStore) -> LocalRuntimeCoreDependencies)? = nil
    ) {
        self.discover = discover
        self.versionManager = versionManager
        self.isFixture = isFixture
        self.fixtureRootURL = fixtureRootURL
        self.uiSmokeOutputURL = uiSmokeOutputURL
        self.runsUISmoke = runsUISmoke
        self.prepareUISmokeUpdate = prepareUISmokeUpdate
        self.coreFactory = coreFactory
    }

    init(
        coordinator: AppleContainerCoordinator,
        versionManager: AppleContainerVersionManager,
        isFixture: Bool = false,
        fixtureRootURL: URL? = nil,
        uiSmokeOutputURL: URL? = nil,
        runsUISmoke: Bool = false,
        prepareUISmokeUpdate: (@Sendable () throws -> Void)? = nil,
        coreFactory: (@Sendable (MetadataStore) -> LocalRuntimeCoreDependencies)? = nil
    ) {
        self.init(
            discover: { await coordinator.discover() },
            versionManager: versionManager,
            isFixture: isFixture,
            fixtureRootURL: fixtureRootURL,
            uiSmokeOutputURL: uiSmokeOutputURL,
            runsUISmoke: runsUISmoke,
            prepareUISmokeUpdate: prepareUISmokeUpdate,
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
    let inspectVolume: @Sendable (LocalVolumeIdentity, Date, Double) async throws -> LocalVolumeDetail
    let inspectNetwork: @Sendable (LocalNetworkIdentity, Date, Double) async throws -> LocalNetworkDetail
    let stats: @Sendable (AppleContainerObservationRequest) async throws -> LocalRuntimeResourceSnapshot<LocalContainerStats>
    let logs: @Sendable (AppleContainerObservationRequest) async throws -> LocalStreamingProcessSession
    let prepareContainer: @Sendable (LocalRuntimeActionIntent, Date) async throws -> LocalRuntimeActionPlan
    let executeContainer: @Sendable (LocalRuntimeActionPlan, LocalRuntimeActionConfirmation, Date, Date) async throws -> LocalRuntimeActionOutcome
    let prepareImage: @Sendable (LocalRuntimeImageActionIntent, Date) async throws -> LocalRuntimeImageActionPlan
    let executeImage: @Sendable (LocalRuntimeImageActionPlan, LocalRuntimeImageActionConfirmation, Date, Date, @escaping @Sendable (LocalProcessStreamEvent) async -> Void) async throws -> LocalRuntimeImageActionOutcome
    let prepareSystem: @Sendable (LocalRuntimeSystemActionIntent, Date) async throws -> LocalRuntimeSystemActionPlan
    let executeSystem: @Sendable (LocalRuntimeSystemActionPlan, LocalRuntimeSystemActionConfirmation, Date, Date) async throws -> LocalRuntimeSystemActionOutcome
    let prepareResource: @Sendable (LocalResourceActionIntent, Date) async throws -> LocalResourceActionPlan
    let executeResource: @Sendable (LocalResourceActionPlan, LocalResourceActionConfirmation, Date, Date) async throws -> LocalResourceActionOutcome
    let prepareRegistry: @Sendable (LocalRegistryActionIntent, Date) async throws -> LocalRegistryActionPlan
    let executeRegistry: @Sendable (LocalRegistryActionPlan, LocalRegistryActionConfirmation, OneShotRegistrySecret?, Date, Date) async throws -> LocalRegistryActionOutcome
    let cancelAll: @Sendable () async -> Void

    init(
        refresh: @escaping @Sendable (Date, Double) async throws -> LocalRuntimeResourceInventory,
        inspectContainer: @escaping @Sendable (LocalContainerIdentity, Date, Double) async throws -> LocalContainerDetail,
        inspectImage: @escaping @Sendable (LocalImageIdentity, Date, Double) async throws -> LocalImageDetail,
        inspectVolume: @escaping @Sendable (LocalVolumeIdentity, Date, Double) async throws -> LocalVolumeDetail = { _, _, _ in throw LocalRuntimeActionFailure.truthUnavailable },
        inspectNetwork: @escaping @Sendable (LocalNetworkIdentity, Date, Double) async throws -> LocalNetworkDetail = { _, _, _ in throw LocalRuntimeActionFailure.truthUnavailable },
        stats: @escaping @Sendable (AppleContainerObservationRequest) async throws -> LocalRuntimeResourceSnapshot<LocalContainerStats>,
        logs: @escaping @Sendable (AppleContainerObservationRequest) async throws -> LocalStreamingProcessSession,
        prepareContainer: @escaping @Sendable (LocalRuntimeActionIntent, Date) async throws -> LocalRuntimeActionPlan,
        executeContainer: @escaping @Sendable (LocalRuntimeActionPlan, LocalRuntimeActionConfirmation, Date, Date) async throws -> LocalRuntimeActionOutcome,
        prepareImage: @escaping @Sendable (LocalRuntimeImageActionIntent, Date) async throws -> LocalRuntimeImageActionPlan,
        executeImage: @escaping @Sendable (LocalRuntimeImageActionPlan, LocalRuntimeImageActionConfirmation, Date, Date, @escaping @Sendable (LocalProcessStreamEvent) async -> Void) async throws -> LocalRuntimeImageActionOutcome,
        prepareSystem: @escaping @Sendable (LocalRuntimeSystemActionIntent, Date) async throws -> LocalRuntimeSystemActionPlan,
        executeSystem: @escaping @Sendable (LocalRuntimeSystemActionPlan, LocalRuntimeSystemActionConfirmation, Date, Date) async throws -> LocalRuntimeSystemActionOutcome,
        prepareResource: @escaping @Sendable (LocalResourceActionIntent, Date) async throws -> LocalResourceActionPlan = { _, _ in throw LocalRuntimeActionFailure.invalidRequest },
        executeResource: @escaping @Sendable (LocalResourceActionPlan, LocalResourceActionConfirmation, Date, Date) async throws -> LocalResourceActionOutcome = { _, _, _, _ in throw LocalRuntimeActionFailure.invalidRequest },
        prepareRegistry: @escaping @Sendable (LocalRegistryActionIntent, Date) async throws -> LocalRegistryActionPlan = { _, _ in throw LocalRuntimeActionFailure.invalidRequest },
        executeRegistry: @escaping @Sendable (LocalRegistryActionPlan, LocalRegistryActionConfirmation, OneShotRegistrySecret?, Date, Date) async throws -> LocalRegistryActionOutcome = { _, _, _, _, _ in throw LocalRuntimeActionFailure.invalidRequest },
        cancelAll: @escaping @Sendable () async -> Void
    ) {
        self.refresh = refresh
        self.inspectContainer = inspectContainer
        self.inspectImage = inspectImage
        self.inspectVolume = inspectVolume
        self.inspectNetwork = inspectNetwork
        self.stats = stats
        self.logs = logs
        self.prepareContainer = prepareContainer
        self.executeContainer = executeContainer
        self.prepareImage = prepareImage
        self.executeImage = executeImage
        self.prepareSystem = prepareSystem
        self.executeSystem = executeSystem
        self.prepareResource = prepareResource
        self.executeResource = executeResource
        self.prepareRegistry = prepareRegistry
        self.executeRegistry = executeRegistry
        self.cancelAll = cancelAll
    }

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
        let resourceService = AppleContainerResourceActionService()
        let registryService = AppleContainerRegistryActionService()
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
        let resource = AppleContainerResourceActionCoordinator(
            truth: truth,
            executor: resourceService,
            auditStore: store
        )
        let registry = AppleContainerRegistryActionCoordinator(
            truth: truth,
            executor: registryService,
            auditStore: store
        )
        return Self(
            refresh: { try await truth.capture(sampledAt: $0, timeoutSeconds: $1) },
            inspectContainer: { try await truth.inspectContainer($0, sampledAt: $1, timeoutSeconds: $2) },
            inspectImage: { try await truth.inspectImage($0, sampledAt: $1, timeoutSeconds: $2) },
            inspectVolume: { try await truth.inspectVolume($0, sampledAt: $1, timeoutSeconds: $2) },
            inspectNetwork: { try await truth.inspectNetwork($0, sampledAt: $1, timeoutSeconds: $2) },
            stats: { try await observation.stats($0) },
            logs: { try await observation.logs($0) },
            prepareContainer: { try await container.prepare(intent: $0, sampledAt: $1) },
            executeContainer: { try await container.execute(plan: $0, confirmation: $1, revalidationSampledAt: $2, verificationSampledAt: $3) },
            prepareImage: { try await image.prepare(intent: $0, sampledAt: $1) },
            executeImage: { try await image.execute(plan: $0, confirmation: $1, revalidationSampledAt: $2, verificationSampledAt: $3, onEvent: $4) },
            prepareSystem: { try await system.prepare(intent: $0, sampledAt: $1) },
            executeSystem: { try await system.execute(plan: $0, confirmation: $1, revalidationSampledAt: $2, verificationSampledAt: $3) },
            prepareResource: { try await resource.prepare(intent: $0, sampledAt: $1) },
            executeResource: { try await resource.execute(plan: $0, confirmation: $1, revalidationSampledAt: $2, verificationSampledAt: $3) },
            prepareRegistry: { try await registry.prepare(intent: $0, sampledAt: $1) },
            executeRegistry: { try await registry.execute(plan: $0, confirmation: $1, secret: $2, revalidationSampledAt: $3, verificationSampledAt: $4) },
            cancelAll: {
                await truth.cancelAll()
                await observation.cancelAll()
                await containerService.cancelAll()
                await imageService.cancelAll()
                await systemService.cancelAll()
                await resource.cancelAll()
                await registry.cancelAll()
            }
        )
    }
}
