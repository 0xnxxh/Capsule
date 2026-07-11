import CapsuleCore
import Foundation

struct RemoteDockerPresentation: Equatable {
    enum Detail: Equatable {
        case idle
        case running(RemoteDockerReadOperation)
        case succeeded(RemoteDockerReadResult)
        case failed(RemoteDockerFailure)
    }

    let host: CapsuleCore.Host
    var state: RemoteDockerRuntimeState
    var detail: Detail
    var auditPersistenceFailed: Bool

    init(
        host: CapsuleCore.Host,
        state: RemoteDockerRuntimeState = .neverRefreshed,
        detail: Detail = .idle,
        auditPersistenceFailed: Bool = false
    ) {
        self.host = host
        self.state = state
        self.detail = detail
        self.auditPersistenceFailed = auditPersistenceFailed
    }

    func freshness(now: Date) -> RemoteDockerSnapshotFreshness {
        RemoteDockerSnapshotFreshness(state: state, now: now)
    }
}

enum RemoteDockerActiveRequest: Equatable {
    case refresh(RemoteDockerRefreshRequest)
    case read(RemoteDockerReadRequest)

    var id: UUID {
        switch self {
        case .refresh(let request): request.id
        case .read(let request): request.id
        }
    }

    var hostID: UUID {
        switch self {
        case .refresh(let request): request.host.id
        case .read(let request): request.hostID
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
        case .unsupportedOutput: "This Docker CLI does not support the required structured output."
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
