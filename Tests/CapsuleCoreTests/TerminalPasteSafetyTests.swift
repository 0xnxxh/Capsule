import Foundation
import XCTest
@testable import CapsuleCore

final class TerminalPasteSafetyTests: XCTestCase {
    func testPlainSingleLinePasteDoesNotRequireConfirmation() throws {
        let candidate = try TerminalPasteSafetyPolicy.makeCandidate(
            bytes: Data("echo snow-雪".utf8)
        )

        XCTAssertEqual(candidate.summary.byteCount, Data("echo snow-雪".utf8).count)
        XCTAssertEqual(candidate.summary.lineCount, 1)
        XCTAssertFalse(candidate.summary.hasControlCharacters)
        XCTAssertFalse(candidate.summary.containsEscape)
        XCTAssertFalse(candidate.summary.containsNUL)
        XCTAssertFalse(candidate.summary.requiresConfirmation)
    }

    func testMultilineAndControlPasteRequiresConfirmation() throws {
        let bytes = Data([0x61, 0x0D, 0x0A, 0x62, 0x09, 0x1B, 0x00])
        let candidate = try TerminalPasteSafetyPolicy.makeCandidate(bytes: bytes)

        XCTAssertEqual(candidate.summary.byteCount, bytes.count)
        XCTAssertEqual(candidate.summary.lineCount, 2)
        XCTAssertTrue(candidate.summary.hasControlCharacters)
        XCTAssertTrue(candidate.summary.containsEscape)
        XCTAssertTrue(candidate.summary.containsNUL)
        XCTAssertTrue(candidate.summary.requiresConfirmation)
    }

    func testC1ControlCharacterRequiresConfirmation() throws {
        let candidate = try TerminalPasteSafetyPolicy.makeCandidate(
            bytes: Data("safe\u{0085}unsafe".utf8)
        )

        XCTAssertTrue(candidate.summary.requiresConfirmation)
        XCTAssertTrue(candidate.summary.hasControlCharacters)
        XCTAssertEqual(candidate.summary.controlByteCount, 2)
    }

    func testConfirmationReturnsExactBytesWithoutAppendingEnter() throws {
        let bytes = Data("printf 'a\\nb'".utf8)
        let candidate = try TerminalPasteSafetyPolicy.makeCandidate(bytes: bytes)

        XCTAssertEqual(
            TerminalPasteSafetyPolicy.confirm(candidate),
            bytes
        )
        XCTAssertNil(TerminalPasteSafetyPolicy.cancel(candidate))
    }

    func testInvalidEncodingAndOversizedPasteFailExplicitly() {
        XCTAssertThrowsError(
            try TerminalPasteSafetyPolicy.makeCandidate(bytes: Data([0xFF]))
        ) {
            XCTAssertEqual($0 as? CapsuleError, .invalidTerminalPasteEncoding)
        }
        XCTAssertThrowsError(
            try TerminalPasteSafetyPolicy.makeCandidate(
                bytes: Data(repeating: 0x61, count: 64 * 1_024 + 1)
            )
        ) {
            XCTAssertEqual($0 as? CapsuleError, .terminalPasteTooLarge)
        }
    }
}
