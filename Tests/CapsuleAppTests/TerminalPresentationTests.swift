import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

final class TerminalPresentationTests: XCTestCase {
    func testReconnectCreatesNewRequestWithSameConnectionParameters() throws {
        let host = CapsuleCore.Host(
            name: "Terminal Host",
            hostname: "example.internal",
            port: 2222,
            username: "capsule user",
            credentialReferenceID: UUID()
        )
        let original = try SSHTerminalSessionRequest(host: host)

        let reconnected = try TerminalRequestFactory.reconnect(from: original)

        XCTAssertNotEqual(reconnected.id, original.id)
        XCTAssertEqual(reconnected.host, original.host)
        XCTAssertEqual(reconnected.credentialReferenceID, original.credentialReferenceID)
        XCTAssertEqual(reconnected.initialSize, original.initialSize)
        XCTAssertEqual(reconnected.terminalType, original.terminalType)
        XCTAssertEqual(reconnected.keepalivePolicy, original.keepalivePolicy)
        XCTAssertEqual(reconnected.streamPolicy, original.streamPolicy)
    }

    func testPastePreviewIsBoundedEscapedAndContainsNoLiteralControls() throws {
        let candidate = try TerminalPasteSafetyPolicy.makeCandidate(
            bytes: Data("line one\nline two\t\u{001B}[31m\0tail".utf8)
        )

        let preview = TerminalPastePreview.make(candidate, maximumCharacters: 24)

        XCTAssertLessThanOrEqual(preview.count, 25)
        XCTAssertTrue(preview.contains("\\n"))
        XCTAssertFalse(preview.contains("\n"))
        XCTAssertFalse(preview.contains("\u{001B}"))
        XCTAssertFalse(preview.contains("\0"))
    }

    func testOpenInTerminalURLIsParameterizedAndContainsNoSecretOrCommand() throws {
        let host = CapsuleCore.Host(
            name: "Handoff Host",
            hostname: "example.internal",
            port: 2200,
            username: "capsule user",
            credentialReferenceID: UUID()
        )

        let url = try TerminalHandoff.url(for: host)
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)

        XCTAssertEqual(components?.scheme, "ssh")
        XCTAssertEqual(components?.host, host.hostname)
        XCTAssertEqual(components?.port, host.port)
        XCTAssertEqual(components?.user, host.username)
        XCTAssertEqual(components?.path, "")
        XCTAssertNil(components?.query)
        XCTAssertNil(components?.fragment)
        XCTAssertFalse(url.absoluteString.contains("password"))
        XCTAssertFalse(url.absoluteString.contains("command"))
    }
}
