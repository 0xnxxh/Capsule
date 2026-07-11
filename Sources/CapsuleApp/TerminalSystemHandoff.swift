import AppKit
import CapsuleCore

enum TerminalSystemHandoff {
    static func open(_ host: CapsuleCore.Host) throws {
        let url = try TerminalHandoff.url(for: host)
        guard NSWorkspace.shared.open(url) else {
            throw CapsuleError.connectionFailed(.transport)
        }
    }
}
