import Foundation
import CapsuleCore

enum OneTimeSecretInput {
    static func take(_ input: inout String) -> String {
        let value = input
        input = ""
        return value
    }
}

struct HostHealth {
    enum State: Equatable {
        case healthy
        case warning
        case stale
        case offline
        case unknown
    }

    let state: State
    let reason: String
    let sortOrder: Int
    let freshness: SnapshotFreshness.State

    init(snapshot: HostSnapshot?, now: Date) {
        let projection = SnapshotFreshness(snapshot: snapshot, now: now)
        freshness = projection.state
        switch projection.state {
        case .neverRefreshed:
            state = .unknown
            reason = "Never refreshed"
            sortOrder = 2
            return
        case .unavailable:
            state = .offline
            reason = projection.failure?.message ?? "Latest refresh failed"
            sortOrder = 0
            return
        case .lastKnown:
            state = .offline
            reason = "Last-Known: \(projection.failure?.message ?? "latest refresh failed")"
            sortOrder = 0
            return
        case .stale:
            state = .stale
            if projection.restoredAt != nil {
                reason = "Restored snapshot — refresh required"
            } else if projection.sampledAt.map({ $0 > now }) == true {
                reason = "Snapshot time is ahead of this Mac — refresh required"
            } else {
                reason = "Stale snapshot — last sampled over 10 minutes ago"
            }
            sortOrder = 1
            return
        case .fresh:
            break
        }
        guard let snapshot else {
            state = .unknown
            reason = "Never refreshed"
            sortOrder = 2
            return
        }
        let elevated = [snapshot.cpuPercent, snapshot.memoryPercent, snapshot.diskPercent]
            .compactMap { $0 }
            .first { $0 >= 85 }
        if elevated != nil {
            state = .warning
            reason = "A health metric is above 85%"
            sortOrder = 1
        } else if snapshot.fieldErrors.isEmpty {
            state = .healthy
            reason = "Read-only probe succeeded"
            sortOrder = 3
        } else {
            state = .unknown
            reason = snapshot.fieldErrors.values.sorted().first ?? "Some metrics are unknown"
            sortOrder = 2
        }
    }

    var isUnhealthy: Bool { state != .healthy }
    var showsCurrentMetrics: Bool { freshness == .fresh }
}

struct RemoteCommandPresentation: Equatable {
    enum State: Equatable {
        case running
        case succeeded(RemoteCommandResult)
        case failed(CapsuleError)
    }

    let requestID: UUID
    let hostID: UUID
    let displayCommand: String
    let timeoutSeconds: Int
    let outputPolicy: RemoteCommandOutputPolicy
    let riskLevel: CommandRiskLevel
    var state: State
    var auditPersistenceFailed: Bool
}

struct CommandSnippetDraft: Identifiable {
    var id: UUID
    var name = ""
    var summary = ""
    var commandTemplate = ""
    var variables: [CommandSnippetVariableDraft] = []
    var riskLevel: CommandRiskLevel = .low
    var allowedEnvironments: Set<HostEnvironment> = [.development]
    var createdAt = Date()
    var isNew = true

    init() {
        id = UUID()
    }

    init(snippet: CommandSnippet) {
        id = snippet.id
        name = snippet.name
        summary = snippet.summary
        commandTemplate = snippet.commandTemplate
        variables = snippet.variables.map(CommandSnippetVariableDraft.init)
        riskLevel = snippet.riskLevel
        allowedEnvironments = Set(snippet.allowedEnvironments)
        createdAt = snippet.createdAt
        isNew = false
    }

    func makeSnippet() throws -> CommandSnippet {
        try CommandSnippet(
            id: id,
            name: name,
            summary: summary,
            commandTemplate: commandTemplate,
            variables: variables.map { $0.makeVariable() },
            riskLevel: riskLevel,
            allowedEnvironments: HostEnvironment.allCases.filter(
                allowedEnvironments.contains
            ),
            createdAt: createdAt,
            updatedAt: Date()
        )
    }
}

struct CommandSnippetVariableDraft: Identifiable {
    var id = UUID()
    var key = ""
    var label = ""
    var kind: CommandSnippetVariableKind = .text
    var required = true
    var defaultValue = ""
    var options = ""

    init() {}

    init(variable: CommandSnippetVariable) {
        key = variable.key
        label = variable.label
        kind = variable.kind
        required = variable.required
        defaultValue = variable.defaultValue ?? ""
        options = variable.options.joined(separator: ", ")
    }

    func makeVariable() -> CommandSnippetVariable {
        CommandSnippetVariable(
            key: key.trimmingCharacters(in: .whitespacesAndNewlines),
            label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind,
            required: required,
            defaultValue: kind == .secret || defaultValue.isEmpty
                ? nil
                : defaultValue,
            options: kind == .choice
                ? options.split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines)
                }.filter { !$0.isEmpty }
                : []
        )
    }
}

struct HostDraft: Identifiable {
    let id = UUID()
    var hostID: UUID?
    var name = ""
    var hostname = ""
    var port = 22
    var username = ""
    var group = ""
    var tags = ""
    var environment: HostEnvironment = .development
    var defaultRemotePath = ""
    var credential = CredentialDraft()
    var replaceCredential = false

    init() {}

    init(host: CapsuleCore.Host, reference: CredentialReference?) {
        hostID = host.id
        name = host.name
        hostname = host.hostname
        port = host.port
        username = host.username
        group = host.group
        tags = host.tags.joined(separator: ", ")
        environment = host.environment
        defaultRemotePath = host.defaultRemotePath
        credential.displayName = reference?.displayName ?? "Existing credential"
        credential.kind = reference?.kind ?? .password
    }

    func makeHost(credentialReferenceID: UUID) -> CapsuleCore.Host {
        CapsuleCore.Host(
            id: hostID ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            hostname: hostname.trimmingCharacters(in: .whitespacesAndNewlines),
            port: port,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            credentialReferenceID: credentialReferenceID,
            group: group.trimmingCharacters(in: .whitespacesAndNewlines),
            tags: tags.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty },
            environment: environment,
            defaultRemotePath: defaultRemotePath.trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: Date()
        )
    }
}

struct CredentialDraft {
    var displayName = ""
    var kind: CredentialKind = .password
    var password = ""
    var privateKey = ""
    var passphrase = ""
    var savePassphrase = false

    func makeSecret() throws -> CredentialSecret {
        switch kind {
        case .password:
            return .password(Data(password.utf8))
        case .privateKey:
            return .privateKey(Data(privateKey.utf8), savedPassphrase: nil)
        case .privateKeyWithPassphrase:
            guard !passphrase.isEmpty else { throw CapsuleError.unsupportedPrivateKey }
            return .privateKey(
                Data(privateKey.utf8),
                savedPassphrase: savePassphrase ? Data(passphrase.utf8) : nil
            )
        }
    }

    func makeValidationSecret() throws -> CredentialSecret {
        switch kind {
        case .password:
            return .password(Data(password.utf8))
        case .privateKey:
            return .privateKey(Data(privateKey.utf8), savedPassphrase: nil)
        case .privateKeyWithPassphrase:
            guard !passphrase.isEmpty else { throw CapsuleError.unsupportedPrivateKey }
            return .privateKey(Data(privateKey.utf8), savedPassphrase: Data(passphrase.utf8))
        }
    }
}
