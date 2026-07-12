import Foundation

public enum LocalRuntimeHistoryAction: String, Codable, CaseIterable, Hashable, Sendable {
    case systemStart, systemStop
    case containerRun, containerStart, containerStop, containerKill, containerDelete
    case imagePull, imageBuild, imageTag, imagePush, imageDelete, imagePrune
    case volumeCreate, volumeDelete, volumePrune
    case networkCreate, networkDelete, networkPrune
    case registryLogin, registryLogout
}

public enum LocalRuntimeHistoryOutcome: String, Codable, CaseIterable, Hashable, Sendable {
    case notDispatched
    case verified
    case executedUnconfirmed
    case partialApplication
    case outcomeUnknown
}

public enum LocalRuntimeHistoryTargetKind: String, Codable, CaseIterable, Hashable, Sendable {
    case service, container, image, volume, network, registry
}

public struct LocalRuntimeHistoryTarget: Codable, Equatable, Sendable {
    public let kind: LocalRuntimeHistoryTargetKind
    public let value: String

    public init(kind: LocalRuntimeHistoryTargetKind, value: String) throws {
        guard (1...512).contains(value.utf8.count),
              value.unicodeScalars.allSatisfy({
                  $0.value >= 0x20 && $0.value != 0x7F
              }) else {
            throw CapsuleError.invalidBackup
        }
        try Self.validate(kind: kind, value: value)
        self.kind = kind
        self.value = value
    }

    private static func validate(
        kind: LocalRuntimeHistoryTargetKind,
        value: String
    ) throws {
        switch kind {
        case .service:
            guard value == "apple-container-service" else {
                throw CapsuleError.invalidBackup
            }
        case .container:
            _ = try LocalContainerResourceID(value)
        case .image:
            if value != "unused-images" { _ = try LocalImageReference(value) }
        case .volume:
            if !validAggregate(value, prefix: "unused-volumes:") {
                _ = try LocalVolumeResourceID(value)
            }
        case .network:
            if !validAggregate(value, prefix: "unused-networks:") {
                _ = try LocalNetworkResourceID(value)
            }
        case .registry:
            _ = try LocalRegistryEndpoint(value)
        }
    }

    private static func validAggregate(_ value: String, prefix: String) -> Bool {
        guard value.hasPrefix(prefix),
              let count = Int(value.dropFirst(prefix.count)) else { return false }
        return count >= 0
    }
}

public struct LocalRuntimeHistoryEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let action: LocalRuntimeHistoryAction
    public let target: LocalRuntimeHistoryTarget
    public let occurredAt: Date
    public let outcome: LocalRuntimeHistoryOutcome

    public init(
        id: UUID = UUID(),
        action: LocalRuntimeHistoryAction,
        target: LocalRuntimeHistoryTarget,
        occurredAt: Date = Date(),
        outcome: LocalRuntimeHistoryOutcome
    ) throws {
        guard occurredAt.timeIntervalSince1970 >= 0 else {
            throw CapsuleError.invalidBackup
        }
        self.id = id
        self.action = action
        self.target = target
        self.occurredAt = occurredAt
        self.outcome = outcome
    }

    static func validate(_ value: Self) throws {
        _ = try LocalRuntimeHistoryEntry(
            id: value.id,
            action: value.action,
            target: LocalRuntimeHistoryTarget(
                kind: value.target.kind,
                value: value.target.value
            ),
            occurredAt: value.occurredAt,
            outcome: value.outcome
        )
    }
}

public struct LocalRuntimeHistoryFilter: Equatable, Sendable {
    public let actions: Set<LocalRuntimeHistoryAction>
    public let outcomes: Set<LocalRuntimeHistoryOutcome>

    public init(
        actions: Set<LocalRuntimeHistoryAction> = [],
        outcomes: Set<LocalRuntimeHistoryOutcome> = []
    ) {
        self.actions = actions
        self.outcomes = outcomes
    }

    func matches(_ entry: LocalRuntimeHistoryEntry) -> Bool {
        (actions.isEmpty || actions.contains(entry.action))
            && (outcomes.isEmpty || outcomes.contains(entry.outcome))
    }
}

public struct LocalRuntimePreferences: Codable, Equatable, Sendable {
    public var historyRetentionLimit: Int

    public init(historyRetentionLimit: Int = 200) {
        self.historyRetentionLimit = historyRetentionLimit
    }

    static func validate(_ value: Self) throws {
        guard (1...1_000).contains(value.historyRetentionLimit) else {
            throw CapsuleError.invalidBackup
        }
    }
}

public enum LocalRuntimePresetPayload: Equatable, Sendable {
    case containerRun(name: String, imageReference: String)
    case volumeCreate(name: String, sizeBytes: UInt64?)
    case networkCreate(
        name: String,
        hostOnly: Bool,
        ipv4Subnet: String?,
        ipv6Subnet: String?
    )
    case registryLogin(endpoint: String, account: String, scheme: LocalRegistryScheme)
}

public struct LocalRuntimePreset: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var payload: LocalRuntimePresetPayload
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        payload: LocalRuntimePresetPayload,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) throws {
        self.id = id
        self.name = name
        self.payload = payload
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        try Self.validate(self)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, createdAt, updatedAt
        case containerName, imageReference
        case sizeBytes, hostOnly, ipv4Subnet, ipv6Subnet
        case endpoint, account, scheme
    }

    private enum Kind: String, Codable {
        case containerRun, volumeCreate, networkCreate, registryLogin
    }

    public init(from decoder: Decoder) throws {
        let dynamic = try decoder.container(keyedBy: DynamicCodingKey.self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)
        let allowed = Set(Self.allowedKeys(for: kind).map(\.rawValue))
        guard Set(dynamic.allKeys.map(\.stringValue)).isSubset(of: allowed) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown preset field")
            )
        }
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        payload = switch kind {
        case .containerRun:
            .containerRun(
                name: try container.decode(String.self, forKey: .containerName),
                imageReference: try container.decode(String.self, forKey: .imageReference)
            )
        case .volumeCreate:
            .volumeCreate(
                name: try container.decode(String.self, forKey: .containerName),
                sizeBytes: try container.decodeIfPresent(UInt64.self, forKey: .sizeBytes)
            )
        case .networkCreate:
            .networkCreate(
                name: try container.decode(String.self, forKey: .containerName),
                hostOnly: try container.decode(Bool.self, forKey: .hostOnly),
                ipv4Subnet: try container.decodeIfPresent(String.self, forKey: .ipv4Subnet),
                ipv6Subnet: try container.decodeIfPresent(String.self, forKey: .ipv6Subnet)
            )
        case .registryLogin:
            .registryLogin(
                endpoint: try container.decode(String.self, forKey: .endpoint),
                account: try container.decode(String.self, forKey: .account),
                scheme: try container.decode(LocalRegistryScheme.self, forKey: .scheme)
            )
        }
        try Self.validate(self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        switch payload {
        case .containerRun(let name, let imageReference):
            try container.encode(Kind.containerRun, forKey: .kind)
            try container.encode(name, forKey: .containerName)
            try container.encode(imageReference, forKey: .imageReference)
        case .volumeCreate(let name, let sizeBytes):
            try container.encode(Kind.volumeCreate, forKey: .kind)
            try container.encode(name, forKey: .containerName)
            try container.encodeIfPresent(sizeBytes, forKey: .sizeBytes)
        case .networkCreate(let name, let hostOnly, let ipv4, let ipv6):
            try container.encode(Kind.networkCreate, forKey: .kind)
            try container.encode(name, forKey: .containerName)
            try container.encode(hostOnly, forKey: .hostOnly)
            try container.encodeIfPresent(ipv4, forKey: .ipv4Subnet)
            try container.encodeIfPresent(ipv6, forKey: .ipv6Subnet)
        case .registryLogin(let endpoint, let account, let scheme):
            try container.encode(Kind.registryLogin, forKey: .kind)
            try container.encode(endpoint, forKey: .endpoint)
            try container.encode(account, forKey: .account)
            try container.encode(scheme, forKey: .scheme)
        }
    }

    static func validate(_ value: Self) throws {
        guard (1...80).contains(value.name.trimmingCharacters(in: .whitespaces).utf8.count),
              value.createdAt.timeIntervalSince1970 >= 0,
              value.updatedAt.timeIntervalSince1970 >= 0 else {
            throw CapsuleError.invalidBackup
        }
        switch value.payload {
        case .containerRun(let name, let image):
            _ = try LocalContainerResourceID(name)
            _ = try LocalImageReference(image)
        case .volumeCreate(let name, let size):
            _ = try LocalVolumeResourceID(name)
            guard size == nil || size! > 0 else { throw CapsuleError.invalidBackup }
        case .networkCreate(let name, let hostOnly, let ipv4, let ipv6):
            _ = try LocalNetworkResourceID(name)
            _ = try LocalNetworkCreateOptions(
                id: LocalNetworkResourceID(name),
                hostOnly: hostOnly,
                ipv4Subnet: ipv4,
                ipv6Subnet: ipv6,
                labels: [:],
                options: [:]
            )
        case .registryLogin(let endpoint, let account, let scheme):
            _ = try LocalRegistryLoginOptions(
                endpoint: LocalRegistryEndpoint(endpoint),
                account: LocalRegistryAccount(account),
                scheme: scheme
            )
        }
    }

    static func normalizedName(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func allowedKeys(for kind: Kind) -> [CodingKeys] {
        let common: [CodingKeys] = [.id, .name, .kind, .createdAt, .updatedAt]
        let specific: [CodingKeys] = switch kind {
        case .containerRun: [.containerName, .imageReference]
        case .volumeCreate: [.containerName, .sizeBytes]
        case .networkCreate: [.containerName, .hostOnly, .ipv4Subnet, .ipv6Subnet]
        case .registryLogin: [.endpoint, .account, .scheme]
        }
        return common + specific
    }
}

public enum LocalRuntimeHistoryExporter {
    private struct Envelope: Codable {
        let formatVersion: Int
        let exportedAt: Date
        let entries: [LocalRuntimeHistoryEntry]
    }

    public static func data(
        entries: [LocalRuntimeHistoryEntry],
        exportedAt: Date = Date()
    ) throws -> Data {
        try entries.forEach(LocalRuntimeHistoryEntry.validate)
        return try JSONEncoder.capsule.encode(
            Envelope(formatVersion: 1, exportedAt: exportedAt, entries: entries)
        )
    }
}

private struct DynamicCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil

    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}
