import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

final class CommandTerminalPresentationTests: XCTestCase {
    func testOutputLimitFactsProjectTheImmutablePolicy() {
        let facts = RemoteCommandOutputLimitFacts(policy: .standard)

        XCTAssertEqual(facts.standardOutput, "1 MiB")
        XCTAssertEqual(facts.standardError, "1 MiB")
        XCTAssertEqual(facts.combined, "2 MiB")
    }

    func testPasteReviewFactsAreBoundedAndKeepRiskSignals() throws {
        let candidate = try TerminalPasteSafetyPolicy.makeCandidate(
            bytes: Data("echo first\necho second\t\u{001B}[31m\0".utf8)
        )

        let facts = TerminalPasteReviewFacts(candidate: candidate)

        XCTAssertEqual(facts.byteCount, candidate.summary.byteCount)
        XCTAssertEqual(facts.lineCount, 2)
        XCTAssertGreaterThan(facts.controlByteCount, 0)
        XCTAssertTrue(facts.containsEscape)
        XCTAssertTrue(facts.containsNUL)
        XCTAssertTrue(facts.preview.contains("\\n"))
        XCTAssertFalse(facts.preview.contains("\n"))
    }

    func testTerminalPresentationUsesLiveSizeWithoutChangingRequest() throws {
        let request = try SSHTerminalSessionRequest(host: makeHost())
        var presentation = TerminalPresentation(request: request)
        let liveSize = try TerminalSize(columns: 120, rows: 36)

        XCTAssertEqual(presentation.currentSize, request.initialSize)
        presentation.latestSize = liveSize
        XCTAssertEqual(presentation.currentSize, liveSize)
        XCTAssertEqual(presentation.request, request)
    }

    func testModernTerminalViewportSizingAccountsForInsetsAndCellMetrics() throws {
        XCTAssertEqual(
            try TerminalViewportSizing.size(for: CGSize(width: 800, height: 480)),
            try TerminalSize(columns: 85, rows: 25)
        )
        XCTAssertEqual(
            try TerminalViewportSizing.size(for: CGSize(width: 20, height: 20)),
            try TerminalSize(columns: 2, rows: 1)
        )
    }

    func testTransportStartFailureIsDistinctFromEmulatorFailure() throws {
        let request = try SSHTerminalSessionRequest(host: makeHost())
        var presentation = TerminalPresentation(request: request)

        presentation.startFailure = .connectionFailed(.tcp)

        XCTAssertNotNil(presentation.startFailure)
        XCTAssertNil(presentation.emulatorFailure)
    }

    func testReconnectPromotesLiveSizeIntoTheNewImmutableRequest() throws {
        let request = try SSHTerminalSessionRequest(host: makeHost())
        let liveSize = try TerminalSize(columns: 132, rows: 41)

        let reconnected = try TerminalRequestFactory.reconnect(
            from: request,
            initialSize: liveSize
        )

        XCTAssertNotEqual(reconnected.id, request.id)
        XCTAssertEqual(reconnected.initialSize, liveSize)
        XCTAssertEqual(reconnected.host, request.host)
        XCTAssertEqual(reconnected.streamPolicy, request.streamPolicy)
    }

    func testEveryTerminalFailureHasLocalizedEnglishAndChineseCopy() throws {
        let failures: [SSHTerminalFailure] = [
            .validation, .trust, .credential, .authentication, .transport,
            .ptyAllocation, .shellStartup, .networkDisconnected, .keepalive,
            .resize, .encoding, .emulation, .streamBackpressure, .cleanup,
            .persistence
        ]
        let data = try Data(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/Resources/Localizable.xcstrings"
            )
        )
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let strings = try XCTUnwrap(object["strings"] as? [String: Any])

        for failure in failures {
            let entry = try XCTUnwrap(
                strings[failure.copyKey] as? [String: Any],
                failure.copyKey
            )
            let localizations = try XCTUnwrap(
                entry["localizations"] as? [String: Any]
            )
            XCTAssertNotNil(localizations["en"], failure.copyKey)
            XCTAssertNotNil(localizations["zh-Hans"], failure.copyKey)
        }
    }

    func testOwnedCommandAndTerminalViewsUseWorkbenchSurfaces() throws {
        let root = repositoryRoot
        let command = try source("RemoteCommandViews.swift", root: root)
        let terminal = try source("TerminalView.swift", root: root)

        for marker in [
            "command.composer",
            "command.review",
            "command.result",
            "terminal.workspace",
            "terminal.paste.review",
            "terminal.handoff.review"
        ] {
            XCTAssertTrue((command + terminal).contains(marker), marker)
        }
        for forbidden in [
            "ContentUnavailableView(",
            ".pickerStyle(.segmented)",
            ".borderedProminent",
            ".confirmationDialog(",
            ".alert("
        ] {
            XCTAssertFalse((command + terminal).contains(forbidden), forbidden)
        }
        XCTAssertTrue(
            command.contains(
                "pendingRequest = RemoteCommandPreview(request: request).request"
            )
        )
        XCTAssertTrue(command.contains("submitRemoteCommand(request"))
        let adapter = try source("TerminalEmulatorAdapter.swift", root: root)
        XCTAssertTrue(
            adapter.contains(
                "if (globalThis.CapsuleTerminal) { CapsuleTerminal.dispose() }"
            )
        )
        XCTAssertTrue(
            terminal.contains("if presentation.startFailure != nil")
        )
        XCTAssertTrue(
            terminal.contains("if presentation.outcome == nil,")
        )
    }

    func testRemoteCommandReviewUsesTheFinalActionAsConfirmation() throws {
        let command = try source("RemoteCommandViews.swift", root: repositoryRoot)

        XCTAssertFalse(command.contains("command.review.primary"))
        XCTAssertFalse(command.contains("command.review.elevated"))
        XCTAssertTrue(command.contains("previewConfirmed: true"))
        XCTAssertTrue(command.contains("elevatedConfirmed: request.requiresElevatedConfirmation"))
    }

    private func makeHost() -> CapsuleCore.Host {
        CapsuleCore.Host(
            name: "Terminal Host",
            hostname: "example.internal",
            port: 2222,
            username: "capsule",
            credentialReferenceID: UUID()
        )
    }

    private func source(_ name: String, root: URL) throws -> String {
        try String(
            contentsOf: root.appendingPathComponent("Sources/CapsuleApp/\(name)"),
            encoding: .utf8
        )
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
