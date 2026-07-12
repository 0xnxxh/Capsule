import Foundation

extension LocalRuntimeActionCoordinator {
    func rebind(
        _ action: LocalContainerAction,
        to inventory: LocalRuntimeResourceInventory
    ) throws -> LocalContainerAction {
        switch action {
        case .containerRun(let options):
            return try rebindRun(options, inventory: inventory)
        case .containerStart(let identity):
            return .containerStart(
                try containerIdentity(identity.id, inventory: inventory)
            )
        case .containerStop(let identity, let timeout):
            return .containerStop(
                try containerIdentity(identity.id, inventory: inventory),
                timeoutSeconds: timeout
            )
        case .containerKill(let identity):
            return .containerKill(
                try containerIdentity(identity.id, inventory: inventory)
            )
        case .containerDelete(let identity, let force):
            return .containerDelete(
                try containerIdentity(identity.id, inventory: inventory),
                force: force
            )
        }
    }

    func impact(
        request: LocalRuntimeActionRequest,
        inventory: LocalRuntimeResourceInventory,
        sampledAt: Date
    ) async throws -> LocalRuntimeActionImpact {
        let context = ImpactContext(
            request: request,
            inventory: inventory,
            sampledAt: sampledAt
        )
        switch request.action {
        case .containerRun(let options):
            return runImpact(options, context: context)
        case .containerStart(let identity):
            return try await containerImpact(
                identity,
                context: context,
                policy: .start
            )
        case .containerStop(let identity, _):
            return try await containerImpact(
                identity,
                context: context,
                policy: .stop
            )
        case .containerKill(let identity):
            return try await containerImpact(
                identity,
                context: context,
                policy: .kill
            )
        case .containerDelete(let identity, let force):
            return try await containerImpact(
                identity,
                context: context,
                policy: .delete(force: force)
            )
        }
    }

    private func rebindRun(
        _ options: LocalContainerRunOptions,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalContainerAction {
        let images = try available(inventory.images)
        let containers = try available(inventory.containers)
        guard !containers.contains(where: { $0.id == options.id }),
              let image = images.first(where: {
                  $0.reference == options.image.reference
                      && $0.digest == options.image.digest
              }),
              let sampledAt = inventory.images.provenance?.sampledAt else {
            throw LocalRuntimeActionFailure.requestStale
        }
        return .containerRun(
            try LocalContainerRunOptions(
                id: options.id,
                image: LocalImageIdentity(
                    binding: inventory.binding,
                    sampledAt: sampledAt,
                    reference: image.reference,
                    digest: image.digest
                ),
                initArguments: options.initArguments
            )
        )
    }

    private func containerIdentity(
        _ id: LocalContainerResourceID,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalContainerIdentity {
        guard try available(inventory.containers).contains(where: { $0.id == id }),
              let sampledAt = inventory.containers.provenance?.sampledAt else {
            throw LocalRuntimeActionFailure.requestStale
        }
        return try LocalContainerIdentity(
            binding: inventory.binding,
            sampledAt: sampledAt,
            id: id
        )
    }

    private func available<Value>(
        _ snapshot: LocalRuntimeResourceSnapshot<Value>
    ) throws -> [Value] {
        guard snapshot.availability == .available else {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
        return snapshot.values
    }

    private func runImpact(
        _ options: LocalContainerRunOptions,
        context: ImpactContext
    ) -> LocalRuntimeActionImpact {
        LocalRuntimeActionImpact(
            binding: context.inventory.binding,
            sampledAt: context.sampledAt,
            risk: .standard,
            targets: [
                .init(kind: .container, id: options.id.rawValue, state: "absent")
            ],
            dependencies: [
                .init(
                    kind: .image,
                    id: options.image.reference.rawValue,
                    state: options.image.digest
                )
            ],
            running: false,
            inUse: false,
            force: false,
            irreversible: false,
            dataLossRisk: false,
            recoveryGuidance: "Delete the created container if it is no longer needed."
        )
    }

    private func containerImpact(
        _ identity: LocalContainerIdentity,
        context: ImpactContext,
        policy: ContainerImpactPolicy
    ) async throws -> LocalRuntimeActionImpact {
        let containers = try available(context.inventory.containers)
        guard let summary = containers.first(where: { $0.id == identity.id }) else {
            throw LocalRuntimeActionFailure.impactUnavailable
        }
        let detail: LocalContainerDetail
        do {
            detail = try await truth.inspectContainer(
                identity,
                sampledAt: context.sampledAt,
                timeoutSeconds: context.request.timeoutSeconds
            )
        } catch {
            throw LocalRuntimeActionFailure.impactUnavailable
        }
        guard detail.summary.id == summary.id,
              detail.summary.state == summary.state,
              detail.summary.imageReference == summary.imageReference else {
            throw LocalRuntimeActionFailure.impactUnavailable
        }
        let dependencies = impactDependencies(summary: summary, detail: detail)
        let running = summary.state == .running || summary.state == .stopping
        return LocalRuntimeActionImpact(
            binding: context.inventory.binding,
            sampledAt: context.sampledAt,
            risk: policy.risk,
            targets: [
                .init(
                    kind: .container,
                    id: summary.id.rawValue,
                    state: summary.state.rawValue
                )
            ],
            dependencies: dependencies,
            running: running,
            inUse: running || !dependencies.isEmpty,
            force: policy.force,
            irreversible: policy.irreversible,
            dataLossRisk: policy.dataLossRisk,
            recoveryGuidance: policy.guidance
        )
    }

    private func impactDependencies(
        summary: LocalContainerSummary,
        detail: LocalContainerDetail
    ) -> [LocalRuntimeActionImpactObject] {
        var values: [LocalRuntimeActionImpactObject] = []
        if !summary.imageReference.isEmpty {
            values.append(
                .init(
                    kind: .image,
                    id: summary.imageReference,
                    state: "referenced"
                )
            )
        }
        values.append(contentsOf: detail.mountSources.map {
            .init(kind: .mount, id: $0, state: "attached")
        })
        values.append(contentsOf: detail.networkNames.map {
            .init(kind: .network, id: $0, state: "attached")
        })
        return values
    }
}

private struct ImpactContext {
    let request: LocalRuntimeActionRequest
    let inventory: LocalRuntimeResourceInventory
    let sampledAt: Date
}

private struct ContainerImpactPolicy {
    let risk: LocalRuntimeActionImpactRisk
    let force: Bool
    let irreversible: Bool
    let dataLossRisk: Bool
    let guidance: String

    static let start = Self(
        risk: .standard,
        force: false,
        irreversible: false,
        dataLossRisk: false,
        guidance: "Stop the container to return it to a non-running state."
    )
    static let stop = Self(
        risk: .standard,
        force: false,
        irreversible: false,
        dataLossRisk: false,
        guidance: "Start the same container to resume it."
    )
    static let kill = Self(
        risk: .elevated,
        force: true,
        irreversible: true,
        dataLossRisk: true,
        guidance: "Restart the container; in-memory state cannot be recovered."
    )

    static func delete(force: Bool) -> Self {
        Self(
            risk: .elevated,
            force: force,
            irreversible: true,
            dataLossRisk: true,
            guidance: "Recreate the container from the bound image and configuration."
        )
    }
}
