import Foundation

public enum LocalRuntimeDiagnosticSection: String, CaseIterable, Equatable, Sendable {
    case runtimeSummary
    case historySummary
    case privacyManifest
}

public enum LocalRuntimeDiagnosticExcludedCategory: String, CaseIterable, Equatable, Sendable {
    case host
    case ipAddress
    case username
    case path
    case secret
    case rawCommand
    case rawOutput
    case inspectPayload
}

public struct LocalRuntimeDiagnosticsPreview: Equatable, Sendable {
    public let formatVersion: Int
    public let sections: Set<LocalRuntimeDiagnosticSection>
    public let excludedCategories: Set<LocalRuntimeDiagnosticExcludedCategory>
}

public struct LocalRuntimeDiagnostics: Sendable {
    public init() {}

    public static func preview() -> LocalRuntimeDiagnosticsPreview {
        .init(
            formatVersion: 1,
            sections: Set(LocalRuntimeDiagnosticSection.allCases),
            excludedCategories: Set(LocalRuntimeDiagnosticExcludedCategory.allCases)
        )
    }

    public func data(
        dashboard: LocalRuntimeDashboard,
        history: [LocalRuntimeHistoryEntry],
        generatedAt: Date = Date()
    ) throws -> Data {
        try history.forEach(LocalRuntimeHistoryEntry.validate)
        return try JSONEncoder.capsule.encode(
            DiagnosticsEnvelope(
                formatVersion: 1,
                generatedAt: generatedAt,
                privacy: "default-redaction-applied",
                runtime: .init(dashboard),
                history: history.map(HistorySummary.init)
            )
        )
    }

    public func export(
        dashboard: LocalRuntimeDashboard,
        history: [LocalRuntimeHistoryEntry],
        to destination: URL,
        generatedAt: Date = Date()
    ) throws {
        guard destination.isFileURL, destination.path.hasPrefix("/") else {
            throw CapsuleError.storageWriteFailed
        }
        let payload = try data(
            dashboard: dashboard,
            history: history,
            generatedAt: generatedAt
        )
        try AtomicFileWriter.write(payload, to: destination)
    }
}

private struct DiagnosticsEnvelope: Codable {
    let formatVersion: Int
    let generatedAt: Date
    let privacy: String
    let runtime: RuntimeSummary
    let history: [HistorySummary]
}

private struct RuntimeSummary: Codable {
    let sampledAt: Date
    let cliVersion: String
    let capabilitySchemaVersion: Int
    let service: String
    let containers: DomainSummary
    let images: DomainSummary
    let volumes: DomainSummary
    let networks: DomainSummary
    let registries: DomainSummary

    init(_ dashboard: LocalRuntimeDashboard) {
        sampledAt = dashboard.sampledAt
        cliVersion = dashboard.cliVersion
        capabilitySchemaVersion = dashboard.capabilitySchemaVersion
        service = dashboard.service.rawValue
        containers = .init(dashboard.containers)
        images = .init(dashboard.images)
        volumes = .init(dashboard.volumes)
        networks = .init(dashboard.networks)
        registries = .init(dashboard.registries)
    }
}

private struct DomainSummary: Codable {
    let availability: String
    let currentCount: Int
    let lastKnownCount: Int
    let issueCount: Int
    let sampledAt: Date?
    let attemptedAt: Date

    init(_ domain: LocalRuntimeDashboardDomain) {
        availability = Self.label(domain.availability)
        currentCount = domain.currentCount
        lastKnownCount = domain.lastKnownCount
        issueCount = domain.issueCount
        sampledAt = domain.sampledAt
        attemptedAt = domain.attemptedAt
    }

    private static func label(_ value: LocalRuntimeResourceAvailability) -> String {
        switch value {
        case .available: "available"
        case .partial: "partial"
        case .unavailable: "unavailable"
        case .stale: "stale"
        case .lastKnown: "lastKnown"
        case .unknown: "unknown"
        }
    }
}

private struct HistorySummary: Codable {
    let action: String
    let targetKind: String
    let occurredAt: Date
    let outcome: String

    init(_ entry: LocalRuntimeHistoryEntry) {
        action = entry.action.rawValue
        targetKind = entry.target.kind.rawValue
        occurredAt = entry.occurredAt
        outcome = entry.outcome.rawValue
    }
}
