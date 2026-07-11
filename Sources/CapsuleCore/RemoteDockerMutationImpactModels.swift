import Foundation

public enum RemoteDockerMutationRisk: String, Equatable, Sendable {
    case standard
    case elevated
}

public enum RemoteDockerMutationImpactKind: String, Equatable, Sendable {
    case container
    case image
    case composeProject
    case service
    case network
    case volume
}

public struct RemoteDockerMutationImpactObject: Equatable, Sendable {
    public let kind: RemoteDockerMutationImpactKind
    public let id: String
    public let name: String
    public let state: String

    public init(
        kind: RemoteDockerMutationImpactKind,
        id: String,
        name: String,
        state: String
    ) {
        self.kind = kind
        self.id = id
        self.name = name
        self.state = state
    }
}

public struct RemoteDockerMutationImpact: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let risk: RemoteDockerMutationRisk
    public let targets: [RemoteDockerMutationImpactObject]
    public let dependencies: [RemoteDockerMutationImpactObject]
    public let affectedCount: Int
    public let inUse: Bool
    public let force: Bool
    public let removeVolumes: Bool
    public let removeOrphans: Bool
    public let forceRecreate: Bool
    public let irreversible: Bool
    public let dataLossRisk: Bool
    public let reclaimableBytes: Int64?
    public let recoveryGuidance: String
    public let projects: [String]
    public let services: [String]
    public let containers: [String]
    public let networks: [String]
    public let volumes: [String]

    public init(
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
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
        reclaimableBytes: Int64? = nil,
        recoveryGuidance: String,
        projects: [String] = [],
        services: [String] = [],
        containers: [String] = [],
        networks: [String] = [],
        volumes: [String] = []
    ) {
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.risk = risk
        self.targets = targets.sorted(by: Self.sort)
        self.dependencies = dependencies.sorted(by: Self.sort)
        affectedCount = targets.count
        self.inUse = inUse
        self.force = force
        self.removeVolumes = removeVolumes
        self.removeOrphans = removeOrphans
        self.forceRecreate = forceRecreate
        self.irreversible = irreversible
        self.dataLossRisk = dataLossRisk
        self.reclaimableBytes = reclaimableBytes
        self.recoveryGuidance = recoveryGuidance
        self.projects = projects.sorted()
        self.services = services.sorted()
        self.containers = containers.sorted()
        self.networks = networks.sorted()
        self.volumes = volumes.sorted()
    }

    public func replacing(
        targets: [RemoteDockerMutationImpactObject]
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
            removeVolumes: removeVolumes,
            removeOrphans: removeOrphans,
            forceRecreate: forceRecreate,
            irreversible: irreversible,
            dataLossRisk: dataLossRisk,
            reclaimableBytes: reclaimableBytes,
            recoveryGuidance: recoveryGuidance,
            projects: projects,
            services: services,
            containers: containers,
            networks: networks,
            volumes: volumes
        )
    }

    private static func sort(
        _ lhs: RemoteDockerMutationImpactObject,
        _ rhs: RemoteDockerMutationImpactObject
    ) -> Bool {
        (lhs.kind.rawValue, lhs.id, lhs.name, lhs.state)
            < (rhs.kind.rawValue, rhs.id, rhs.name, rhs.state)
    }
}

public struct RemoteDockerMutationBinding: Equatable, Sendable {
    public let request: RemoteDockerMutationRequest
    public let impact: RemoteDockerMutationImpact

    public init(
        request: RemoteDockerMutationRequest,
        impact: RemoteDockerMutationImpact
    ) {
        self.request = request
        self.impact = impact
    }
}

public struct RemoteDockerMutationPlan: Equatable, Sendable {
    public let id: UUID
    public let request: RemoteDockerMutationRequest
    public let impact: RemoteDockerMutationImpact
    public let binding: RemoteDockerMutationBinding

    public init(
        id: UUID = UUID(),
        request: RemoteDockerMutationRequest,
        impact: RemoteDockerMutationImpact
    ) {
        self.id = id
        self.request = request
        self.impact = impact
        binding = RemoteDockerMutationBinding(request: request, impact: impact)
    }
}

public struct RemoteDockerMutationConfirmation: Equatable, Sendable {
    public let planID: UUID
    public let requestID: UUID
    public let binding: RemoteDockerMutationBinding
    public let previewConfirmed: Bool
    public let elevatedConfirmed: Bool

    public init(
        plan: RemoteDockerMutationPlan,
        previewConfirmed: Bool,
        elevatedConfirmed: Bool
    ) {
        planID = plan.id
        requestID = plan.request.id
        binding = plan.binding
        self.previewConfirmed = previewConfirmed
        self.elevatedConfirmed = elevatedConfirmed
    }

    public static func validate(
        plan: RemoteDockerMutationPlan,
        confirmation: Self
    ) throws {
        guard confirmation.planID == plan.id,
              confirmation.requestID == plan.request.id,
              confirmation.binding == plan.binding else {
            throw RemoteDockerFailure.confirmationMismatch
        }
        guard confirmation.previewConfirmed,
              plan.impact.risk != .elevated
                || confirmation.elevatedConfirmed else {
            throw RemoteDockerFailure.confirmationRequired
        }
    }
}
