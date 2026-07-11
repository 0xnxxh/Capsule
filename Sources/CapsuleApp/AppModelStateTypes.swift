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
    }

    enum PendingPassphrase: Equatable {
        case refresh(UUID)
        case remoteCommand(RemoteCommandExecutionRequest)
        case terminal(SSHTerminalSessionRequest)
        case remoteDockerRefresh(RemoteDockerRefreshRequest)
        case remoteDockerRead(RemoteDockerReadRequest)
    }
}
