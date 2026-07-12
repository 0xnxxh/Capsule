import Foundation

public struct LocalVolumeCreateOptions: Equatable, Sendable {
    public let id: LocalVolumeResourceID
    public let sizeBytes: UInt64?
    public let labels: [String: String]
    public let driverOptions: [String: String]

    public init(
        id: LocalVolumeResourceID,
        sizeBytes: UInt64?,
        labels: [String: String],
        driverOptions: [String: String]
    ) throws {
        guard sizeBytes == nil || sizeBytes! > 0 else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        try LocalResourceOptionValidator.validate(labels)
        try LocalResourceOptionValidator.validate(driverOptions)
        self.id = id
        self.sizeBytes = sizeBytes
        self.labels = labels
        self.driverOptions = driverOptions
    }
}

public struct LocalNetworkCreateOptions: Equatable, Sendable {
    public let id: LocalNetworkResourceID
    public let hostOnly: Bool
    public let ipv4Subnet: String?
    public let ipv6Subnet: String?
    public let labels: [String: String]
    public let options: [String: String]

    public init(
        id: LocalNetworkResourceID,
        hostOnly: Bool,
        ipv4Subnet: String?,
        ipv6Subnet: String?,
        labels: [String: String],
        options: [String: String]
    ) throws {
        guard ipv4Subnet.map(LocalResourceCIDR.validIPv4) ?? true,
              ipv6Subnet.map(LocalResourceCIDR.validIPv6) ?? true else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        try LocalResourceOptionValidator.validate(labels)
        try LocalResourceOptionValidator.validate(options)
        self.id = id
        self.hostOnly = hostOnly
        self.ipv4Subnet = ipv4Subnet
        self.ipv6Subnet = ipv6Subnet
        self.labels = labels
        self.options = options
    }
}

public struct LocalResourceActionBinding: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let sampledAt: Date

    public init(binding: AppleContainerRuntimeBinding, sampledAt: Date) {
        self.binding = binding
        self.sampledAt = sampledAt
    }
}

public enum LocalResourceAction: Equatable, Sendable {
    case volumeCreate(LocalVolumeCreateOptions)
    case volumeDelete(LocalVolumeIdentity)
    case volumePrune(LocalResourceActionBinding)
    case networkCreate(LocalNetworkCreateOptions)
    case networkDelete(LocalNetworkIdentity)
    case networkPrune(LocalResourceActionBinding)

    public var capability: AppleContainerOperationCapability {
        switch self {
        case .volumeCreate: .volumeCreate
        case .volumeDelete: .volumeDelete
        case .volumePrune: .volumePrune
        case .networkCreate: .networkCreate
        case .networkDelete: .networkDelete
        case .networkPrune: .networkPrune
        }
    }

    public var sampledAt: Date {
        switch self {
        case .volumeCreate, .networkCreate:
            Date(timeIntervalSince1970: 0)
        case .volumeDelete(let identity): identity.sampledAt
        case .networkDelete(let identity): identity.sampledAt
        case .volumePrune(let value), .networkPrune(let value): value.sampledAt
        }
    }

    var auditLabel: String {
        switch self {
        case .volumeCreate: "volumeCreate"
        case .volumeDelete: "volumeDelete"
        case .volumePrune: "volumePrune"
        case .networkCreate: "networkCreate"
        case .networkDelete: "networkDelete"
        case .networkPrune: "networkPrune"
        }
    }
}

public struct LocalResourceActionIntent: Equatable, Sendable {
    public let id: UUID
    public let expectedBinding: AppleContainerRuntimeBinding
    public let action: LocalResourceAction
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        expectedBinding: AppleContainerRuntimeBinding,
        action: LocalResourceAction,
        timeoutSeconds: Double
    ) throws {
        guard expectedBinding.service.state == .running,
              expectedBinding.surface.supports(action.capability),
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        try action.validate(binding: expectedBinding, requireCurrentSample: false)
        self.id = id
        self.expectedBinding = expectedBinding
        self.action = action
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct LocalResourceActionRequest: Equatable, Sendable {
    public let id: UUID
    public let executableURL: URL
    public let binding: AppleContainerRuntimeBinding
    public let action: LocalResourceAction
    public let baselineSampledAt: Date
    public let timeoutSeconds: Double

    public var forceSupported: Bool { false }

    public init(
        id: UUID = UUID(),
        executableURL: URL,
        binding: AppleContainerRuntimeBinding,
        action: LocalResourceAction,
        baselineSampledAt: Date,
        timeoutSeconds: Double
    ) throws {
        let normalized = executableURL.standardizedFileURL
        guard normalized == binding.binary.executableURL.standardizedFileURL,
              binding.service.state == .running,
              binding.surface.supports(action.capability),
              baselineSampledAt.timeIntervalSince1970 >= 0,
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        try action.validate(
            binding: binding,
            sampledAt: baselineSampledAt,
            requireCurrentSample: true
        )
        self.id = id
        self.executableURL = normalized
        self.binding = binding
        self.action = action
        self.baselineSampledAt = baselineSampledAt
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct LocalResourceActionPlan: Equatable, Sendable {
    public let id: UUID
    public let request: LocalResourceActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview
    public let preparedAt: Date
    public let expiresAt: Date

    public init(
        id: UUID = UUID(),
        request: LocalResourceActionRequest,
        impact: LocalRuntimeActionImpact,
        preview: LocalRuntimeActionCommandPreview,
        preparedAt: Date,
        expiresAt: Date
    ) {
        self.id = id
        self.request = request
        self.impact = impact
        self.preview = preview
        self.preparedAt = preparedAt
        self.expiresAt = expiresAt
    }
}

public struct LocalResourceActionConfirmation: Equatable, Sendable {
    public let planID: UUID
    public let request: LocalResourceActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview
    public let previewConfirmed: Bool
    public let elevatedConfirmed: Bool

    public init(
        plan: LocalResourceActionPlan,
        previewConfirmed: Bool,
        elevatedConfirmed: Bool
    ) {
        planID = plan.id
        request = plan.request
        impact = plan.impact
        preview = plan.preview
        self.previewConfirmed = previewConfirmed
        self.elevatedConfirmed = elevatedConfirmed
    }

    static func validate(
        plan: LocalResourceActionPlan,
        confirmation: Self,
        now: Date
    ) throws {
        guard now <= plan.expiresAt else {
            throw LocalRuntimeActionFailure.planExpired
        }
        guard confirmation.planID == plan.id,
              confirmation.request == plan.request,
              confirmation.impact == plan.impact,
              confirmation.preview == plan.preview else {
            throw LocalRuntimeActionFailure.confirmationMismatch
        }
        guard confirmation.previewConfirmed,
              plan.impact.risk != .elevated || confirmation.elevatedConfirmed else {
            throw LocalRuntimeActionFailure.confirmationRequired
        }
    }
}

public struct LocalResourceActionHistoryProjection: Equatable, Sendable {
    public let action: String
    public let targets: [String]
    public let outcome: String

    public init(action: String, targets: [String], outcome: String) {
        self.action = action
        self.targets = targets
        self.outcome = outcome
    }
}

public struct LocalResourceActionOutcome: Equatable, Sendable {
    public let planID: UUID
    public let requestID: UUID
    public let processResult: LocalProcessResult?
    public let verification: LocalRuntimeActionVerification
    public let auditPersistenceFailed: Bool
    public let history: LocalResourceActionHistoryProjection

    public init(
        planID: UUID,
        requestID: UUID,
        processResult: LocalProcessResult?,
        verification: LocalRuntimeActionVerification,
        auditPersistenceFailed: Bool,
        history: LocalResourceActionHistoryProjection
    ) {
        self.planID = planID
        self.requestID = requestID
        self.processResult = processResult
        self.verification = verification
        self.auditPersistenceFailed = auditPersistenceFailed
        self.history = history
    }
}

public protocol LocalResourceActionExecuting: Sendable {
    func execute(_ request: LocalResourceActionRequest) async throws -> LocalProcessResult
    func cancelAll() async
}

public extension LocalResourceActionExecuting {
    func cancelAll() async {}
}

private enum LocalResourceOptionValidator {
    static func validate(_ values: [String: String]) throws {
        guard values.count <= 32,
              values.allSatisfy({ valid($0.key) && valid($0.value) }) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
    }

    private static func valid(_ value: String) -> Bool {
        (1...256).contains(value.utf8.count)
            && !value.contains("=")
            && value.unicodeScalars.allSatisfy {
                $0.value >= 0x20 && $0.value != 0x7F
            }
    }
}

private enum LocalResourceCIDR {
    static func validIPv4(_ value: String) -> Bool {
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let prefix = Int(parts[1]), (0...32).contains(prefix) else { return false }
        let octets = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets.allSatisfy {
            !$0.isEmpty && $0.count <= 3 && Int($0).map { (0...255).contains($0) } == true
        }
    }

    static func validIPv6(_ value: String) -> Bool {
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0].contains(":"),
              let prefix = Int(parts[1]), (0...128).contains(prefix) else { return false }
        return parts[0].allSatisfy { $0.isHexDigit || $0 == ":" || $0 == "." }
    }
}

private extension LocalResourceAction {
    func validate(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date? = nil,
        requireCurrentSample: Bool
    ) throws {
        let expectedSample = sampledAt ?? self.sampledAt
        switch self {
        case .volumeCreate, .networkCreate:
            return
        case .volumeDelete(let identity):
            try validate(identity.binding, identity.sampledAt, binding, expectedSample, requireCurrentSample)
        case .networkDelete(let identity):
            try validate(identity.binding, identity.sampledAt, binding, expectedSample, requireCurrentSample)
        case .volumePrune(let value), .networkPrune(let value):
            try validate(value.binding, value.sampledAt, binding, expectedSample, requireCurrentSample)
        }
    }

    func validate(
        _ actualBinding: AppleContainerRuntimeBinding,
        _ actualSample: Date,
        _ expectedBinding: AppleContainerRuntimeBinding,
        _ expectedSample: Date,
        _ requireCurrentSample: Bool
    ) throws {
        guard actualBinding == expectedBinding,
              !requireCurrentSample || actualSample == expectedSample else {
            throw LocalRuntimeActionFailure.requestStale
        }
    }
}
