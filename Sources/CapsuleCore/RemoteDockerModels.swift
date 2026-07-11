import Foundation

public struct RemoteDockerSemanticVersion: Equatable, Comparable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let suffix: String?

    public init(major: Int, minor: Int, patch: Int, suffix: String?) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.suffix = suffix
    }

    public static func parse(_ value: String) throws -> Self {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix("v") ? String(trimmed.dropFirst()) : trimmed
        let components = normalized.split(separator: "-", maxSplits: 1)
        let numbers = components[0].split(separator: ".", omittingEmptySubsequences: false)
        guard numbers.count >= 2,
              numbers.count <= 3,
              let major = Int(numbers[0]),
              let minor = Int(numbers[1]),
              let patch = numbers.count == 3 ? Int(numbers[2]) : 0 else {
            throw RemoteDockerFailure.unsupportedVersion
        }
        return Self(
            major: major,
            minor: minor,
            patch: patch,
            suffix: components.count == 2 ? String(components[1]) : nil
        )
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

public enum RemoteDockerCapability: String, CaseIterable, Equatable, Sendable {
    case imageJSON
    case containerJSON
    case statsJSON
    case inspectJSON
    case composeJSON
    case composeConfigJSON
    case containerMutations
    case containerExec
    case imageMutations
    case imagePrune
    case composeMutations
    case composeLogs
}

public struct RemoteDockerCapabilityVersion: Equatable, Sendable {
    public let schemaVersion: Int
    public var dockerCLI: RemoteDockerSemanticVersion?
    public var engine: RemoteDockerSemanticVersion?
    public var apiVersion: String?
    public var compose: RemoteDockerSemanticVersion?
    public var capabilities: Set<RemoteDockerCapability>

    public init(
        schemaVersion: Int = 1,
        dockerCLI: RemoteDockerSemanticVersion?,
        engine: RemoteDockerSemanticVersion?,
        apiVersion: String?,
        compose: RemoteDockerSemanticVersion?,
        capabilities: Set<RemoteDockerCapability>
    ) {
        self.schemaVersion = schemaVersion
        self.dockerCLI = dockerCLI
        self.engine = engine
        self.apiVersion = apiVersion
        self.compose = compose
        self.capabilities = capabilities
    }

    public static let undetected = Self(
        dockerCLI: nil,
        engine: nil,
        apiVersion: nil,
        compose: nil,
        capabilities: []
    )
}

public enum RemoteDockerParser: String, Equatable, Sendable {
    case discovery
    case capability
    case images
    case containers
    case stats
    case logs
    case inspect
    case ports
    case composeProjects
    case composeContainers
    case composeConfig
}

public enum RemoteDockerFailure: Error, Equatable, Sendable {
    case invalidRequest
    case hostMismatch
    case requestMismatch
    case requestStale
    case binaryMissing
    case daemonUnavailable
    case permissionDenied
    case composeUnavailable
    case unsupportedVersion
    case unsupportedCapability(RemoteDockerCapability)
    case unsupportedOutput
    case postActionVerificationFailed
    case impactUnavailable
    case confirmationRequired
    case confirmationMismatch
    case stateDrift
    case parserFailure(RemoteDockerParser)
    case ssh(CapsuleError)
}

public struct RemoteDockerRefreshRequest: Equatable, Sendable {
    public let id: UUID
    public let host: Host
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let sampledAt: Date
    public let timeoutSeconds: Int

    public init(
        id: UUID = UUID(),
        host: Host,
        sampledAt: Date = Date(),
        timeoutSeconds: Int
    ) throws {
        try HostValidator.validateConnection(host)
        guard RemoteCommandPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw RemoteDockerFailure.invalidRequest
        }
        self.id = id
        self.host = host
        capabilityVersion = .undetected
        self.sampledAt = sampledAt
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct RemoteDockerContainerIdentity: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let id: String
    public let name: String

    public init(
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        id: String,
        name: String
    ) {
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.id = id
        self.name = name
    }
}

public struct RemoteDockerComposeProjectIdentity: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let name: String
    public let configFiles: [String]

    public init(
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        name: String,
        configFiles: [String]
    ) {
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.name = name
        self.configFiles = configFiles
    }
}

public enum RemoteDockerReadOperation: Equatable, Sendable {
    case dockerClientVersion
    case dockerServerVersion
    case composeVersion
    case capabilityProbe(RemoteDockerCapability)
    case listImages
    case listContainers
    case listStats
    case listComposeProjects
    case composeContainers(RemoteDockerComposeProjectIdentity)
    case containerLogs(RemoteDockerContainerIdentity, tail: Int)
    case containerInspect(RemoteDockerContainerIdentity)
    case containerPorts(RemoteDockerContainerIdentity)
    case composeConfig(RemoteDockerComposeProjectIdentity)

    public static let fixedRefreshOperations: [Self] = [
        .dockerClientVersion,
        .dockerServerVersion,
        .composeVersion,
        .listImages,
        .listContainers,
        .listStats,
        .listComposeProjects
    ]
}

public struct RemoteDockerReadRequest: Equatable, Sendable {
    public let id: UUID
    public let host: Host
    public var hostID: UUID { host.id }
    public let operation: RemoteDockerReadOperation
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let sampledAt: Date
    public let timeoutSeconds: Int

    public init(
        id: UUID = UUID(),
        host: Host,
        operation: RemoteDockerReadOperation,
        capabilityVersion: RemoteDockerCapabilityVersion = .undetected,
        sampledAt: Date = Date(),
        timeoutSeconds: Int
    ) throws {
        try HostValidator.validateConnection(host)
        guard RemoteCommandPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw RemoteDockerFailure.invalidRequest
        }
        try Self.validate(operation, hostID: host.id)
        self.id = id
        self.host = host
        self.operation = operation
        self.capabilityVersion = capabilityVersion
        self.sampledAt = sampledAt
        self.timeoutSeconds = timeoutSeconds
    }

    private static func validate(
        _ operation: RemoteDockerReadOperation,
        hostID: UUID
    ) throws {
        switch operation {
        case .containerLogs(let identity, let tail):
            try validate(identity, hostID: hostID)
            guard (1...10_000).contains(tail) else {
                throw RemoteDockerFailure.invalidRequest
            }
        case .containerInspect(let identity), .containerPorts(let identity):
            try validate(identity, hostID: hostID)
        case .composeContainers(let project), .composeConfig(let project):
            guard project.hostID == hostID else {
                throw RemoteDockerFailure.hostMismatch
            }
            guard validToken(project.name, maximumBytes: 255),
                  !project.configFiles.isEmpty,
                  project.configFiles.allSatisfy({ validToken($0, maximumBytes: 4_096) }) else {
                throw RemoteDockerFailure.invalidRequest
            }
        default:
            return
        }
    }

    private static func validate(
        _ identity: RemoteDockerContainerIdentity,
        hostID: UUID
    ) throws {
        guard identity.hostID == hostID else {
            throw RemoteDockerFailure.hostMismatch
        }
        guard validToken(identity.id, maximumBytes: 256) else {
            throw RemoteDockerFailure.invalidRequest
        }
    }

    private static func validToken(_ value: String, maximumBytes: Int) -> Bool {
        let bytes = value.utf8.count
        return (1...maximumBytes).contains(bytes)
            && value.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F }
    }
}
