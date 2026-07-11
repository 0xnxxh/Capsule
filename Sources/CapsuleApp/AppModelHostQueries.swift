import CapsuleCore
import Foundation

extension AppModel {
    var selectedHost: CapsuleCore.Host? {
        document.hosts.first { $0.id == selectedHostID }
    }

    var visibleHosts: [CapsuleCore.Host] {
        let hosts = destination == .unhealthy
            ? document.hosts.filter { health(for: $0).isUnhealthy }
            : document.hosts
        return hosts.sorted { lhs, rhs in
            let left = health(for: lhs).sortOrder
            let right = health(for: rhs).sortOrder
            return left == right
                ? lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                : left < right
        }
    }

    func snapshot(for hostID: UUID) -> HostSnapshot? {
        document.snapshots.first { $0.hostID == hostID }
    }

    func credentialReference(
        for host: CapsuleCore.Host
    ) -> CredentialReference? {
        document.credentialReferences.first {
            $0.id == host.credentialReferenceID
        }
    }

    func health(for host: CapsuleCore.Host) -> HostHealth {
        HostHealth(snapshot: snapshot(for: host.id), now: freshnessNow)
    }
}
