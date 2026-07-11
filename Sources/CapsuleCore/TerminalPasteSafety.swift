import Foundation

public struct TerminalPasteSummary: Equatable, Sendable {
    public let byteCount: Int
    public let lineCount: Int
    public let controlByteCount: Int
    public let hasControlCharacters: Bool
    public let containsEscape: Bool
    public let containsNUL: Bool

    public var requiresConfirmation: Bool {
        lineCount > 1 || hasControlCharacters || containsEscape || containsNUL
    }
}

public struct TerminalPasteCandidate: Equatable, Sendable {
    public let bytes: Data
    public let summary: TerminalPasteSummary
}

public enum TerminalPasteSafetyPolicy {
    public static let maximumBytes = 64 * 1_024

    public static func makeCandidate(
        bytes: Data
    ) throws -> TerminalPasteCandidate {
        guard bytes.count <= maximumBytes else {
            throw CapsuleError.terminalPasteTooLarge
        }
        guard String(data: bytes, encoding: .utf8) != nil else {
            throw CapsuleError.invalidTerminalPasteEncoding
        }

        let values = Array(bytes)
        var lineCount = 1
        var index = 0
        var controlByteCount = 0
        var hasControlCharacters = false
        var containsEscape = false
        var containsNUL = false
        while index < values.count {
            let value = values[index]
            if value == 0x0D {
                lineCount += 1
                if index + 1 < values.count, values[index + 1] == 0x0A {
                    index += 1
                }
            } else if value == 0x0A {
                lineCount += 1
            }
            if value == 0x1B { containsEscape = true }
            if value == 0 { containsNUL = true }
            if value < 0x20 || value == 0x7F {
                hasControlCharacters = true
                controlByteCount += 1
            }
            index += 1
        }
        let text = String(decoding: bytes, as: UTF8.self)
        for scalar in text.unicodeScalars where (0x80...0x9F).contains(scalar.value) {
            hasControlCharacters = true
            controlByteCount += scalar.utf8.count
        }

        return TerminalPasteCandidate(
            bytes: bytes,
            summary: TerminalPasteSummary(
                byteCount: bytes.count,
                lineCount: lineCount,
                controlByteCount: controlByteCount,
                hasControlCharacters: hasControlCharacters,
                containsEscape: containsEscape,
                containsNUL: containsNUL
            )
        )
    }

    public static func confirm(_ candidate: TerminalPasteCandidate) -> Data {
        candidate.bytes
    }

    public static func cancel(_ candidate: TerminalPasteCandidate) -> Data? {
        _ = candidate
        return nil
    }
}
