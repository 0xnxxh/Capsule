import Foundation

extension RemoteDockerCoordinator {
    func probeOptionalCapability(
        _ capabilityValue: RemoteDockerCapability,
        _ request: RemoteDockerRefreshRequest,
        _ capability: RemoteDockerCapabilityVersion,
        _ context: (CredentialSecret, KnownHostRecord?),
        _ passphrase: Data?
    ) async throws -> RemoteDockerCapabilityVersion {
        do {
            return try await execute(
                .capabilityProbe(capabilityValue),
                request,
                capability,
                context,
                passphrase
            ).capabilityVersion
        } catch let failure as RemoteDockerFailure
            where failure == .unsupportedOutput
                || failure == .unsupportedVersion {
            return capability
        }
    }
}

extension RemoteDockerCapability {
    var isCompose: Bool {
        switch self {
        case .composeJSON, .composeConfigJSON, .composeMutations, .composeLogs:
            true
        default:
            false
        }
    }

    var isMutation: Bool {
        switch self {
        case .containerMutations, .containerExec, .imageMutations,
             .imagePrune, .composeMutations, .composeLogs:
            true
        default:
            false
        }
    }
}
