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

public enum AppleContainerCapability: String, CaseIterable, Equatable, Sendable {
    case systemVersionJSON
    case systemStatusJSON
    case containerListJSON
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

    public init(
        state: AppleContainerServiceStateValue,
        apiServerVersion: String?,
        buildType: String?,
        commit: String?
    ) {
        self.state = state
        self.apiServerVersion = apiServerVersion
        self.buildType = buildType
        self.commit = commit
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
}

public enum AppleContainerFailure: Error, Equatable, Sendable {
    case invalidRequest
    case unsupportedVersion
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
