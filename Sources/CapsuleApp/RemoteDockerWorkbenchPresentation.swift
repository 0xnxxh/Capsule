import CapsuleCore
import Foundation

enum RemoteDockerResourceScope: String, CaseIterable, Hashable {
    case containers
    case images
    case compose

    var copyKey: String { "docker.scope.\(rawValue)" }
}

enum RemoteDockerWorkbenchLayout: Equatable {
    case splitInspector
    case overlayInspector

    init(width: CGFloat) {
        self = width >= 900 ? .splitInspector : .overlayInspector
    }
}

enum RemoteDockerResourceSelection: Hashable, Identifiable {
    case container(hostID: UUID, id: String)
    case image(hostID: UUID, identity: String)
    case compose(hostID: UUID, name: String)

    var id: String {
        switch self {
        case .container(let hostID, let id): "container:\(hostID):\(id)"
        case .image(let hostID, let identity): "image:\(hostID):\(identity)"
        case .compose(let hostID, let name): "compose:\(hostID):\(name)"
        }
    }

    var hostID: UUID {
        switch self {
        case .container(let hostID, _), .image(let hostID, _),
             .compose(let hostID, _): hostID
        }
    }

    var resourceID: String {
        switch self {
        case .container(_, let id), .image(_, let id), .compose(_, let id): id
        }
    }
}

struct RemoteDockerContainerRow: Identifiable {
    let hostID: UUID
    let resource: RemoteDockerContainer
    let stats: RemoteDockerStats?

    var id: RemoteDockerResourceSelection {
        .container(hostID: hostID, id: resource.id)
    }
}

struct RemoteDockerImageRow: Identifiable {
    let hostID: UUID
    let resource: RemoteDockerImage

    var id: RemoteDockerResourceSelection {
        .image(hostID: hostID, identity: resource.presentationIdentity)
    }
}

struct RemoteDockerComposeRow: Identifiable {
    let hostID: UUID
    let project: RemoteDockerComposeProject
    let services: [RemoteDockerComposeService]
    let containers: [RemoteDockerContainer]

    var id: RemoteDockerResourceSelection {
        .compose(hostID: hostID, name: project.name)
    }
}

extension RemoteDockerFailure {
    var copyKey: String {
        switch self {
        case .invalidRequest: "docker.failure.invalidRequest"
        case .hostMismatch: "docker.failure.hostMismatch"
        case .requestMismatch: "docker.failure.requestMismatch"
        case .requestStale: "docker.failure.requestStale"
        case .binaryMissing: "docker.failure.binaryMissing"
        case .daemonUnavailable: "docker.failure.daemonUnavailable"
        case .permissionDenied: "docker.failure.permissionDenied"
        case .composeUnavailable: "docker.failure.composeUnavailable"
        case .unsupportedVersion: "docker.failure.unsupportedVersion"
        case .unsupportedCapability: "docker.failure.unsupportedCapability"
        case .unsupportedOutput: "docker.failure.unsupportedOutput"
        case .postActionVerificationFailed:
            "docker.failure.postActionVerificationFailed"
        case .impactUnavailable: "docker.failure.impactUnavailable"
        case .confirmationRequired: "docker.failure.confirmationRequired"
        case .confirmationMismatch: "docker.failure.confirmationMismatch"
        case .stateDrift: "docker.failure.stateDrift"
        case .parserFailure: "docker.failure.parserFailure"
        case .ssh: "docker.failure.ssh"
        }
    }

    func localizedMessage(locale: Locale) -> String {
        switch self {
        case .unsupportedCapability(let capability):
            CapsuleCopy.formatted(
                copyKey,
                locale: locale,
                capability.rawValue
            )
        case .parserFailure(let parser):
            CapsuleCopy.formatted(copyKey, locale: locale, parser.rawValue)
        case .ssh(let error):
            CapsuleCopy.formatted(
                copyKey,
                locale: locale,
                error.remoteDockerLocalizedMessage(locale: locale)
            )
        default:
            CapsuleCopy.localized(copyKey, locale: locale)
        }
    }

    var evidence: String? {
        switch self {
        case .unsupportedCapability(let capability): capability.rawValue
        case .parserFailure(let parser): parser.rawValue
        case .ssh(let error): error.localizedDescription
        default: copyKey
        }
    }
}

private extension CapsuleError {
    func remoteDockerLocalizedMessage(locale: Locale) -> String {
        let key = switch self {
        case .operationTimedOut: "docker.failure.ssh.timeout"
        case .operationCancelled: "docker.failure.ssh.cancelled"
        case .authenticationFailed: "docker.failure.ssh.authentication"
        case .vaultLocked: "docker.failure.ssh.vaultLocked"
        case .credentialPassphraseRequired: "docker.failure.ssh.passphraseRequired"
        case .trustRequired: "docker.failure.ssh.trustRequired"
        case .hostKeyChanged: "docker.failure.ssh.hostKeyChanged"
        default: "docker.failure.ssh.other"
        }
        return CapsuleCopy.localized(key, locale: locale)
    }
}

extension RemoteDockerPresentation.Mutation {
    var showsOverlay: Bool {
        switch self {
        case .idle: false
        case .reviewing: true
        case .preparing, .executing, .finished, .failed: false
        }
    }
}
