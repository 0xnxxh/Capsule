import Foundation

public actor AppleContainerLocalRuntimeTruthReader: LocalRuntimeTruthReading {
    private let discovery: AppleContainerCoordinator
    private let resources: AppleContainerResourceCoordinator

    public init(
        discovery: AppleContainerCoordinator = AppleContainerCoordinator(),
        resources: AppleContainerResourceCoordinator = AppleContainerResourceCoordinator()
    ) {
        self.discovery = discovery
        self.resources = resources
    }

    public func capture(
        sampledAt: Date = Date(),
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeResourceInventory {
        let snapshot = await discovery.discover(sampledAt: sampledAt)
        let binding = try snapshot.resourceBinding()
        let inventory = await resources.refresh(
            binding: binding,
            sampledAt: sampledAt,
            timeoutSeconds: timeoutSeconds
        )
        guard inventory.binding == binding else {
            throw LocalRuntimeActionFailure.requestMismatch
        }
        return inventory
    }

    public func inspectContainer(
        _ identity: LocalContainerIdentity,
        sampledAt: Date = Date(),
        timeoutSeconds: Double
    ) async throws -> LocalContainerDetail {
        try await resources.inspectContainer(
            identity,
            sampledAt: sampledAt,
            timeoutSeconds: timeoutSeconds
        )
    }

    public func inspectImage(
        _ identity: LocalImageIdentity,
        sampledAt: Date = Date(),
        timeoutSeconds: Double
    ) async throws -> LocalImageDetail {
        try await resources.inspectImage(
            identity,
            sampledAt: sampledAt,
            timeoutSeconds: timeoutSeconds
        )
    }

    public func cancelAll() async {
        await discovery.cancelAll()
        await resources.cancelAll()
    }
}
