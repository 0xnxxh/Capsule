import Foundation

public actor AppleContainerSystemTruthReader: LocalRuntimeSystemTruthReading {
    private let discovery: AppleContainerCoordinator
    private let resources: AppleContainerResourceCoordinator

    public init(
        discovery: AppleContainerCoordinator = AppleContainerCoordinator(),
        resources: AppleContainerResourceCoordinator = AppleContainerResourceCoordinator()
    ) {
        self.discovery = discovery
        self.resources = resources
    }

    public func capture(sampledAt: Date) async throws -> LocalRuntimeSystemTruth {
        let snapshot = await discovery.discover(sampledAt: sampledAt)
        let binding = try snapshot.resourceBinding()
        let inventory = await resources.refresh(
            binding: binding,
            sampledAt: sampledAt,
            timeoutSeconds: 30
        )
        guard inventory.binding == binding else {
            throw LocalRuntimeActionFailure.requestMismatch
        }
        return LocalRuntimeSystemTruth(
            binding: binding,
            sampledAt: sampledAt,
            inventory: inventory
        )
    }
}
