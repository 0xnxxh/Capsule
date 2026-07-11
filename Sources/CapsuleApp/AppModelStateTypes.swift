import CapsuleCore
import Foundation

extension AppModel {
    enum Destination: Hashable {
        case allHosts
        case unhealthy
        case snippets
        case audit
        case settings
    }

    struct PendingTrust: Identifiable {
        let id = UUID()
        let hostID: UUID
        let previous: HostKeyPresentation?
        let presented: HostKeyPresentation
        let remoteCommandRequest: RemoteCommandExecutionRequest?
        let terminalRequest: SSHTerminalSessionRequest?
        let remoteDockerRefreshRequest: RemoteDockerRefreshRequest?
        let remoteDockerReadRequest: RemoteDockerReadRequest?
        let remoteDockerMutationIntent: RemoteDockerMutationIntent?
        let remoteDockerMutationExecution: PendingRemoteDockerMutationExecution?

        init(
            hostID: UUID,
            previous: HostKeyPresentation?,
            presented: HostKeyPresentation,
            remoteCommandRequest: RemoteCommandExecutionRequest?,
            terminalRequest: SSHTerminalSessionRequest?,
            remoteDockerRefreshRequest: RemoteDockerRefreshRequest?,
            remoteDockerReadRequest: RemoteDockerReadRequest?,
            remoteDockerMutationIntent: RemoteDockerMutationIntent? = nil,
            remoteDockerMutationExecution: PendingRemoteDockerMutationExecution? = nil
        ) {
            self.hostID = hostID
            self.previous = previous
            self.presented = presented
            self.remoteCommandRequest = remoteCommandRequest
            self.terminalRequest = terminalRequest
            self.remoteDockerRefreshRequest = remoteDockerRefreshRequest
            self.remoteDockerReadRequest = remoteDockerReadRequest
            self.remoteDockerMutationIntent = remoteDockerMutationIntent
            self.remoteDockerMutationExecution = remoteDockerMutationExecution
        }
    }

    struct PendingRemoteDockerMutationExecution: Equatable {
        let plan: RemoteDockerMutationPlan
        let confirmation: RemoteDockerMutationConfirmation
    }

    enum PendingPassphrase: Equatable {
        case refresh(UUID)
        case remoteCommand(RemoteCommandExecutionRequest)
        case terminal(SSHTerminalSessionRequest)
        case remoteDockerRefresh(RemoteDockerRefreshRequest)
        case remoteDockerRead(RemoteDockerReadRequest)
        case remoteDockerMutationPreparation(RemoteDockerMutationIntent)
        case remoteDockerMutationExecution(PendingRemoteDockerMutationExecution)
    }
}
