import Foundation

public enum LocalRuntimeActionFailure: Error, Equatable, Sendable {
    case invalidRequest
    case requestStale
    case unsupportedCapability(AppleContainerOperationCapability)
    case serviceUnavailable
    case truthUnavailable
    case impactUnavailable
    case resourceInUse
    case protectedResource
    case confirmationMismatch
    case confirmationRequired
    case planExpired
    case stateDrift
    case auditPersistenceFailed
    case requestMismatch
    case postActionVerificationFailed
    case commandFailed(exitStatus: Int32)
    case registryNotAuthorized
    case unsafeBuildContext
    case buildReadinessUnavailable
    case fixtureNotAuthorized
    case serviceStartReadinessUnavailable
    case localProcess(LocalProcessFailure)
}

public struct LocalContainerRunOptions: Equatable, Sendable {
    public let id: LocalContainerResourceID
    public let image: LocalImageIdentity
    public let initArguments: [String]

    public init(
        id: LocalContainerResourceID,
        image: LocalImageIdentity,
        initArguments: [String]
    ) throws {
        guard initArguments.count <= 128,
              initArguments.reduce(0, { $0 + $1.utf8.count }) <= 8 * 1_024,
              initArguments.allSatisfy(Self.validToken) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        self.id = id
        self.image = image
        self.initArguments = initArguments
    }

    private static func validToken(_ value: String) -> Bool {
        value.utf8.count <= 4 * 1_024
            && value.unicodeScalars.allSatisfy {
                $0.value != 0 && $0.value != 0x0A && $0.value != 0x0D
            }
    }
}

public enum LocalContainerAction: Equatable, Sendable {
    case containerRun(LocalContainerRunOptions)
    case containerStart(LocalContainerIdentity)
    case containerStop(LocalContainerIdentity, timeoutSeconds: Int?)
    case containerKill(LocalContainerIdentity)
    case containerDelete(LocalContainerIdentity, force: Bool)

    public var capability: AppleContainerOperationCapability {
        switch self {
        case .containerRun: .containerRun
        case .containerStart: .containerStart
        case .containerStop: .containerStop
        case .containerKill: .containerKill
        case .containerDelete: .containerDelete
        }
    }

    public var auditLabel: String {
        switch self {
        case .containerRun: "containerRun"
        case .containerStart: "containerStart"
        case .containerStop: "containerStop"
        case .containerKill: "containerKill"
        case .containerDelete: "containerDelete"
        }
    }

    var binding: AppleContainerRuntimeBinding {
        switch self {
        case .containerRun(let options): options.image.binding
        case .containerStart(let identity),
             .containerStop(let identity, _),
             .containerKill(let identity),
             .containerDelete(let identity, _): identity.binding
        }
    }

    var sampledAt: Date {
        switch self {
        case .containerRun(let options): options.image.sampledAt
        case .containerStart(let identity),
             .containerStop(let identity, _),
             .containerKill(let identity),
             .containerDelete(let identity, _): identity.sampledAt
        }
    }
}

public struct LocalRuntimeActionIntent: Equatable, Sendable {
    public let id: UUID
    public let expectedBinding: AppleContainerRuntimeBinding
    public let action: LocalContainerAction
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        expectedBinding: AppleContainerRuntimeBinding,
        action: LocalContainerAction,
        timeoutSeconds: Double
    ) throws {
        guard action.binding == expectedBinding,
              expectedBinding.service.state == .running,
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        self.id = id
        self.expectedBinding = expectedBinding
        self.action = action
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct LocalRuntimeActionRequest: Equatable, Sendable {
    public let id: UUID
    public let executableURL: URL
    public let binding: AppleContainerRuntimeBinding
    public let action: LocalContainerAction
    public let baselineSampledAt: Date
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        executableURL: URL,
        binding: AppleContainerRuntimeBinding,
        action: LocalContainerAction,
        baselineSampledAt: Date,
        timeoutSeconds: Double
    ) throws {
        let normalized = executableURL.standardizedFileURL
        guard normalized == binding.binary.executableURL.standardizedFileURL,
              action.binding == binding,
              action.sampledAt == baselineSampledAt,
              binding.service.state == .running,
              binding.surface.supports(action.capability),
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            if binding.service.state != .running {
                throw LocalRuntimeActionFailure.serviceUnavailable
            }
            if !binding.surface.supports(action.capability) {
                throw LocalRuntimeActionFailure.unsupportedCapability(action.capability)
            }
            throw LocalRuntimeActionFailure.requestStale
        }
        if case .containerStop(_, let timeout) = action {
            guard timeout == nil || (0...300).contains(timeout!) else {
                throw LocalRuntimeActionFailure.invalidRequest
            }
        }
        self.id = id
        self.executableURL = normalized
        self.binding = binding
        self.action = action
        self.baselineSampledAt = baselineSampledAt
        self.timeoutSeconds = timeoutSeconds
    }
}

public enum LocalRuntimeActionImpactRisk: String, Equatable, Sendable {
    case standard
    case elevated
}

public enum LocalRuntimeActionImpactKind: String, Equatable, Sendable {
    case service
    case container
    case image
    case mount
    case network
    case volume
    case registry
}

public struct LocalRuntimeActionImpactObject: Equatable, Sendable {
    public let kind: LocalRuntimeActionImpactKind
    public let id: String
    public let state: String

    public init(
        kind: LocalRuntimeActionImpactKind,
        id: String,
        state: String
    ) {
        self.kind = kind
        self.id = id
        self.state = state
    }
}

public struct LocalRuntimeActionImpact: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let sampledAt: Date
    public let risk: LocalRuntimeActionImpactRisk
    public let targets: [LocalRuntimeActionImpactObject]
    public let dependencies: [LocalRuntimeActionImpactObject]
    public let affectedCount: Int
    public let running: Bool
    public let inUse: Bool
    public let force: Bool
    public let irreversible: Bool
    public let dataLossRisk: Bool
    public let recoveryGuidance: String

    public init(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        risk: LocalRuntimeActionImpactRisk,
        targets: [LocalRuntimeActionImpactObject],
        dependencies: [LocalRuntimeActionImpactObject],
        running: Bool,
        inUse: Bool,
        force: Bool,
        irreversible: Bool,
        dataLossRisk: Bool,
        recoveryGuidance: String
    ) {
        self.binding = binding
        self.sampledAt = sampledAt
        self.risk = risk
        self.targets = targets.sorted(by: Self.sort)
        self.dependencies = dependencies.sorted(by: Self.sort)
        affectedCount = targets.count
        self.running = running
        self.inUse = inUse
        self.force = force
        self.irreversible = irreversible
        self.dataLossRisk = dataLossRisk
        self.recoveryGuidance = recoveryGuidance
    }

    private static func sort(
        _ lhs: LocalRuntimeActionImpactObject,
        _ rhs: LocalRuntimeActionImpactObject
    ) -> Bool {
        (lhs.kind.rawValue, lhs.id, lhs.state)
            < (rhs.kind.rawValue, rhs.id, rhs.state)
    }
}

public struct LocalRuntimeActionCommandPreview: Equatable, Sendable {
    public let executableURL: URL
    public let arguments: [String]

    public init(executableURL: URL, arguments: [String]) {
        self.executableURL = executableURL
        self.arguments = arguments
    }
}

public struct LocalRuntimeActionProcessSummary: Equatable, Sendable {
    public let failure: LocalProcessFailure?
    public let terminationReason: LocalProcessTerminationReason
    public let terminationStatus: Int32
    public let durationMilliseconds: Double
    public let truncatedStreams: Set<LocalProcessOutputStream>

    public init(
        failure: LocalProcessFailure?,
        terminationReason: LocalProcessTerminationReason,
        terminationStatus: Int32,
        durationMilliseconds: Double,
        truncatedStreams: Set<LocalProcessOutputStream>
    ) {
        self.failure = failure
        self.terminationReason = terminationReason
        self.terminationStatus = terminationStatus
        self.durationMilliseconds = durationMilliseconds
        self.truncatedStreams = truncatedStreams
    }
}

public struct LocalRuntimeActionBinding: Equatable, Sendable {
    public let request: LocalRuntimeActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview

    public init(
        request: LocalRuntimeActionRequest,
        impact: LocalRuntimeActionImpact,
        preview: LocalRuntimeActionCommandPreview
    ) {
        self.request = request
        self.impact = impact
        self.preview = preview
    }
}

public struct LocalRuntimeActionPlan: Equatable, Sendable {
    public let id: UUID
    public let request: LocalRuntimeActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview
    public let binding: LocalRuntimeActionBinding
    public let preparedAt: Date
    public let expiresAt: Date

    public init(
        id: UUID = UUID(),
        request: LocalRuntimeActionRequest,
        impact: LocalRuntimeActionImpact,
        preview: LocalRuntimeActionCommandPreview,
        preparedAt: Date,
        expiresAt: Date
    ) {
        self.id = id
        self.request = request
        self.impact = impact
        self.preview = preview
        binding = LocalRuntimeActionBinding(
            request: request,
            impact: impact,
            preview: preview
        )
        self.preparedAt = preparedAt
        self.expiresAt = expiresAt
    }
}

public struct LocalRuntimeActionConfirmation: Equatable, Sendable {
    public let planID: UUID
    public let requestID: UUID
    public let binding: LocalRuntimeActionBinding
    public let previewConfirmed: Bool
    public let elevatedConfirmed: Bool

    public init(
        plan: LocalRuntimeActionPlan,
        previewConfirmed: Bool,
        elevatedConfirmed: Bool
    ) {
        planID = plan.id
        requestID = plan.request.id
        binding = plan.binding
        self.previewConfirmed = previewConfirmed
        self.elevatedConfirmed = elevatedConfirmed
    }

    public static func validate(
        plan: LocalRuntimeActionPlan,
        confirmation: Self,
        now: Date
    ) throws {
        guard now <= plan.expiresAt else {
            throw LocalRuntimeActionFailure.planExpired
        }
        guard confirmation.planID == plan.id,
              confirmation.requestID == plan.request.id,
              confirmation.binding == plan.binding else {
            throw LocalRuntimeActionFailure.confirmationMismatch
        }
        guard confirmation.previewConfirmed,
              plan.impact.risk != .elevated
                || confirmation.elevatedConfirmed else {
            throw LocalRuntimeActionFailure.confirmationRequired
        }
    }
}

public enum LocalRuntimeActionDispatchState: Equatable, Sendable {
    case notDispatched
    case outcomeUnknown
}

public struct LocalRuntimeActionExecutionFailure: Error, Equatable, Sendable {
    public let failure: LocalRuntimeActionFailure
    public let dispatchState: LocalRuntimeActionDispatchState

    public init(
        failure: LocalRuntimeActionFailure,
        dispatchState: LocalRuntimeActionDispatchState
    ) {
        self.failure = failure
        self.dispatchState = dispatchState
    }
}

public enum LocalRuntimeActionVerification: Equatable, Sendable {
    case notDispatched(LocalRuntimeActionFailure)
    case verified(LocalRuntimeResourceInventory)
    case executedUnconfirmed(LocalRuntimeResourceInventory?, LocalRuntimeActionFailure)
    case partialApplication(LocalRuntimeResourceInventory, LocalRuntimeActionFailure)
    case outcomeUnknown(LocalRuntimeResourceInventory?, LocalRuntimeActionFailure)
}

public struct LocalRuntimeActionOutcome: Equatable, Sendable {
    public let planID: UUID
    public let requestID: UUID
    public let processResult: LocalProcessResult?
    public let verification: LocalRuntimeActionVerification
    public let auditPersistenceFailed: Bool

    public init(
        planID: UUID,
        requestID: UUID,
        processResult: LocalProcessResult?,
        verification: LocalRuntimeActionVerification,
        auditPersistenceFailed: Bool
    ) {
        self.planID = planID
        self.requestID = requestID
        self.processResult = processResult
        self.verification = verification
        self.auditPersistenceFailed = auditPersistenceFailed
    }
}

public protocol LocalRuntimeTruthReading: Sendable {
    func capture(
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeResourceInventory
    func inspectContainer(
        _ identity: LocalContainerIdentity,
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalContainerDetail
}

public protocol LocalRuntimeActionExecuting: Sendable {
    func execute(
        _ request: LocalRuntimeActionRequest
    ) async throws -> LocalProcessResult
}

public protocol LocalRuntimeAuditStoring: Sendable {
    func appendAudit(_ record: AuditRecord) async throws
}

extension MetadataStore: LocalRuntimeAuditStoring {}
