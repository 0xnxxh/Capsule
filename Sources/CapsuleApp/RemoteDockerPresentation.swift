import CapsuleCore
import Foundation

struct RemoteDockerPresentation: Equatable {
    enum Detail: Equatable {
        case idle
        case running(RemoteDockerReadOperation)
        case succeeded(RemoteDockerReadResult)
        case failed(RemoteDockerFailure)
    }

    enum Mutation: Equatable {
        case idle
        case preparing(RemoteDockerMutationIntent)
        case reviewing(RemoteDockerMutationPlan)
        case executing(RemoteDockerMutationPlan)
        case finished(RemoteDockerMutationPlan, RemoteDockerMutationOutcome)
        case failed(RemoteDockerFailure)
    }

    let host: CapsuleCore.Host
    var state: RemoteDockerRuntimeState
    var detail: Detail
    var mutation: Mutation
    var auditPersistenceFailed: Bool

    init(
        host: CapsuleCore.Host,
        state: RemoteDockerRuntimeState = .neverRefreshed,
        detail: Detail = .idle,
        mutation: Mutation = .idle,
        auditPersistenceFailed: Bool = false
    ) {
        self.host = host
        self.state = state
        self.detail = detail
        self.mutation = mutation
        self.auditPersistenceFailed = auditPersistenceFailed
    }

    func freshness(now: Date) -> RemoteDockerSnapshotFreshness {
        RemoteDockerSnapshotFreshness(state: state, now: now)
    }
}

enum RemoteDockerActiveRequest: Equatable {
    case refresh(RemoteDockerRefreshRequest)
    case read(RemoteDockerReadRequest)
    case mutationPreparation(RemoteDockerMutationIntent)
    case mutationExecution(RemoteDockerMutationPlan)

    var id: UUID {
        switch self {
        case .refresh(let request): request.id
        case .read(let request): request.id
        case .mutationPreparation(let intent): intent.id
        case .mutationExecution(let plan): plan.request.id
        }
    }

    var hostID: UUID {
        switch self {
        case .refresh(let request): request.host.id
        case .read(let request): request.hostID
        case .mutationPreparation(let intent): intent.host.id
        case .mutationExecution(let plan): plan.request.hostID
        }
    }
}

extension RemoteDockerFailure {
    var displayMessage: String {
        switch self {
        case .invalidRequest: "The Docker read request is invalid."
        case .hostMismatch: "The Docker resource belongs to another Host."
        case .requestMismatch: "The Docker result does not match its request."
        case .requestStale: "Refresh Docker state before opening this resource."
        case .binaryMissing: "The Docker CLI is not installed for this SSH account."
        case .daemonUnavailable: "The Docker daemon is not available."
        case .permissionDenied: "This SSH account cannot access the Docker daemon."
        case .composeUnavailable: "Docker Compose is not available."
        case .unsupportedVersion: "The Docker or Compose version is not supported."
        case .unsupportedCapability(let capability):
            "This Docker Host does not support the required \(capability.rawValue) capability."
        case .unsupportedOutput: "This Docker CLI does not support the required structured output."
        case .postActionVerificationFailed:
            "The Docker command returned, but refreshed CLI truth did not confirm the expected state."
        case .impactUnavailable:
            "Capsule could not calculate exact Docker mutation impact. Refresh and try again."
        case .confirmationRequired:
            "Confirm the exact Docker mutation impact before execution."
        case .confirmationMismatch:
            "The Docker mutation confirmation no longer matches the prepared plan."
        case .stateDrift:
            "Docker targets or dependencies changed after confirmation. Review the action again."
        case .parserFailure(let parser): "Docker \(parser.rawValue) output could not be parsed safely."
        case .ssh(let error): error.localizedDescription
        }
    }
}

extension RemoteDockerSemanticVersion {
    var displayValue: String {
        "\(major).\(minor).\(patch)" + (suffix.map { "-\($0)" } ?? "")
    }
}

extension RemoteDockerImage {
    var presentationIdentity: String {
        identity.presentationIdentity
    }
}

extension RemoteDockerImageIdentity {
    var presentationIdentity: String {
        "\(hostID.uuidString)\u{1F}\(id)\u{1F}\(reference)"
    }
}
