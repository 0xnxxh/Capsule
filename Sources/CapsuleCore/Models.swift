import Foundation

public enum HostEnvironment: String, Codable, CaseIterable, Sendable {
    case production
    case staging
    case development
    case homelab
}

public enum CredentialKind: String, Codable, CaseIterable, Sendable {
    case password
    case privateKey
    case privateKeyWithPassphrase
}

public struct CredentialReference: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: CredentialKind
    public var vaultEntryID: UUID
    public var displayName: String
    public var lastUsedAt: Date?

    public init(
        id: UUID = UUID(),
        kind: CredentialKind,
        vaultEntryID: UUID,
        displayName: String,
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.vaultEntryID = vaultEntryID
        self.displayName = displayName
        self.lastUsedAt = lastUsedAt
    }
}

public struct Host: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var hostname: String
    public var port: Int
    public var username: String
    public var credentialReferenceID: UUID
    public var group: String
    public var tags: [String]
    public var environment: HostEnvironment
    public var defaultRemotePath: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        hostname: String,
        port: Int = 22,
        username: String,
        credentialReferenceID: UUID,
        group: String = "",
        tags: [String] = [],
        environment: HostEnvironment = .development,
        defaultRemotePath: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.hostname = hostname
        self.port = port
        self.username = username
        self.credentialReferenceID = credentialReferenceID
        self.group = group
        self.tags = tags
        self.environment = environment
        self.defaultRemotePath = defaultRemotePath
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public enum RemoteFailureStage: String, Codable, CaseIterable, Sendable {
    case dns
    case tcp
    case handshake
    case authentication
    case knownHost
    case timeout
    case cancelled
    case probe
    case parse
    case permission
    case vault
}

public struct ProbeFailure: Codable, Equatable, Sendable {
    public var stage: RemoteFailureStage
    public var code: String
    public var message: String

    public init(stage: RemoteFailureStage, code: String, message: String) {
        self.stage = stage
        self.code = code
        self.message = message
    }
}

public struct HostSnapshot: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var hostID: UUID
    public var sampledAt: Date
    public var latencyMilliseconds: Double?
    public var cpuPercent: Double?
    public var memoryPercent: Double?
    public var diskPercent: Double?
    public var uptimeSeconds: Double?
    public var fieldErrors: [String: String]
    public var failure: ProbeFailure?

    public init(
        id: UUID = UUID(),
        hostID: UUID,
        sampledAt: Date = Date(),
        latencyMilliseconds: Double? = nil,
        cpuPercent: Double? = nil,
        memoryPercent: Double? = nil,
        diskPercent: Double? = nil,
        uptimeSeconds: Double? = nil,
        fieldErrors: [String: String] = [:],
        failure: ProbeFailure? = nil
    ) {
        self.id = id
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.latencyMilliseconds = latencyMilliseconds
        self.cpuPercent = cpuPercent
        self.memoryPercent = memoryPercent
        self.diskPercent = diskPercent
        self.uptimeSeconds = uptimeSeconds
        self.fieldErrors = fieldErrors
        self.failure = failure
    }
}

public enum AuditKind: String, Codable, CaseIterable, Sendable {
    case hostCreated
    case hostUpdated
    case hostDeleted
    case vaultCreated
    case vaultUnlocked
    case vaultLocked
    case vaultMasterPasswordChanged
    case credentialCreated
    case credentialUpdated
    case credentialDeleted
    case connectionAttempt
    case connectionFailed
    case knownHostAccepted
    case knownHostRejected
    case knownHostChanged
    case probeStarted
    case probeSucceeded
    case probeFailed
    case lastKnownViewed
}

public enum AuditOutcome: String, Codable, CaseIterable, Sendable {
    case success
    case failure
    case cancelled
    case blocked
}

public struct AuditRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: AuditKind
    public var hostID: UUID?
    public var occurredAt: Date
    public var outcome: AuditOutcome
    public var summary: String
    public var details: [String: String]

    public init(
        id: UUID = UUID(),
        kind: AuditKind,
        hostID: UUID? = nil,
        occurredAt: Date = Date(),
        outcome: AuditOutcome,
        summary: String,
        details: [String: String] = [:]
    ) {
        self.id = id
        self.kind = kind
        self.hostID = hostID
        self.occurredAt = occurredAt
        self.outcome = outcome
        self.summary = summary
        self.details = details
    }
}

public struct KnownHostRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID { hostID }
    public var hostID: UUID
    public var algorithm: String
    public var openSSHKey: String
    public var fingerprint: String
    public var acceptedAt: Date

    public init(
        hostID: UUID,
        algorithm: String,
        openSSHKey: String,
        fingerprint: String,
        acceptedAt: Date = Date()
    ) {
        self.hostID = hostID
        self.algorithm = algorithm
        self.openSSHKey = openSSHKey
        self.fingerprint = fingerprint
        self.acceptedAt = acceptedAt
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var probeTimeoutSeconds: Int
    public var preferDarkAppearance: Bool

    public init(probeTimeoutSeconds: Int = 12, preferDarkAppearance: Bool = true) {
        self.probeTimeoutSeconds = probeTimeoutSeconds
        self.preferDarkAppearance = preferDarkAppearance
    }
}

public struct MetadataDocument: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var hosts: [Host]
    public var credentialReferences: [CredentialReference]
    public var knownHosts: [KnownHostRecord]
    public var snapshots: [HostSnapshot]
    public var auditRecords: [AuditRecord]
    public var settings: AppSettings

    public init(
        formatVersion: Int = 1,
        hosts: [Host] = [],
        credentialReferences: [CredentialReference] = [],
        knownHosts: [KnownHostRecord] = [],
        snapshots: [HostSnapshot] = [],
        auditRecords: [AuditRecord] = [],
        settings: AppSettings = AppSettings()
    ) {
        self.formatVersion = formatVersion
        self.hosts = hosts
        self.credentialReferences = credentialReferences
        self.knownHosts = knownHosts
        self.snapshots = snapshots
        self.auditRecords = auditRecords
        self.settings = settings
    }
}
