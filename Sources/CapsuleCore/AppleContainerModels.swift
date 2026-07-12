import Foundation

public struct AppleContainerVersion: Equatable, Comparable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public static func parse(_ value: String) throws -> Self {
        let numbers = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ".", omittingEmptySubsequences: false)
        guard numbers.count == 3,
              let major = Int(numbers[0]),
              let minor = Int(numbers[1]),
              let patch = Int(numbers[2]),
              major >= 0, minor >= 0, patch >= 0 else {
            throw AppleContainerFailure.unsupportedVersion
        }
        return Self(major: major, minor: minor, patch: patch)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }

    public var description: String { "\(major).\(minor).\(patch)" }
}

public struct AppleContainerVersionInfo: Equatable, Sendable {
    public let version: AppleContainerVersion
    public let buildType: String
    public let commit: String

    public init(version: AppleContainerVersion, buildType: String, commit: String) {
        self.version = version
        self.buildType = buildType
        self.commit = commit
    }
}

public enum AppleContainerOperationCapability: String, CaseIterable, Equatable, Sendable {
    case systemStatus, systemStart, systemStop
    case containerList, containerInspect, containerLogs, containerStats
    case containerRun, containerStart, containerStop, containerKill, containerDelete
    case imageList, imagePull, imageBuild, imageInspect
    case imageTag, imagePush, imageDelete, imagePrune
    case volumeList, volumeInspect
    case networkList, networkInspect
    case volumeCreate, volumeDelete, volumePrune
    case networkCreate, networkDelete, networkPrune
    case registryList, registryLogin, registryLogout
}

public enum AppleContainerOperationOutput: Equatable, Sendable {
    case json
    case text
    case streamingText
}

public enum AppleContainerServiceRequirement: Equatable, Sendable {
    case any
    case running
    case notRunning
}

public struct AppleContainerOperationRequirement: Equatable, Sendable {
    public let output: AppleContainerOperationOutput
    public let service: AppleContainerServiceRequirement
    public let isMutation: Bool

    public var requiresService: Bool { service == .running }

    public init(
        output: AppleContainerOperationOutput,
        service: AppleContainerServiceRequirement,
        isMutation: Bool
    ) {
        self.output = output
        self.service = service
        self.isMutation = isMutation
    }
}

public struct AppleContainerCLISurface: Equatable, Sendable {
    public let schemaVersion: Int
    public let version: AppleContainerVersionInfo
    private let capabilities: Set<AppleContainerOperationCapability>

    private init(
        schemaVersion: Int,
        version: AppleContainerVersionInfo,
        capabilities: Set<AppleContainerOperationCapability>
    ) {
        self.schemaVersion = schemaVersion
        self.version = version
        self.capabilities = capabilities
    }

    public static func proven(version: AppleContainerVersionInfo) throws -> Self {
        guard version.version.major == 1,
              [0, 1].contains(version.version.minor) else {
            throw AppleContainerFailure.unsupportedVersion
        }
        return Self(
            schemaVersion: 1,
            version: version,
            capabilities: Set(AppleContainerOperationCapability.allCases)
        )
    }

    public func supports(_ capability: AppleContainerOperationCapability) -> Bool {
        capabilities.contains(capability)
    }

    public func commandPath(for capability: AppleContainerOperationCapability) -> [String] {
        switch capability {
        case .systemStatus: ["system", "status"]
        case .systemStart: ["system", "start"]
        case .systemStop: ["system", "stop"]
        case .imageList: ["image", "list"]
        case .imagePull: ["image", "pull"]
        case .imageBuild: ["build"]
        case .imageInspect: ["image", "inspect"]
        case .imageTag: ["image", "tag"]
        case .imagePush: ["image", "push"]
        case .imageDelete: ["image", "delete"]
        case .imagePrune: ["image", "prune"]
        case .volumeList: ["volume", "list"]
        case .volumeInspect: ["volume", "inspect"]
        case .networkList: ["network", "list"]
        case .networkInspect: ["network", "inspect"]
        case .volumeCreate: ["volume", "create"]
        case .volumeDelete: ["volume", "delete"]
        case .volumePrune: ["volume", "prune"]
        case .networkCreate: ["network", "create"]
        case .networkDelete: ["network", "delete"]
        case .networkPrune: ["network", "prune"]
        case .registryList: ["registry", "list"]
        case .registryLogin: ["registry", "login"]
        case .registryLogout: ["registry", "logout"]
        case .containerList: ["list"]
        case .containerInspect: ["inspect"]
        case .containerLogs: ["logs"]
        case .containerStats: ["stats"]
        case .containerRun: ["run"]
        case .containerStart: ["start"]
        case .containerStop: ["stop"]
        case .containerKill: ["kill"]
        case .containerDelete: ["delete"]
        }
    }

    public func requirement(
        for capability: AppleContainerOperationCapability
    ) -> AppleContainerOperationRequirement {
        let output: AppleContainerOperationOutput = switch capability {
        case .containerLogs, .imagePull, .imageBuild, .imagePush: .streamingText
        case .systemStart, .systemStop, .containerRun, .containerStart,
             .containerStop, .containerKill, .containerDelete, .imageTag,
             .imageDelete, .imagePrune, .volumeCreate, .volumeDelete,
             .volumePrune, .networkCreate, .networkDelete, .networkPrune,
             .registryLogin, .registryLogout: .text
        default: .json
        }
        let service: AppleContainerServiceRequirement = switch capability {
        case .systemStatus: .any
        case .systemStart: .notRunning
        default: .running
        }
        let isMutation: Bool = switch capability {
        case .systemStatus, .containerList, .containerInspect, .containerLogs,
             .containerStats, .imageList, .imageInspect, .volumeList,
             .volumeInspect, .networkList, .networkInspect, .registryList: false
        default: true
        }
        return AppleContainerOperationRequirement(
            output: output,
            service: service,
            isMutation: isMutation
        )
    }
}

public enum AppleContainerCapability: String, CaseIterable, Equatable, Sendable {
    case systemVersionJSON
    case systemStatusJSON
    case containerListJSON
    case volumeListJSON
    case volumeInspect
    case networkListJSON
    case networkInspect
    case registryListJSON
    case registryLoginPasswordStdin
    case registryLogout
}

public struct AppleContainerCapabilitySnapshot: Equatable, Sendable {
    public let schemaVersion: Int
    public let values: Set<AppleContainerCapability>

    public init(schemaVersion: Int = 1, values: Set<AppleContainerCapability>) {
        self.schemaVersion = schemaVersion
        self.values = values
    }

    public static let empty = Self(values: [])
}

public enum AppleContainerServiceStateValue: String, Equatable, Sendable {
    case notProbed
    case unregistered
    case stopped
    case running
    case unknown
}

public struct AppleContainerServiceInfo: Equatable, Sendable {
    public let state: AppleContainerServiceStateValue
    public let apiServerVersion: String?
    public let buildType: String?
    public let commit: String?
    public let appRoot: URL?
    public let installRoot: URL?
    public let logRoot: URL?

    public init(
        state: AppleContainerServiceStateValue,
        apiServerVersion: String?,
        buildType: String?,
        commit: String?,
        appRoot: URL? = nil,
        installRoot: URL? = nil,
        logRoot: URL? = nil
    ) {
        self.state = state
        self.apiServerVersion = apiServerVersion
        self.buildType = buildType
        self.commit = commit
        self.appRoot = appRoot?.standardizedFileURL
        self.installRoot = installRoot?.standardizedFileURL
        self.logRoot = logRoot?.standardizedFileURL
    }
}

public struct AppleContainerServiceDiscoveryState: Equatable, Sendable {
    public let state: AppleContainerServiceStateValue
    public let info: AppleContainerServiceInfo?

    public init(info: AppleContainerServiceInfo) {
        state = info.state
        self.info = info
    }

    private init(state: AppleContainerServiceStateValue) {
        self.state = state
        info = nil
    }

    public static let notProbed = Self(state: .notProbed)
    public static let unknown = Self(state: .unknown)
}

public enum AppleContainerParser: String, Equatable, Sendable {
    case systemVersion
    case systemStatus
    case capability
    case containerList
    case containerInspect
    case containerStats
    case imageList
    case imageInspect
    case volumeList
    case volumeInspect
    case networkList
    case networkInspect
    case registryList
}

public enum AppleContainerFailure: Error, Equatable, Sendable {
    case invalidRequest
    case unsupportedVersion
    case unsupportedCapability(AppleContainerOperationCapability)
    case serviceUnavailable
    case parserFailure(AppleContainerParser)
    case commandFailed(AppleContainerParser, exitStatus: Int32)
    case localProcess(LocalProcessFailure)
}

public enum AppleContainerReadOperation: Equatable, Sendable {
    case systemVersion
    case systemStatus
    case capability(AppleContainerCapability)
    case listRunningContainers

    var parser: AppleContainerParser {
        switch self {
        case .systemVersion: .systemVersion
        case .systemStatus: .systemStatus
        case .capability: .capability
        case .listRunningContainers: .containerList
        }
    }
}

public struct AppleContainerReadRequest: Equatable, Sendable {
    public let id: UUID
    public let executableURL: URL
    public let operation: AppleContainerReadOperation
    public let environment: LocalProcessEnvironment
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        executableURL: URL,
        operation: AppleContainerReadOperation,
        environment: LocalProcessEnvironment? = nil,
        timeoutSeconds: Double
    ) throws {
        let environment = try environment ?? LocalProcessEnvironment()
        guard executableURL.isFileURL,
              executableURL.path.hasPrefix("/"),
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw AppleContainerFailure.invalidRequest
        }
        self.id = id
        self.executableURL = executableURL.standardizedFileURL
        self.operation = operation
        self.environment = environment
        self.timeoutSeconds = timeoutSeconds
    }
}

public enum AppleContainerReadPayload: Equatable, Sendable {
    case version(AppleContainerVersionInfo)
    case service(AppleContainerServiceInfo)
    case capability(AppleContainerCapability, available: Bool)
    case containerCount(Int)
}

public struct AppleContainerHostPlatform: Equatable, Sendable {
    public let operatingSystemVersion: OperatingSystemVersion
    public let buildVersion: String
    public let architecture: String

    public init(
        operatingSystemVersion: OperatingSystemVersion,
        buildVersion: String,
        architecture: String
    ) {
        self.operatingSystemVersion = operatingSystemVersion
        self.buildVersion = buildVersion
        self.architecture = architecture
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.operatingSystemVersion.matches(rhs.operatingSystemVersion)
            && lhs.buildVersion == rhs.buildVersion
            && lhs.architecture == rhs.architecture
    }
}

public enum AppleContainerHostSupport: Equatable, Sendable {
    case supported
    case unsupportedOperatingSystem(OperatingSystemVersion)
    case unsupportedArchitecture(String)

    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.supported, .supported):
            true
        case let (.unsupportedOperatingSystem(left), .unsupportedOperatingSystem(right)):
            left.matches(right)
        case let (.unsupportedArchitecture(left), .unsupportedArchitecture(right)):
            left == right
        default:
            false
        }
    }
}

public struct AppleContainerBinaryIdentity: Equatable, Sendable {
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

public enum AppleContainerBinaryState: Equatable, Sendable {
    case missing
    case installed(AppleContainerBinaryIdentity)
    case unknown
}

public enum AppleContainerInstalledVersionState: Equatable, Sendable {
    case notInstalled
    case notProbed
    case installed(AppleContainerVersionInfo)
    case unsupported
    case unknown
}

public enum AppleContainerResourceUnavailableReason: Equatable, Sendable {
    case binaryMissing
    case unsupportedHost
    case serviceNotRunning
    case discoveryFailed
}

public enum AppleContainerRunningResourceState: Equatable, Sendable {
    case count(Int)
    case notAvailable(AppleContainerResourceUnavailableReason)
}

public enum AppleContainerDiscoveryIssue: Equatable, Sendable {
    case binaryIdentityUnavailable
    case versionUnavailable
    case serviceUnavailable
    case capabilityUnavailable
    case resourceCountUnavailable
}

public struct LocalRuntimeDiscoverySnapshot: Equatable, Sendable {
    public let platform: AppleContainerHostPlatform
    public let hostSupport: AppleContainerHostSupport
    public let binaryState: AppleContainerBinaryState
    public let versionState: AppleContainerInstalledVersionState
    public let serviceState: AppleContainerServiceDiscoveryState
    public let capabilities: AppleContainerCapabilitySnapshot
    public let runningResources: AppleContainerRunningResourceState
    public let sampledAt: Date
    public let issues: [AppleContainerDiscoveryIssue]

    public init(
        platform: AppleContainerHostPlatform,
        hostSupport: AppleContainerHostSupport,
        binaryState: AppleContainerBinaryState,
        versionState: AppleContainerInstalledVersionState,
        serviceState: AppleContainerServiceDiscoveryState,
        capabilities: AppleContainerCapabilitySnapshot,
        runningResources: AppleContainerRunningResourceState,
        sampledAt: Date,
        issues: [AppleContainerDiscoveryIssue]
    ) {
        self.platform = platform
        self.hostSupport = hostSupport
        self.binaryState = binaryState
        self.versionState = versionState
        self.serviceState = serviceState
        self.capabilities = capabilities
        self.runningResources = runningResources
        self.sampledAt = sampledAt
        self.issues = issues
    }
}

private extension OperatingSystemVersion {
    func matches(_ other: OperatingSystemVersion) -> Bool {
        majorVersion == other.majorVersion
            && minorVersion == other.minorVersion
            && patchVersion == other.patchVersion
    }
}
