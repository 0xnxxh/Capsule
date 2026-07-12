import Foundation

public enum RuntimeVersionState: Equatable, Sendable {
    case missing(target: AppleContainerVersion)
    case unsupported
    case outdated(current: AppleContainerVersion, target: AppleContainerVersion)
    case current(version: AppleContainerVersion)
    case unknown

    public static func evaluate(
        discovery: LocalRuntimeDiscoverySnapshot,
        release: AppleOfficialRelease
    ) -> Self {
        switch discovery.versionState {
        case .notInstalled:
            return .missing(target: release.version)
        case .unsupported:
            return .unsupported
        case .installed(let info):
            if info.version < release.version {
                return .outdated(current: info.version, target: release.version)
            }
            if info.version == release.version {
                return .current(version: info.version)
            }
            return .unknown
        case .notProbed, .unknown:
            return .unknown
        }
    }
}

public struct RuntimePackageReceipt: Equatable, Sendable {
    public let identifier: String
    public let version: AppleContainerVersion
    public let installTime: Date

    public init(identifier: String, version: AppleContainerVersion, installTime: Date) {
        self.identifier = identifier
        self.version = version
        self.installTime = installTime
    }
}

public struct RuntimeUpdateToolIdentity: Equatable, Sendable {
    public let executableURL: URL
    public let fileSystemIdentifier: String
    public let sizeBytes: Int64
    public let modificationDate: Date

    public init(
        executableURL: URL,
        fileSystemIdentifier: String,
        sizeBytes: Int64,
        modificationDate: Date
    ) {
        self.executableURL = executableURL
        self.fileSystemIdentifier = fileSystemIdentifier
        self.sizeBytes = sizeBytes
        self.modificationDate = modificationDate
    }
}

public struct RuntimeUpdateToolset: Equatable, Sendable {
    public let packageVerifier: RuntimeUpdateToolIdentity
    public let installerPresenter: RuntimeUpdateToolIdentity
    public let installerApplication: RuntimeUpdateToolIdentity

    public init(
        packageVerifier: RuntimeUpdateToolIdentity,
        installerPresenter: RuntimeUpdateToolIdentity,
        installerApplication: RuntimeUpdateToolIdentity
    ) {
        self.packageVerifier = packageVerifier
        self.installerPresenter = installerPresenter
        self.installerApplication = installerApplication
    }
}

public struct RuntimeUpdateEnvironmentEvidence: Equatable, Sendable {
    public let discovery: LocalRuntimeDiscoverySnapshot
    public let receipt: RuntimePackageReceipt?
    public let tools: RuntimeUpdateToolset

    public init(
        discovery: LocalRuntimeDiscoverySnapshot,
        receipt: RuntimePackageReceipt?,
        tools: RuntimeUpdateToolset
    ) {
        self.discovery = discovery
        self.receipt = receipt
        self.tools = tools
    }
}

public enum RuntimeUpdateOperation: String, Equatable, Sendable {
    case install
    case update
}

public struct RuntimeUpdateRequest: Equatable, Sendable {
    public let id: UUID
    public let operation: RuntimeUpdateOperation
    public let environment: RuntimeUpdateEnvironmentEvidence
    public let release: AppleOfficialRelease
    public let requestedAt: Date

    public init(
        id: UUID = UUID(),
        operation: RuntimeUpdateOperation,
        environment: RuntimeUpdateEnvironmentEvidence,
        release: AppleOfficialRelease,
        requestedAt: Date = Date()
    ) throws {
        guard environment.discovery.hostSupport == .supported,
              release.repository == "apple/container" else {
            throw RuntimeUpdateFailure.invalidRequest
        }
        let versionState = RuntimeVersionState.evaluate(
            discovery: environment.discovery,
            release: release
        )
        switch (operation, versionState) {
        case (.install, .missing):
            guard environment.receipt == nil,
                  environment.discovery.binaryState == .missing,
                  environment.discovery.serviceState.state == .notProbed,
                  environment.discovery.capabilities.values.isEmpty else {
                throw RuntimeUpdateFailure.invalidRequest
            }
        case (.update, .outdated(let current, _)):
            guard environment.receipt?.identifier == "com.apple.container-installer",
                  environment.receipt?.version == current,
                  environment.discovery.isSafeUpdateSource else {
                throw RuntimeUpdateFailure.invalidRequest
            }
        default:
            throw RuntimeUpdateFailure.updateNotAvailable
        }
        self.id = id
        self.operation = operation
        self.environment = environment
        self.release = release
        self.requestedAt = requestedAt
    }

    public func validate(
        environment currentEnvironment: RuntimeUpdateEnvironmentEvidence,
        release currentRelease: AppleOfficialRelease
    ) throws {
        guard environment.matchesUpdateBinding(currentEnvironment),
              release.matchesUpdateBinding(currentRelease) else {
            throw RuntimeUpdateFailure.stateDrift
        }
    }

    public func validateForExecution(
        environment currentEnvironment: RuntimeUpdateEnvironmentEvidence,
        release currentRelease: AppleOfficialRelease
    ) throws {
        guard release.matchesUpdateBinding(currentRelease),
              environment.matchesStaticUpdateBinding(currentEnvironment) else {
            throw RuntimeUpdateFailure.stateDrift
        }
        guard currentEnvironment.discovery.serviceState.state != .running else {
            throw RuntimeUpdateFailure.serviceMustBeStopped
        }
        guard environment.discovery.matchesExecutionServiceBinding(
            currentEnvironment.discovery
        ) else {
            throw RuntimeUpdateFailure.stateDrift
        }
    }
}

private extension LocalRuntimeDiscoverySnapshot {
    var isSafeUpdateSource: Bool {
        guard case .installed = binaryState,
              serviceState.state != .notProbed,
              serviceState.state != .unknown,
              capabilities.values == Set(AppleContainerCapability.allCases),
              !issues.contains(.capabilityUnavailable) else {
            return false
        }
        if serviceState.state == .running {
            guard case .count = runningResources else { return false }
        }
        return true
    }
}

private extension RuntimeUpdateEnvironmentEvidence {
    func matchesUpdateBinding(_ other: Self) -> Bool {
        discovery.matchesUpdateBinding(other.discovery)
            && receipt == other.receipt
            && tools == other.tools
    }

    func matchesStaticUpdateBinding(_ other: Self) -> Bool {
        discovery.matchesStaticUpdateBinding(other.discovery)
            && receipt == other.receipt
            && tools == other.tools
    }
}

private extension LocalRuntimeDiscoverySnapshot {
    func matchesUpdateBinding(_ other: Self) -> Bool {
        platform == other.platform
            && hostSupport == other.hostSupport
            && binaryState == other.binaryState
            && versionState == other.versionState
            && serviceState == other.serviceState
            && capabilities == other.capabilities
            && runningResources == other.runningResources
            && issues == other.issues
    }


    func matchesStaticUpdateBinding(_ other: Self) -> Bool {
        platform == other.platform
            && hostSupport == other.hostSupport
            && binaryState == other.binaryState
            && versionState == other.versionState
            && capabilities == other.capabilities
            && issues == other.issues
    }

    func matchesExecutionServiceBinding(_ other: Self) -> Bool {
        if serviceState.state == .running {
            return [.stopped, .unregistered].contains(other.serviceState.state)
                && other.runningResources == .notAvailable(.serviceNotRunning)
        }
        return serviceState == other.serviceState
            && runningResources == other.runningResources
    }
}

private extension AppleOfficialRelease {
    func matchesUpdateBinding(_ other: Self) -> Bool {
        id == other.id
            && repository == other.repository
            && version == other.version
            && publishedAt == other.publishedAt
            && releaseURL == other.releaseURL
            && asset == other.asset
    }
}

public enum RuntimeUpdatePermission: String, Equatable, Sendable {
    case administratorAuthorization
}

public struct RuntimeUpdateImpact: Equatable, Sendable {
    public let serviceState: AppleContainerServiceStateValue
    public let runningContainerCount: Int
    public let serviceInterruptionRequired: Bool

    public init(environment: RuntimeUpdateEnvironmentEvidence) {
        serviceState = environment.discovery.serviceState.state
        if case .count(let count) = environment.discovery.runningResources {
            runningContainerCount = count
        } else {
            runningContainerCount = 0
        }
        serviceInterruptionRequired = serviceState == .running
    }
}

public struct RuntimeUpdatePlan: Equatable, Sendable {
    public let id: UUID
    public let request: RuntimeUpdateRequest
    public let impact: RuntimeUpdateImpact
    public let permission: RuntimeUpdatePermission
    public let releaseSource: AppleOfficialRelease
    public let preparedAt: Date
    public let expiresAt: Date

    public init(
        id: UUID = UUID(),
        request: RuntimeUpdateRequest,
        preparedAt: Date = Date(),
        expiresAt: Date
    ) throws {
        guard expiresAt > preparedAt,
              expiresAt.timeIntervalSince(preparedAt) <= 600 else {
            throw RuntimeUpdateFailure.invalidRequest
        }
        self.id = id
        self.request = request
        impact = RuntimeUpdateImpact(environment: request.environment)
        permission = .administratorAuthorization
        releaseSource = request.release
        self.preparedAt = preparedAt
        self.expiresAt = expiresAt
    }

    public func validateExecutionTime(_ now: Date) throws {
        guard now <= expiresAt else { throw RuntimeUpdateFailure.planExpired }
    }
}

public struct RuntimeUpdateConfirmation: Equatable, Sendable {
    public let planID: UUID
    public let requestID: UUID
    public let request: RuntimeUpdateRequest
    public let impact: RuntimeUpdateImpact
    public let previewConfirmed: Bool
    public let interruptionConfirmed: Bool
    public let administratorAuthorizationAcknowledged: Bool

    public init(
        plan: RuntimeUpdatePlan,
        previewConfirmed: Bool,
        interruptionConfirmed: Bool,
        administratorAuthorizationAcknowledged: Bool
    ) {
        planID = plan.id
        requestID = plan.request.id
        request = plan.request
        impact = plan.impact
        self.previewConfirmed = previewConfirmed
        self.interruptionConfirmed = interruptionConfirmed
        self.administratorAuthorizationAcknowledged = administratorAuthorizationAcknowledged
    }

    public static func validate(
        plan: RuntimeUpdatePlan,
        confirmation: RuntimeUpdateConfirmation
    ) throws {
        guard confirmation.previewConfirmed,
              confirmation.interruptionConfirmed,
              confirmation.administratorAuthorizationAcknowledged else {
            throw RuntimeUpdateFailure.confirmationRequired
        }
        guard confirmation.planID == plan.id,
              confirmation.requestID == plan.request.id,
              confirmation.request == plan.request,
              confirmation.impact == plan.impact else {
            throw RuntimeUpdateFailure.confirmationMismatch
        }
    }
}
