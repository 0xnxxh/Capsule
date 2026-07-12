import Foundation

public struct AppleContainerRuntimeBinding: Equatable, Sendable {
    public let host: AppleContainerHostPlatform
    public let binary: AppleContainerBinaryIdentity
    public let surface: AppleContainerCLISurface
    public let service: AppleContainerServiceInfo

    public init(
        host: AppleContainerHostPlatform,
        binary: AppleContainerBinaryIdentity,
        surface: AppleContainerCLISurface,
        service: AppleContainerServiceInfo
    ) {
        self.host = host
        self.binary = binary
        self.surface = surface
        self.service = service
    }
}

public struct LocalContainerResourceID: Hashable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) throws {
        guard Self.valid(rawValue, maximumBytes: 256) else {
            throw AppleContainerFailure.invalidRequest
        }
        self.rawValue = rawValue
    }

    private static func valid(_ value: String, maximumBytes: Int) -> Bool {
        (1...maximumBytes).contains(value.utf8.count)
            && value.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value != 0x7F }
    }
}

public struct LocalImageReference: Hashable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) throws {
        guard (1...2_048).contains(rawValue.utf8.count),
              rawValue.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F }) else {
            throw AppleContainerFailure.invalidRequest
        }
        self.rawValue = rawValue
    }
}

public struct LocalVolumeResourceID: Hashable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) throws {
        let pattern = #"^[A-Za-z0-9][A-Za-z0-9_.-]*$"#
        guard rawValue.utf8.count <= 255,
              rawValue.range(of: pattern, options: .regularExpression) != nil else {
            throw AppleContainerFailure.invalidRequest
        }
        self.rawValue = rawValue
    }
}

public struct LocalNetworkResourceID: Hashable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) throws {
        let pattern = #"^[a-z0-9](?:[a-z0-9._-]{0,61}[a-z0-9])?$"#
        guard rawValue.range(of: pattern, options: .regularExpression) != nil else {
            throw AppleContainerFailure.invalidRequest
        }
        self.rawValue = rawValue
    }
}

public struct LocalRegistryEndpoint: Hashable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) throws {
        let normalized = rawValue.lowercased()
        let domainComponent = "(?:[a-z0-9]|[a-z0-9][a-z0-9-]*[a-z0-9])"
        let domain = "\(domainComponent)(?:\\.\(domainComponent))*"
        let ipv6 = #"\[(?:[a-f0-9:]+)\]"#
        let pattern = "^(?:\(domain)|\(ipv6))(?::[0-9]+)?$"
        guard (1...255).contains(normalized.utf8.count),
              normalized.range(of: pattern, options: .regularExpression) != nil,
              Self.validPort(normalized) else {
            throw AppleContainerFailure.invalidRequest
        }
        self.rawValue = normalized == "docker.io"
            ? "registry-1.docker.io"
            : normalized
    }

    private static func validPort(_ value: String) -> Bool {
        let suffix: Substring?
        if value.hasPrefix("[") {
            guard let end = value.firstIndex(of: "]") else { return false }
            suffix = value.index(after: end) < value.endIndex
                ? value[value.index(after: end)...]
                : nil
        } else {
            suffix = value.split(separator: ":", omittingEmptySubsequences: false).count == 2
                ? value[value.lastIndex(of: ":")!...]
                : nil
        }
        guard let suffix else { return true }
        guard suffix.first == ":", let port = Int(suffix.dropFirst()) else { return false }
        return (1...65_535).contains(port)
    }
}

public struct LocalRegistryAccount: Hashable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) throws {
        guard (1...256).contains(rawValue.utf8.count),
              rawValue.unicodeScalars.allSatisfy({
                  $0.value >= 0x20 && $0.value != 0x7F
              }) else {
            throw AppleContainerFailure.invalidRequest
        }
        self.rawValue = rawValue
    }
}

public enum LocalContainerState: String, Equatable, Sendable {
    case unknown
    case stopped
    case running
    case stopping
}

public struct LocalContainerSummary: Equatable, Sendable {
    public let id: LocalContainerResourceID
    public let imageReference: String
    public let state: LocalContainerState
    public let createdAt: Date?
    public let labels: [String: String]
    public let mountCount: Int
    public let networkCount: Int

    public init(
        id: LocalContainerResourceID,
        imageReference: String,
        state: LocalContainerState,
        createdAt: Date?,
        labels: [String: String],
        mountCount: Int,
        networkCount: Int
    ) {
        self.id = id
        self.imageReference = imageReference
        self.state = state
        self.createdAt = createdAt
        self.labels = labels
        self.mountCount = mountCount
        self.networkCount = networkCount
    }
}

public struct LocalContainerDetail: Equatable, Sendable {
    public let summary: LocalContainerSummary
    public let mountSources: [String]
    public let networkNames: [String]
    public let volumeNames: [LocalVolumeResourceID]
    public let readOnly: Bool
    public let runtimeHandler: String?

    public init(
        summary: LocalContainerSummary,
        mountSources: [String],
        networkNames: [String],
        volumeNames: [LocalVolumeResourceID] = [],
        readOnly: Bool,
        runtimeHandler: String?
    ) {
        self.summary = summary
        self.mountSources = mountSources
        self.networkNames = networkNames
        self.volumeNames = volumeNames
        self.readOnly = readOnly
        self.runtimeHandler = runtimeHandler
    }
}

public struct LocalImageVariant: Equatable, Sendable {
    public let operatingSystem: String
    public let architecture: String
    public let variant: String?
    public let digest: String
    public let sizeBytes: Int64

    public init(
        operatingSystem: String,
        architecture: String,
        variant: String?,
        digest: String,
        sizeBytes: Int64
    ) {
        self.operatingSystem = operatingSystem
        self.architecture = architecture
        self.variant = variant
        self.digest = digest
        self.sizeBytes = sizeBytes
    }
}

public struct LocalImageSummary: Equatable, Sendable {
    public let reference: LocalImageReference
    public let digest: String
    public let createdAt: Date?
    public let variants: [LocalImageVariant]

    public init(
        reference: LocalImageReference,
        digest: String,
        createdAt: Date?,
        variants: [LocalImageVariant]
    ) {
        self.reference = reference
        self.digest = digest
        self.createdAt = createdAt
        self.variants = variants
    }
}

public struct LocalImageDetail: Equatable, Sendable {
    public let summary: LocalImageSummary

    public init(summary: LocalImageSummary) {
        self.summary = summary
    }
}

public struct LocalVolumeSummary: Equatable, Sendable {
    public let id: LocalVolumeResourceID
    public let driver: String
    public let format: String
    public let createdAt: Date?
    public let labels: [String: String]
    public let options: [String: String]
    public let sizeBytes: UInt64?
    public let isAnonymous: Bool

    public init(
        id: LocalVolumeResourceID,
        driver: String,
        format: String,
        createdAt: Date?,
        labels: [String: String],
        options: [String: String],
        sizeBytes: UInt64?,
        isAnonymous: Bool
    ) {
        self.id = id
        self.driver = driver
        self.format = format
        self.createdAt = createdAt
        self.labels = labels
        self.options = options
        self.sizeBytes = sizeBytes
        self.isAnonymous = isAnonymous
    }
}

public struct LocalVolumeDetail: Equatable, Sendable {
    public let summary: LocalVolumeSummary
    public let source: String

    public var labels: [String: String] { summary.labels }

    public init(summary: LocalVolumeSummary, source: String) {
        self.summary = summary
        self.source = source
    }
}

public struct LocalNetworkSummary: Equatable, Sendable {
    public let id: LocalNetworkResourceID
    public let mode: String
    public let createdAt: Date?
    public let labels: [String: String]
    public let plugin: String
    public let ipv4Subnet: String?
    public let ipv6Subnet: String?
    public let isBuiltin: Bool

    public init(
        id: LocalNetworkResourceID,
        mode: String,
        createdAt: Date?,
        labels: [String: String],
        plugin: String,
        ipv4Subnet: String?,
        ipv6Subnet: String?,
        isBuiltin: Bool
    ) {
        self.id = id
        self.mode = mode
        self.createdAt = createdAt
        self.labels = labels
        self.plugin = plugin
        self.ipv4Subnet = ipv4Subnet
        self.ipv6Subnet = ipv6Subnet
        self.isBuiltin = isBuiltin
    }
}

public struct LocalNetworkDetail: Equatable, Sendable {
    public let summary: LocalNetworkSummary
    public let ipv4Gateway: String?
    public let options: [String: String]

    public init(
        summary: LocalNetworkSummary,
        ipv4Gateway: String?,
        options: [String: String]
    ) {
        self.summary = summary
        self.ipv4Gateway = ipv4Gateway
        self.options = options
    }
}

public struct LocalRegistrySummary: Equatable, Sendable {
    public let endpoint: LocalRegistryEndpoint
    public let account: LocalRegistryAccount
    public let createdAt: Date
    public let modifiedAt: Date

    public init(
        endpoint: LocalRegistryEndpoint,
        account: LocalRegistryAccount,
        createdAt: Date,
        modifiedAt: Date
    ) {
        self.endpoint = endpoint
        self.account = account
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}

public struct LocalRegistryIdentity: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let sampledAt: Date
    public let endpoint: LocalRegistryEndpoint
    public let account: LocalRegistryAccount
    public let modifiedAt: Date

    public init(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        endpoint: LocalRegistryEndpoint,
        account: LocalRegistryAccount,
        modifiedAt: Date
    ) throws {
        guard sampledAt.timeIntervalSince1970 >= 0,
              modifiedAt.timeIntervalSince1970 >= 0 else {
            throw AppleContainerFailure.invalidRequest
        }
        self.binding = binding
        self.sampledAt = sampledAt
        self.endpoint = endpoint
        self.account = account
        self.modifiedAt = modifiedAt
    }
}

public struct LocalContainerIdentity: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let sampledAt: Date
    public let id: LocalContainerResourceID

    public init(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        id: LocalContainerResourceID
    ) throws {
        guard sampledAt.timeIntervalSince1970 >= 0 else {
            throw AppleContainerFailure.invalidRequest
        }
        self.binding = binding
        self.sampledAt = sampledAt
        self.id = id
    }
}

public struct LocalImageIdentity: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let sampledAt: Date
    public let reference: LocalImageReference
    public let digest: String

    public init(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        reference: LocalImageReference,
        digest: String
    ) throws {
        guard sampledAt.timeIntervalSince1970 >= 0,
              digest.hasPrefix("sha256:"), digest.utf8.count <= 256 else {
            throw AppleContainerFailure.invalidRequest
        }
        self.binding = binding
        self.sampledAt = sampledAt
        self.reference = reference
        self.digest = digest
    }
}

public struct LocalVolumeIdentity: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let sampledAt: Date
    public let id: LocalVolumeResourceID

    public init(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        id: LocalVolumeResourceID
    ) throws {
        guard sampledAt.timeIntervalSince1970 >= 0 else {
            throw AppleContainerFailure.invalidRequest
        }
        self.binding = binding
        self.sampledAt = sampledAt
        self.id = id
    }
}

public struct LocalNetworkIdentity: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let sampledAt: Date
    public let id: LocalNetworkResourceID

    public init(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        id: LocalNetworkResourceID
    ) throws {
        guard sampledAt.timeIntervalSince1970 >= 0 else {
            throw AppleContainerFailure.invalidRequest
        }
        self.binding = binding
        self.sampledAt = sampledAt
        self.id = id
    }
}

public enum LocalRuntimeResourceUnavailableReason: Equatable, Sendable {
    case binaryMissing
    case serviceNotRunning
    case capabilityUnavailable
    case commandFailed
    case parserFailure
    case cancelled
}

public enum LocalRuntimeResourceIssueReason: Equatable, Sendable {
    case missingIdentity
    case missingDigest
    case invalidField
}

public enum LocalRuntimeResourceIssue: Equatable, Sendable {
    case item(index: Int, reason: LocalRuntimeResourceIssueReason)
}

public enum LocalRuntimeResourceAvailability: Equatable, Sendable {
    case available
    case partial
    case unavailable(LocalRuntimeResourceUnavailableReason)
    case stale(LocalRuntimeResourceUnavailableReason)
    case lastKnown(LocalRuntimeResourceUnavailableReason)
    case unknown
}

public struct LocalRuntimeResourceProvenance: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let sampledAt: Date

    public init(binding: AppleContainerRuntimeBinding, sampledAt: Date) {
        self.binding = binding
        self.sampledAt = sampledAt
    }
}

public struct LocalRuntimeResourceSnapshot<Value: Equatable & Sendable>: Equatable, Sendable {
    public let availability: LocalRuntimeResourceAvailability
    public let values: [Value]
    public let lastKnownValues: [Value]?
    public let provenance: LocalRuntimeResourceProvenance?
    public let attemptedAt: Date
    public let lastSuccessfulSampledAt: Date?
    public let issues: [LocalRuntimeResourceIssue]

    public var isEmptySuccess: Bool {
        availability == .available && values.isEmpty
    }

    public static func available(
        _ values: [Value],
        provenance: LocalRuntimeResourceProvenance
    ) -> Self {
        Self(
            availability: .available,
            values: values,
            lastKnownValues: nil,
            provenance: provenance,
            attemptedAt: provenance.sampledAt,
            lastSuccessfulSampledAt: provenance.sampledAt,
            issues: []
        )
    }

    public static func partial(
        _ values: [Value],
        issues: [LocalRuntimeResourceIssue],
        provenance: LocalRuntimeResourceProvenance
    ) -> Self {
        Self(
            availability: .partial,
            values: values,
            lastKnownValues: nil,
            provenance: provenance,
            attemptedAt: provenance.sampledAt,
            lastSuccessfulSampledAt: provenance.sampledAt,
            issues: issues
        )
    }

    public static func unavailable(
        _ reason: LocalRuntimeResourceUnavailableReason,
        attemptedAt: Date,
        binding: AppleContainerRuntimeBinding
    ) -> Self {
        Self(
            availability: .unavailable(reason),
            values: [],
            lastKnownValues: nil,
            provenance: LocalRuntimeResourceProvenance(
                binding: binding,
                sampledAt: attemptedAt
            ),
            attemptedAt: attemptedAt,
            lastSuccessfulSampledAt: nil,
            issues: []
        )
    }

    public static func stale(
        _ values: [Value],
        reason: LocalRuntimeResourceUnavailableReason,
        provenance: LocalRuntimeResourceProvenance,
        attemptedAt: Date
    ) -> Self {
        Self(
            availability: .stale(reason),
            values: values,
            lastKnownValues: nil,
            provenance: provenance,
            attemptedAt: attemptedAt,
            lastSuccessfulSampledAt: provenance.sampledAt,
            issues: []
        )
    }

    public static func unknown(
        binding: AppleContainerRuntimeBinding,
        attemptedAt: Date
    ) -> Self {
        Self(
            availability: .unknown,
            values: [],
            lastKnownValues: nil,
            provenance: LocalRuntimeResourceProvenance(
                binding: binding,
                sampledAt: attemptedAt
            ),
            attemptedAt: attemptedAt,
            lastSuccessfulSampledAt: nil,
            issues: []
        )
    }

    public func retainingLastKnown(from previous: Self) -> Self {
        let retained = previous.values.isEmpty
            ? previous.lastKnownValues
            : previous.values
        guard let retained else { return self }
        let reason: LocalRuntimeResourceUnavailableReason = switch availability {
        case .unavailable(let value), .stale(let value), .lastKnown(let value): value
        default: .commandFailed
        }
        return Self(
            availability: .lastKnown(reason),
            values: [],
            lastKnownValues: retained,
            provenance: provenance,
            attemptedAt: attemptedAt,
            lastSuccessfulSampledAt: previous.lastSuccessfulSampledAt,
            issues: issues
        )
    }
}

public struct LocalRuntimeResourceInventory: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let attemptedAt: Date
    public let containers: LocalRuntimeResourceSnapshot<LocalContainerSummary>
    public let images: LocalRuntimeResourceSnapshot<LocalImageSummary>
    public let volumes: LocalRuntimeResourceSnapshot<LocalVolumeSummary>
    public let networks: LocalRuntimeResourceSnapshot<LocalNetworkSummary>
    public let registries: LocalRuntimeResourceSnapshot<LocalRegistrySummary>

    public init(
        binding: AppleContainerRuntimeBinding,
        attemptedAt: Date,
        containers: LocalRuntimeResourceSnapshot<LocalContainerSummary>,
        images: LocalRuntimeResourceSnapshot<LocalImageSummary>,
        volumes: LocalRuntimeResourceSnapshot<LocalVolumeSummary>? = nil,
        networks: LocalRuntimeResourceSnapshot<LocalNetworkSummary>? = nil,
        registries: LocalRuntimeResourceSnapshot<LocalRegistrySummary>? = nil
    ) {
        self.binding = binding
        self.attemptedAt = attemptedAt
        self.containers = containers
        self.images = images
        self.volumes = volumes ?? .unknown(binding: binding, attemptedAt: attemptedAt)
        self.networks = networks ?? .unknown(binding: binding, attemptedAt: attemptedAt)
        self.registries = registries ?? .unknown(binding: binding, attemptedAt: attemptedAt)
    }
}

public enum AppleContainerResourceReadOperation: Equatable, Sendable {
    case listContainers
    case inspectContainer(LocalContainerIdentity)
    case listImages
    case inspectImage(LocalImageIdentity)
    case listVolumes
    case inspectVolume(LocalVolumeIdentity)
    case listNetworks
    case inspectNetwork(LocalNetworkIdentity)
    case listRegistries

    var capability: AppleContainerOperationCapability {
        switch self {
        case .listContainers: .containerList
        case .inspectContainer: .containerInspect
        case .listImages: .imageList
        case .inspectImage: .imageInspect
        case .listVolumes: .volumeList
        case .inspectVolume: .volumeInspect
        case .listNetworks: .networkList
        case .inspectNetwork: .networkInspect
        case .listRegistries: .registryList
        }
    }

    var parser: AppleContainerParser {
        switch self {
        case .listContainers: .containerList
        case .inspectContainer: .containerInspect
        case .listImages: .imageList
        case .inspectImage: .imageInspect
        case .listVolumes: .volumeList
        case .inspectVolume: .volumeInspect
        case .listNetworks: .networkList
        case .inspectNetwork: .networkInspect
        case .listRegistries: .registryList
        }
    }
}

public struct AppleContainerResourceReadRequest: Equatable, Sendable {
    public let id: UUID
    public let executableURL: URL
    public let binding: AppleContainerRuntimeBinding
    public let operation: AppleContainerResourceReadOperation
    public let environment: LocalProcessEnvironment
    public let sampledAt: Date
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        executableURL: URL,
        binding: AppleContainerRuntimeBinding,
        operation: AppleContainerResourceReadOperation,
        environment: LocalProcessEnvironment? = nil,
        sampledAt: Date = Date(),
        timeoutSeconds: Double
    ) throws {
        let normalized = executableURL.standardizedFileURL
        guard normalized == binding.binary.executableURL.standardizedFileURL,
              binding.surface.supports(operation.capability),
              sampledAt.timeIntervalSince1970 >= 0,
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw AppleContainerFailure.invalidRequest
        }
        if binding.surface.requirement(for: operation.capability).service == .running,
           binding.service.state != .running {
            throw AppleContainerFailure.serviceUnavailable
        }
        switch operation {
        case .inspectContainer(let identity):
            guard identity.binding == binding else {
                throw AppleContainerFailure.invalidRequest
            }
        case .inspectImage(let identity):
            guard identity.binding == binding else {
                throw AppleContainerFailure.invalidRequest
            }
        case .inspectVolume(let identity):
            guard identity.binding == binding else {
                throw AppleContainerFailure.invalidRequest
            }
        case .inspectNetwork(let identity):
            guard identity.binding == binding else {
                throw AppleContainerFailure.invalidRequest
            }
        default:
            break
        }
        self.id = id
        self.executableURL = normalized
        self.binding = binding
        self.operation = operation
        self.environment = try environment ?? LocalProcessEnvironment()
        self.sampledAt = sampledAt
        self.timeoutSeconds = timeoutSeconds
    }
}

public enum AppleContainerResourceReadPayload: Equatable, Sendable {
    case containers(LocalRuntimeResourceSnapshot<LocalContainerSummary>)
    case containerDetail(LocalContainerDetail)
    case images(LocalRuntimeResourceSnapshot<LocalImageSummary>)
    case imageDetail(LocalImageDetail)
    case volumes(LocalRuntimeResourceSnapshot<LocalVolumeSummary>)
    case volumeDetail(LocalVolumeDetail)
    case networks(LocalRuntimeResourceSnapshot<LocalNetworkSummary>)
    case networkDetail(LocalNetworkDetail)
    case registries(LocalRuntimeResourceSnapshot<LocalRegistrySummary>)
}

public extension LocalRuntimeDiscoverySnapshot {
    func resourceBinding() throws -> AppleContainerRuntimeBinding {
        guard hostSupport == .supported,
              case .installed(let binary) = binaryState,
              case .installed(let version) = versionState,
              let service = serviceState.info,
              capabilities.values == Set(AppleContainerCapability.allCases) else {
            throw AppleContainerFailure.invalidRequest
        }
        return AppleContainerRuntimeBinding(
            host: platform,
            binary: binary,
            surface: try AppleContainerCLISurface.proven(version: version),
            service: service
        )
    }
}
