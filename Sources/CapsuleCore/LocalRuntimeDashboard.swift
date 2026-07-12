import Foundation

public struct LocalRuntimeDashboardDomain: Equatable, Sendable {
    public let availability: LocalRuntimeResourceAvailability
    public let currentCount: Int
    public let lastKnownCount: Int
    public let issueCount: Int
    public let sampledAt: Date?
    public let attemptedAt: Date

    init<Value>(_ snapshot: LocalRuntimeResourceSnapshot<Value>) {
        availability = snapshot.availability
        currentCount = snapshot.values.count
        lastKnownCount = snapshot.lastKnownValues?.count ?? 0
        issueCount = snapshot.issues.count
        sampledAt = snapshot.provenance?.sampledAt
        attemptedAt = snapshot.attemptedAt
    }
}

public struct LocalRuntimeDashboard: Equatable, Sendable {
    public let sampledAt: Date
    public let cliVersion: String
    public let capabilitySchemaVersion: Int
    public let service: AppleContainerServiceStateValue
    public let containers: LocalRuntimeDashboardDomain
    public let images: LocalRuntimeDashboardDomain
    public let volumes: LocalRuntimeDashboardDomain
    public let networks: LocalRuntimeDashboardDomain
    public let registries: LocalRuntimeDashboardDomain

    public init(inventory: LocalRuntimeResourceInventory) {
        sampledAt = inventory.attemptedAt
        cliVersion = inventory.binding.surface.version.version.description
        capabilitySchemaVersion = inventory.binding.surface.schemaVersion
        service = inventory.binding.service.state
        containers = .init(inventory.containers)
        images = .init(inventory.images)
        volumes = .init(inventory.volumes)
        networks = .init(inventory.networks)
        registries = .init(inventory.registries)
    }
}
