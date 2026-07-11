import Foundation
import CapsuleCore
import XCTest
@testable import CapsuleApp

final class TerminalBridgeMessageDecoderTests: XCTestCase {
    func testDecodesExactReadyAckInputResizePasteAndTruncationMessages() throws {
        let sessionID = UUID()
        let decoder = TerminalBridgeMessageDecoder(
            sessionID: sessionID,
            maximumPayloadBytes: 64 * 1_024
        )
        let bytes = Data([0x00, 0x1B, 0x7F])

        XCTAssertEqual(
            try decoder.decode(body(type: "ready", sessionID: sessionID)),
            .ready
        )
        XCTAssertEqual(
            try decoder.decode(
                body(type: "ack", sessionID: sessionID, extra: ["token": "42"])
            ),
            .acknowledged(42)
        )
        XCTAssertEqual(
            try decoder.decode(
                body(
                    type: "input",
                    sessionID: sessionID,
                    extra: ["base64": bytes.base64EncodedString()]
                )
            ),
            .input(bytes)
        )
        XCTAssertEqual(
            try decoder.decode(
                body(
                    type: "resize",
                    sessionID: sessionID,
                    extra: ["columns": 120, "rows": 40]
                )
            ),
            .resize(try TerminalSize(columns: 120, rows: 40))
        )
        guard case .paste(let candidate) = try decoder.decode(
            body(
                type: "paste",
                sessionID: sessionID,
                extra: ["base64": Data("a\nb".utf8).base64EncodedString()]
            )
        ) else {
            XCTFail("Expected paste candidate")
            return
        }
        XCTAssertTrue(candidate.summary.requiresConfirmation)
        XCTAssertEqual(
            try decoder.decode(body(type: "truncated", sessionID: sessionID)),
            .scrollbackTruncated
        )
    }

    func testRejectsWrongSessionUnknownFieldsBadTokenAndOversizedPayload() throws {
        let sessionID = UUID()
        let decoder = TerminalBridgeMessageDecoder(
            sessionID: sessionID,
            maximumPayloadBytes: 4
        )
        let invalidBodies: [Any] = [
            body(type: "ready", sessionID: UUID()),
            body(type: "ready", sessionID: sessionID, extra: ["extra": true]),
            body(type: "ack", sessionID: sessionID, extra: ["token": -1]),
            body(type: "unknown", sessionID: sessionID),
            body(
                type: "input",
                sessionID: sessionID,
                extra: ["base64": Data(repeating: 0x61, count: 5).base64EncodedString()]
            ),
            ["type": "ready"]
        ]

        for invalid in invalidBodies {
            XCTAssertThrowsError(try decoder.decode(invalid)) {
                XCTAssertEqual(
                    $0 as? CapsuleError,
                    .invalidTerminalBridgeMessage
                )
            }
        }
    }

    func testOutputGateAllowsExactlyOneUnacknowledgedChunk() throws {
        var gate = TerminalEmulatorOutputGate(maximumChunkBytes: 16)

        try gate.begin(token: 1, byteCount: 16)
        XCTAssertThrowsError(try gate.begin(token: 2, byteCount: 1)) {
            XCTAssertEqual($0 as? CapsuleError, .terminalEmulatorBusy)
        }
        XCTAssertThrowsError(try gate.acknowledge(token: 2)) {
            XCTAssertEqual(
                $0 as? CapsuleError,
                .invalidTerminalOutputAcknowledgement
            )
        }
        try gate.acknowledge(token: 1)
        try gate.begin(token: 2, byteCount: 1)
        XCTAssertThrowsError(try gate.begin(token: 3, byteCount: 17)) {
            XCTAssertEqual($0 as? CapsuleError, .terminalEmulatorChunkTooLarge)
        }
    }

    private func body(
        type: String,
        sessionID: UUID,
        extra: [String: Any] = [:]
    ) -> [String: Any] {
        var value: [String: Any] = [
            "type": type,
            "sessionID": sessionID.uuidString
        ]
        value.merge(extra) { _, new in new }
        return value
    }
}
