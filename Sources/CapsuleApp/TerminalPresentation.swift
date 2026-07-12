import CapsuleCore
import Foundation

enum TerminalRequestFactory {
    static func make(
        for host: CapsuleCore.Host,
        initialSize: TerminalSize = .standard
    ) throws -> SSHTerminalSessionRequest {
        try SSHTerminalSessionRequest(host: host, initialSize: initialSize)
    }

    static func reconnect(
        from request: SSHTerminalSessionRequest,
        initialSize: TerminalSize? = nil
    ) throws -> SSHTerminalSessionRequest {
        try SSHTerminalSessionRequest(
            host: request.host,
            terminalType: request.terminalType,
            initialSize: initialSize ?? request.initialSize,
            encoding: request.encoding,
            keepalivePolicy: request.keepalivePolicy,
            streamPolicy: request.streamPolicy,
            connectionTimeoutSeconds: request.connectionTimeoutSeconds
        )
    }
}

enum TerminalPastePreview {
    static func make(
        _ candidate: TerminalPasteCandidate,
        maximumCharacters: Int = 240
    ) -> String {
        let text = String(decoding: candidate.bytes, as: UTF8.self)
        let value = text.unicodeScalars.reduce(into: "") { result, scalar in
            let escaped = switch scalar.value {
            case 0: "\\0"
            case 9: "\\t"
            case 10: "\\n"
            case 13: "\\r"
            case 27: "\\e"
            case 0..<32, 127...159:
                String(format: "\\u{%04X}", scalar.value)
            default: String(scalar)
            }
            if result.count < maximumCharacters {
                result += escaped
            }
        }
        return value.count > maximumCharacters
            ? String(value.prefix(maximumCharacters)) + "…"
            : value
    }
}

enum TerminalHandoff {
    static func url(for host: CapsuleCore.Host) throws -> URL {
        try HostValidator.validateConnection(host)
        var components = URLComponents()
        components.scheme = "ssh"
        components.user = host.username
        components.host = host.hostname
        components.port = host.port
        guard let url = components.url else {
            throw CapsuleError.invalidHostname
        }
        return url
    }
}

struct TerminalPresentation: Equatable {
    let request: SSHTerminalSessionRequest
    var state: SSHTerminalState = .idle
    var outcome: SSHTerminalCoordinatedOutcome?
    var isScrollbackTruncated = false
    var pasteCandidate: TerminalPasteCandidate?
    var emulatorFailure: CapsuleError?
    var startFailure: CapsuleError?
    var handoffConfirmationRequested = false
    var latestSize: TerminalSize?

    var isTerminal: Bool {
        switch state {
        case .closed, .failed: true
        default: false
        }
    }
    var canDisconnect: Bool {
        switch state {
        case .connecting, .allocatingPTY, .active: true
        default: false
        }
    }
}
