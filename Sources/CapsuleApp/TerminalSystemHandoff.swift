import AppKit
import CapsuleCore

enum TerminalSystemHandoff {
    static func open(_ host: CapsuleCore.Host) throws {
        let url = try TerminalHandoff.url(for: host)
        guard NSWorkspace.shared.open(url) else {
            throw CapsuleError.connectionFailed(.transport)
        }
    }

    static func revealLocalRuntimePath(_ path: String) throws {
        let url = try localRuntimeURL(path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func openLocalRuntimePathInTerminal(_ path: String) throws {
        let url = try localRuntimeURL(path)
        let terminalURL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        guard FileManager.default.fileExists(atPath: terminalURL.path) else {
            throw CapsuleError.storageReadFailed
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(
            [url],
            withApplicationAt: terminalURL,
            configuration: configuration
        ) { _, error in
            if let error { NSLog("Capsule Terminal handoff failed: %@", error.localizedDescription) }
        }
    }

    private static func localRuntimeURL(_ path: String) throws -> URL {
        guard path.utf8.count <= 4_096,
              path.hasPrefix("/"),
              !path.contains("\n"),
              !path.contains("\r") else {
            throw CapsuleError.invalidBackup
        }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard url.isFileURL,
              FileManager.default.fileExists(atPath: url.path) else {
            throw CapsuleError.storageReadFailed
        }
        return url
    }
}
