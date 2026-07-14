import CapsuleCore
import Foundation

enum RemoteCommandSourceOption: String, CaseIterable, Hashable {
    case manual
    case snippet

    var copyKey: String {
        switch self {
        case .manual: "command.source.manual"
        case .snippet: "command.source.snippet"
        }
    }
}

struct RemoteCommandOutputLimitFacts: Equatable {
    let standardOutput: String
    let standardError: String
    let combined: String

    init(policy: RemoteCommandOutputPolicy) {
        standardOutput = Self.format(policy.maximumStandardOutputBytes)
        standardError = Self.format(policy.maximumStandardErrorBytes)
        combined = Self.format(policy.maximumCombinedOutputBytes)
    }

    private static func format(_ bytes: Int) -> String {
        let mebibyte = 1_024 * 1_024
        let kibibyte = 1_024
        if bytes.isMultiple(of: mebibyte) {
            return "\(bytes / mebibyte) MiB"
        }
        if bytes.isMultiple(of: kibibyte) {
            return "\(bytes / kibibyte) KiB"
        }
        return "\(bytes) B"
    }
}

struct TerminalPasteReviewFacts: Equatable {
    let byteCount: Int
    let lineCount: Int
    let controlByteCount: Int
    let containsEscape: Bool
    let containsNUL: Bool
    let preview: String

    init(candidate: TerminalPasteCandidate) {
        byteCount = candidate.summary.byteCount
        lineCount = candidate.summary.lineCount
        controlByteCount = candidate.summary.controlByteCount
        containsEscape = candidate.summary.containsEscape
        containsNUL = candidate.summary.containsNUL
        preview = TerminalPastePreview.make(candidate)
    }
}

enum TerminalViewportSizing {
    private static let horizontalInset = 32.0
    private static let verticalInset = 28.0
    private static let cellWidth = 9.0
    private static let cellHeight = 18.0

    static func size(for viewport: CGSize) throws -> TerminalSize {
        let columns = min(
            500,
            max(2, Int((viewport.width - horizontalInset) / cellWidth))
        )
        let rows = min(
            300,
            max(1, Int((viewport.height - verticalInset) / cellHeight))
        )
        return try TerminalSize(columns: columns, rows: rows)
    }
}

extension TerminalPresentation {
    var currentSize: TerminalSize { latestSize ?? request.initialSize }
}

extension SSHTerminalFailure {
    var copyKey: String {
        switch self {
        case .validation: "terminal.failure.validation"
        case .trust: "terminal.failure.trust"
        case .credential: "terminal.failure.credential"
        case .authentication: "terminal.failure.authentication"
        case .transport: "terminal.failure.transport"
        case .ptyAllocation: "terminal.failure.pty_allocation"
        case .shellStartup: "terminal.failure.shell_startup"
        case .networkDisconnected: "terminal.failure.network_disconnected"
        case .keepalive: "terminal.failure.keepalive"
        case .resize: "terminal.failure.resize"
        case .encoding: "terminal.failure.encoding"
        case .emulation: "terminal.failure.emulation"
        case .streamBackpressure: "terminal.failure.stream_backpressure"
        case .cleanup: "terminal.failure.cleanup"
        case .persistence: "terminal.failure.persistence"
        }
    }
}
