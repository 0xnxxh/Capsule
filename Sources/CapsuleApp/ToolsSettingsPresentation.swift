import CapsuleCore
import SwiftUI

enum ToolsWorkspaceLayout: Equatable {
    case split
    case stacked

    init(width: CGFloat) {
        self = width >= 900 ? .split : .stacked
    }
}

enum ToolsUIFixtureState: String, Equatable {
    case settings
    case security
    case localData = "local-data"
    case terminal
    case snippets
    case audit

    init(environmentValue: String?) {
        self = environmentValue.flatMap(Self.init(rawValue:)) ?? .settings
    }

    var destination: AppModel.Destination {
        switch self {
        case .settings, .security, .localData, .terminal: .settings
        case .snippets: .snippets
        case .audit: .audit
        }
    }

    var settingsSection: SettingsSection {
        switch self {
        case .security: .security
        case .localData: .localData
        case .terminal: .terminal
        case .settings, .snippets, .audit: .general
        }
    }
}

enum SettingsSection: String, CaseIterable, Hashable, Identifiable {
    case general
    case security
    case localData
    case terminal

    var id: String { rawValue }

    var copyKey: String {
        switch self {
        case .general: "settings.section.general"
        case .security: "settings.section.security"
        case .localData: "settings.section.localData"
        case .terminal: "settings.section.terminal"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .security: "checkmark.shield"
        case .localData: "externaldrive"
        case .terminal: "apple.terminal"
        }
    }
}

struct SnippetLibraryFilter: Equatable {
    var query = ""
    var risk: CommandRiskLevel?
    var environment: HostEnvironment?

    func apply(to snippets: [CommandSnippet]) -> [CommandSnippet] {
        snippets.filter { snippet in
            let environmentMatches = environment.map {
                snippet.allowedEnvironments.contains($0)
            } ?? true
            return matchesQuery(snippet)
                && (risk == nil || snippet.riskLevel == risk)
                && environmentMatches
        }
    }

    private func matchesQuery(_ snippet: CommandSnippet) -> Bool {
        guard !query.isEmpty else { return true }
        return [snippet.name, snippet.summary, snippet.commandTemplate]
            .joined(separator: " ")
            .localizedCaseInsensitiveContains(query)
    }
}

struct AuditLogFilter: Equatable {
    var hostID: UUID?
    var query = ""
    var kind: AuditKind?
    var outcome: AuditOutcome?

    func apply(to records: [AuditRecord]) -> [AuditRecord] {
        records.filter { record in
            (hostID == nil || record.hostID == hostID)
                && (kind == nil || record.kind == kind)
                && (outcome == nil || record.outcome == outcome)
                && matchesQuery(record)
        }
    }

    private func matchesQuery(_ record: AuditRecord) -> Bool {
        guard !query.isEmpty else { return true }
        return [record.kind.rawValue, record.outcome.rawValue, record.summary]
            .joined(separator: " ")
            .localizedCaseInsensitiveContains(query)
    }
}

extension CommandRiskLevel {
    var capsuleStatusKind: CapsuleStatusKind {
        switch self {
        case .low: .healthy
        case .medium: .warning
        case .high: .danger
        }
    }
}

extension AuditOutcome {
    var capsuleStatusKind: CapsuleStatusKind {
        switch self {
        case .success: .healthy
        case .failure: .danger
        case .cancelled: .neutral
        case .blocked: .warning
        }
    }
}

enum ToolsUIFixture {
    @MainActor
    static func applyIfEnabled(
        to model: AppModel,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws {
        guard environment["CAPSULE_TOOLS_UI_FIXTURE"] == "1" else { return }
        let state = ToolsUIFixtureState(
            environmentValue: environment["CAPSULE_TOOLS_UI_STATE"]
        )
        model.document = try document()
        model.destination = state.destination
        model.selectedHostID = model.document.hosts.first?.id
        model.vaultState = .unlocked
        model.isReady = true
    }

    static func document() throws -> MetadataDocument {
        let sampledAt = Date(timeIntervalSinceReferenceDate: 804_384_000)
        let hostID = UUID(uuidString: "70015000-0000-4000-8000-000000000001")!
        let deployCredentialID = UUID(
            uuidString: "70015000-0000-4000-8000-000000000002"
        )!
        let readCredentialID = UUID(
            uuidString: "70015000-0000-4000-8000-000000000003"
        )!
        let host = Host(
            id: hostID,
            name: "prod-web-01",
            hostname: "10.24.8.11",
            username: "ops",
            credentialReferenceID: deployCredentialID,
            group: "Production",
            tags: ["edge", "web"],
            environment: .production,
            defaultRemotePath: "/srv/www",
            createdAt: sampledAt.addingTimeInterval(-2_592_000),
            updatedAt: sampledAt.addingTimeInterval(-86_400)
        )
        return MetadataDocument(
            hosts: [host],
            credentialReferences: [
                CredentialReference(
                    id: deployCredentialID,
                    kind: .privateKeyWithPassphrase,
                    vaultEntryID: deployCredentialID,
                    displayName: "Production deploy key",
                    lastUsedAt: sampledAt.addingTimeInterval(-900)
                ),
                CredentialReference(
                    id: readCredentialID,
                    kind: .privateKey,
                    vaultEntryID: readCredentialID,
                    displayName: "Read-only diagnostics key",
                    lastUsedAt: sampledAt.addingTimeInterval(-7_200)
                )
            ],
            knownHosts: [
                KnownHostRecord(
                    hostID: hostID,
                    algorithm: "ssh-ed25519",
                    openSSHKey: "AAAAC3NzaC1lZDI1NTE5AAAAICapsuleToolsFixture",
                    fingerprint: "SHA256:CapsuleToolsFixture",
                    acceptedAt: sampledAt.addingTimeInterval(-2_592_000)
                )
            ],
            snapshots: [
                HostSnapshot(
                    hostID: hostID,
                    sampledAt: sampledAt.addingTimeInterval(-30),
                    latencyMilliseconds: 42,
                    cpuPercent: 38,
                    memoryPercent: 64,
                    diskPercent: 51,
                    uptimeSeconds: 1_594_800
                )
            ],
            auditRecords: auditRecords(hostID: hostID, sampledAt: sampledAt),
            commandSnippets: try commandSnippets(sampledAt: sampledAt),
            settings: AppSettings(probeTimeoutSeconds: 12)
        )
    }

    private static func commandSnippets(sampledAt: Date) throws -> [CommandSnippet] {
        try [
            CommandSnippet(
                id: UUID(uuidString: "70015000-0000-4000-8000-000000000011")!,
                name: "Service status",
                summary: "Inspect one systemd service without changing state.",
                commandTemplate: "systemctl status {{service}} --no-pager",
                variables: [
                    CommandSnippetVariable(
                        key: "service",
                        label: "Service",
                        kind: .text,
                        required: true
                    )
                ],
                riskLevel: .low,
                allowedEnvironments: [.production, .staging, .development],
                createdAt: sampledAt.addingTimeInterval(-1_209_600),
                updatedAt: sampledAt.addingTimeInterval(-86_400)
            ),
            CommandSnippet(
                id: UUID(uuidString: "70015000-0000-4000-8000-000000000012")!,
                name: "Compose image pull",
                summary: "Pull declared images for a reviewed Compose project.",
                commandTemplate: "docker compose -f {{file}} pull",
                variables: [
                    CommandSnippetVariable(
                        key: "file",
                        label: "Compose file",
                        kind: .text,
                        required: true,
                        defaultValue: "/srv/www/compose.yml"
                    )
                ],
                riskLevel: .medium,
                allowedEnvironments: [.production, .staging],
                createdAt: sampledAt.addingTimeInterval(-864_000),
                updatedAt: sampledAt.addingTimeInterval(-43_200)
            ),
            CommandSnippet(
                id: UUID(uuidString: "70015000-0000-4000-8000-000000000013")!,
                name: "Release service",
                summary: "Run a reviewed release with an execution-only token.",
                commandTemplate: "deployctl release {{service}} --token {{token}}",
                variables: [
                    CommandSnippetVariable(
                        key: "service",
                        label: "Service",
                        kind: .choice,
                        required: true,
                        options: ["api", "worker", "web"]
                    ),
                    CommandSnippetVariable(
                        key: "token",
                        label: "Release token",
                        kind: .secret,
                        required: true
                    )
                ],
                riskLevel: .high,
                allowedEnvironments: [.production],
                createdAt: sampledAt.addingTimeInterval(-604_800),
                updatedAt: sampledAt.addingTimeInterval(-3_600)
            )
        ]
    }

    private static func auditRecords(hostID: UUID, sampledAt: Date) -> [AuditRecord] {
        [
            AuditRecord(
                id: UUID(uuidString: "70015000-0000-4000-8000-000000000021")!,
                kind: .remoteCommandSucceeded,
                hostID: hostID,
                occurredAt: sampledAt.addingTimeInterval(-120),
                outcome: .success,
                summary: "Remote command completed",
                details: ["durationMilliseconds": "842"]
            ),
            AuditRecord(
                id: UUID(uuidString: "70015000-0000-4000-8000-000000000022")!,
                kind: .knownHostAccepted,
                hostID: hostID,
                occurredAt: sampledAt.addingTimeInterval(-3_600),
                outcome: .success,
                summary: "Host identity accepted"
            ),
            AuditRecord(
                id: UUID(uuidString: "70015000-0000-4000-8000-000000000023")!,
                kind: .remoteDockerMutationBlocked,
                hostID: hostID,
                occurredAt: sampledAt.addingTimeInterval(-7_200),
                outcome: .blocked,
                summary: "Docker mutation blocked by drift check"
            ),
            AuditRecord(
                id: UUID(uuidString: "70015000-0000-4000-8000-000000000024")!,
                kind: .probeFailed,
                hostID: hostID,
                occurredAt: sampledAt.addingTimeInterval(-86_400),
                outcome: .failure,
                summary: "Host probe failed at transport stage",
                details: ["stage": "transport"]
            ),
            AuditRecord(
                id: UUID(uuidString: "70015000-0000-4000-8000-000000000025")!,
                kind: .vaultUnlocked,
                occurredAt: sampledAt.addingTimeInterval(-172_800),
                outcome: .success,
                summary: "Vault unlocked"
            )
        ]
    }
}
