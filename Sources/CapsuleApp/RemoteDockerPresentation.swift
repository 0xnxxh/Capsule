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

enum RemoteDockerResourcePresentation {
    static func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0) } ?? "—"
    }

    static func stateLabel(_ value: String, locale: Locale) -> String {
        let key: String
        switch value.lowercased() {
        case "running": key = "docker.resource.running"
        case "restarting": key = "docker.resource.restarting"
        case "exited", "stopped": key = "docker.resource.stopped"
        default: return value
        }
        return CapsuleCopy.localized(key, locale: locale)
    }

    static func composeStatusKind(_ value: String) -> CapsuleStatusKind {
        let normalized = value.lowercased()
        if normalized.contains("running") && !normalized.contains("partial") {
            return .healthy
        }
        if normalized.contains("partial") || normalized.contains("degraded") {
            return .warning
        }
        return .neutral
    }
}
