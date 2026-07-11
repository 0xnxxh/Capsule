import Foundation

public enum RemoteDockerMutationImpactCalculator {
    public static func calculate(
        request: RemoteDockerMutationRequest,
        snapshot: RemoteDockerSnapshot,
        containerInspects: [RemoteDockerInspect],
        composeConfigs: [RemoteDockerComposeConfigSummary]
    ) throws -> RemoteDockerMutationImpact {
        try validate(request, snapshot, containerInspects, composeConfigs)
        switch request.action {
        case .containerStart(let identity):
            return containerImpact(identity, snapshot, risk: .standard)
        case .containerStop(let identity, _),
             .containerRestart(let identity, _):
            return containerImpact(identity, snapshot, risk: .standard)
        case .containerKill(let identity, _):
            return containerImpact(
                identity,
                snapshot,
                risk: .elevated,
                irreversible: true
            )
        case .containerRemove(let identity, let force, let removeVolumes):
            return try containerRemoveImpact(
                identity,
                snapshot,
                inspects: containerInspects,
                force: force,
                removeVolumes: removeVolumes
            )
        case .containerExec(let identity, _, _):
            return containerImpact(identity, snapshot, risk: .standard)
        case .imagePull(let reference):
            let present = snapshot.images.contains {
                $0.identity.reference == reference
            }
            return base(
                request,
                risk: .standard,
                targets: [
                    object(
                        .image,
                        reference,
                        reference,
                        present ? "present" : "not_present"
                    )
                ],
                recovery: "Remove the pulled image if it is no longer needed."
            )
        case .imageTag(let identity, let target):
            return base(
                request,
                risk: .standard,
                targets: [object(.image, identity.id, target, "tag")],
                recovery: "Remove the new tag to restore the prior reference set."
            )
        case .imageRemove(let identity, let force, _):
            return try imageRemoveImpact(
                identity,
                request,
                snapshot,
                inspects: containerInspects,
                force: force
            )
        case .imagePrune(let allUnused):
            return try imagePruneImpact(
                request,
                snapshot,
                containerInspects,
                allUnused: allUnused
            )
        case .composeDown(let project, let removeVolumes, let removeOrphans):
            return try composeDownImpact(
                project,
                request,
                snapshot,
                composeConfigs,
                removeVolumes,
                removeOrphans
            )
        case .composeUp(
            let project,
            let services,
            let forceRecreate,
            let removeOrphans
        ):
            return try composeImpact(
                project,
                services,
                request,
                snapshot,
                composeConfigs,
                risk: forceRecreate ? .elevated : .standard,
                forceRecreate: forceRecreate,
                removeOrphans: removeOrphans
            )
        case .composePull(let project, let services),
             .composeStart(let project, let services),
             .composeStop(let project, let services, _),
             .composeRestart(let project, let services, _),
             .composeLogs(let project, let services, _):
            return try composeImpact(
                project,
                services,
                request,
                snapshot,
                composeConfigs,
                risk: .standard
            )
        }
    }

    private static func validate(
        _ request: RemoteDockerMutationRequest,
        _ snapshot: RemoteDockerSnapshot,
        _ inspects: [RemoteDockerInspect],
        _ configs: [RemoteDockerComposeConfigSummary]
    ) throws {
        guard snapshot.hostID == request.hostID,
              snapshot.sampledAt == request.baselineSampledAt,
              snapshot.capabilityVersion == request.capabilityVersion else {
            throw RemoteDockerFailure.requestStale
        }
        guard inspects.allSatisfy({
            $0.hostID == snapshot.hostID
                && $0.sampledAt == snapshot.sampledAt
                && $0.capabilityVersion == snapshot.capabilityVersion
        }), configs.allSatisfy({
            $0.hostID == snapshot.hostID
                && $0.sampledAt == snapshot.sampledAt
                && $0.capabilityVersion == snapshot.capabilityVersion
        }) else {
            throw RemoteDockerFailure.requestStale
        }
    }

    private static func containerImpact(
        _ identity: RemoteDockerContainerIdentity,
        _ snapshot: RemoteDockerSnapshot,
        risk: RemoteDockerMutationRisk,
        irreversible: Bool = false
    ) -> RemoteDockerMutationImpact {
        let container = snapshot.containers.first { $0.id == identity.id }
        return base(
            identity.hostID,
            identity.sampledAt,
            identity.capabilityVersion,
            risk: risk,
            targets: container.map { [containerObject($0)] } ?? [],
            irreversible: irreversible,
            recovery: "Refresh current state and start or recreate the container if needed."
        )
    }

    private static func containerRemoveImpact(
        _ identity: RemoteDockerContainerIdentity,
        _ snapshot: RemoteDockerSnapshot,
        inspects: [RemoteDockerInspect],
        force: Bool,
        removeVolumes: Bool
    ) throws -> RemoteDockerMutationImpact {
        guard let container = snapshot.containers.first(where: {
            $0.id == identity.id
        }), let inspect = inspects.first(where: { $0.id == identity.id }) else {
            throw RemoteDockerFailure.impactUnavailable
        }
        var dependencies: [RemoteDockerMutationImpactObject] = []
        if !inspect.imageID.isEmpty {
            dependencies.append(object(.image, inspect.imageID, inspect.image, "in_use"))
        }
        if let project = container.composeProject {
            dependencies.append(object(.composeProject, project, project, "member"))
        }
        dependencies += inspect.mounts.filter { $0.type == "volume" }.map {
            object(.volume, $0.source, $0.source, $0.readWrite ? "read_write" : "read_only")
        }
        return base(
            identity.hostID,
            identity.sampledAt,
            identity.capabilityVersion,
            risk: .elevated,
            targets: [containerObject(container)],
            dependencies: dependencies,
            inUse: container.state == "running",
            force: force,
            removeVolumes: removeVolumes,
            irreversible: true,
            dataLossRisk: removeVolumes && !inspect.mounts.isEmpty,
            recovery: "Recreate the container from its image and configuration; removed anonymous volume data may be unrecoverable."
        )
    }

    private static func imageRemoveImpact(
        _ identity: RemoteDockerImageIdentity,
        _ request: RemoteDockerMutationRequest,
        _ snapshot: RemoteDockerSnapshot,
        inspects: [RemoteDockerInspect],
        force: Bool
    ) throws -> RemoteDockerMutationImpact {
        guard let image = snapshot.images.first(where: {
            $0.id == identity.id
                && $0.identity.reference == identity.reference
        }) else {
            throw RemoteDockerFailure.impactUnavailable
        }
        try requireExactInspects(snapshot, inspects)
        let containers = snapshot.containers.filter { container in
            inspects.contains {
                $0.id == container.id && $0.imageID == identity.id
            }
        }
        return base(
            request,
            risk: .elevated,
            targets: [imageObject(image)],
            dependencies: containers.map(containerObject),
            inUse: !containers.isEmpty,
            force: force,
            irreversible: true,
            recovery: "Pull or rebuild the image again; local-only image layers may be unrecoverable."
        )
    }

    private static func imagePruneImpact(
        _ request: RemoteDockerMutationRequest,
        _ snapshot: RemoteDockerSnapshot,
        _ inspects: [RemoteDockerInspect],
        allUnused: Bool
    ) throws -> RemoteDockerMutationImpact {
        try requireExactInspects(snapshot, inspects)
        let used = Set(inspects.map(\.imageID))
        let targets = snapshot.images.filter {
            !used.contains($0.id)
                && (allUnused || ($0.repository == "<none>" && $0.tag == "<none>"))
        }
        return base(
            request,
            risk: .elevated,
            targets: targets.map(imageObject),
            irreversible: true,
            recovery: "Pull or rebuild pruned images again."
        )
    }

    private static func composeImpact(
        _ project: RemoteDockerComposeProjectIdentity,
        _ services: [String],
        _ request: RemoteDockerMutationRequest,
        _ snapshot: RemoteDockerSnapshot,
        _ configs: [RemoteDockerComposeConfigSummary],
        risk: RemoteDockerMutationRisk,
        forceRecreate: Bool = false,
        removeOrphans: Bool = false
    ) throws -> RemoteDockerMutationImpact {
        guard let config = configs.first(where: {
            $0.projectName == project.name
        }) else { throw RemoteDockerFailure.impactUnavailable }
        let selectedServices = services.isEmpty ? config.services : services
        guard Set(selectedServices).isSubset(of: Set(config.services)) else {
            throw RemoteDockerFailure.impactUnavailable
        }
        let containers = snapshot.composeContainers.filter {
            $0.composeProject == project.name
                && selectedServices.contains($0.composeService ?? "")
        }
        return base(
            request,
            risk: risk,
            targets: containers.map(containerObject),
            removeOrphans: removeOrphans,
            forceRecreate: forceRecreate,
            irreversible: forceRecreate,
            recovery: "Re-run Compose with the prior project configuration."
        ).withCompose(
            project: project.name,
            services: selectedServices,
            containers: containers.map(\.id),
            networks: config.networks,
            volumes: config.volumes
        )
    }

    private static func composeDownImpact(
        _ project: RemoteDockerComposeProjectIdentity,
        _ request: RemoteDockerMutationRequest,
        _ snapshot: RemoteDockerSnapshot,
        _ configs: [RemoteDockerComposeConfigSummary],
        _ removeVolumes: Bool,
        _ removeOrphans: Bool
    ) throws -> RemoteDockerMutationImpact {
        let impact = try composeImpact(
            project,
            [],
            request,
            snapshot,
            configs,
            risk: .elevated,
            removeOrphans: removeOrphans
        )
        return impact.withDestructiveCompose(
            removeVolumes: removeVolumes,
            dataLossRisk: removeVolumes && !impact.volumes.isEmpty
        )
    }

    private static func base(
        _ request: RemoteDockerMutationRequest,
        risk: RemoteDockerMutationRisk,
        targets: [RemoteDockerMutationImpactObject],
        dependencies: [RemoteDockerMutationImpactObject] = [],
        inUse: Bool = false,
        force: Bool = false,
        removeVolumes: Bool = false,
        removeOrphans: Bool = false,
        forceRecreate: Bool = false,
        irreversible: Bool = false,
        dataLossRisk: Bool = false,
        recovery: String
    ) -> RemoteDockerMutationImpact {
        base(
            request.hostID,
            request.baselineSampledAt,
            request.capabilityVersion,
            risk: risk,
            targets: targets,
            dependencies: dependencies,
            inUse: inUse,
            force: force,
            removeVolumes: removeVolumes,
            removeOrphans: removeOrphans,
            forceRecreate: forceRecreate,
            irreversible: irreversible,
            dataLossRisk: dataLossRisk,
            recovery: recovery
        )
    }

    private static func base(
        _ hostID: UUID,
        _ sampledAt: Date,
        _ capability: RemoteDockerCapabilityVersion,
        risk: RemoteDockerMutationRisk,
        targets: [RemoteDockerMutationImpactObject],
        dependencies: [RemoteDockerMutationImpactObject] = [],
        inUse: Bool = false,
        force: Bool = false,
        removeVolumes: Bool = false,
        removeOrphans: Bool = false,
        forceRecreate: Bool = false,
        irreversible: Bool = false,
        dataLossRisk: Bool = false,
        recovery: String
    ) -> RemoteDockerMutationImpact {
        RemoteDockerMutationImpact(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            risk: risk,
            targets: targets,
            dependencies: dependencies,
            inUse: inUse,
            force: force,
            removeVolumes: removeVolumes,
            removeOrphans: removeOrphans,
            forceRecreate: forceRecreate,
            irreversible: irreversible,
            dataLossRisk: dataLossRisk,
            recoveryGuidance: recovery
        )
    }

    private static func object(
        _ kind: RemoteDockerMutationImpactKind,
        _ id: String,
        _ name: String,
        _ state: String
    ) -> RemoteDockerMutationImpactObject {
        RemoteDockerMutationImpactObject(
            kind: kind,
            id: id,
            name: name,
            state: state
        )
    }

    private static func containerObject(
        _ container: RemoteDockerContainer
    ) -> RemoteDockerMutationImpactObject {
        object(.container, container.id, container.name, container.state)
    }

    private static func imageObject(
        _ image: RemoteDockerImage
    ) -> RemoteDockerMutationImpactObject {
        object(.image, image.id, image.identity.reference, "available")
    }

    private static func requireExactInspects(
        _ snapshot: RemoteDockerSnapshot,
        _ inspects: [RemoteDockerInspect]
    ) throws {
        let expected = Set(snapshot.containers.map(\.id))
        let actual = Set(inspects.map(\.id))
        guard expected == actual, inspects.count == expected.count else {
            throw RemoteDockerFailure.impactUnavailable
        }
    }
}

private extension RemoteDockerMutationImpact {
    func withCompose(
        project: String,
        services: [String],
        containers: [String],
        networks: [String],
        volumes: [String]
    ) -> Self {
        copying(
            projects: [project],
            services: services,
            containers: containers,
            networks: networks,
            volumes: volumes
        )
    }

    func withDestructiveCompose(
        removeVolumes: Bool,
        dataLossRisk: Bool
    ) -> Self {
        copying(
            removeVolumes: removeVolumes,
            irreversible: true,
            dataLossRisk: dataLossRisk
        )
    }

    private func copying(
        removeVolumes: Bool? = nil,
        irreversible: Bool? = nil,
        dataLossRisk: Bool? = nil,
        projects: [String]? = nil,
        services: [String]? = nil,
        containers: [String]? = nil,
        networks: [String]? = nil,
        volumes: [String]? = nil
    ) -> Self {
        Self(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: capabilityVersion,
            risk: risk,
            targets: targets,
            dependencies: dependencies,
            inUse: inUse,
            force: force,
            removeVolumes: removeVolumes ?? self.removeVolumes,
            removeOrphans: removeOrphans,
            forceRecreate: forceRecreate,
            irreversible: irreversible ?? self.irreversible,
            dataLossRisk: dataLossRisk ?? self.dataLossRisk,
            reclaimableBytes: reclaimableBytes,
            recoveryGuidance: recoveryGuidance,
            projects: projects ?? self.projects,
            services: services ?? self.services,
            containers: containers ?? self.containers,
            networks: networks ?? self.networks,
            volumes: volumes ?? self.volumes
        )
    }
}
