import Foundation
import CapsuleCore
import XCTest
@testable import CapsuleApp

@MainActor
final class TerminalEmulatorAdapterTests: XCTestCase {
    func testLocalPageRendersSplitUTF8ControlAndAcknowledgesInOrder() async throws {
        let sessionID = UUID()
        let recorder = TerminalAdapterEventRecorder()
        let adapter = try TerminalEmulatorAdapter(
            sessionID: sessionID,
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 16 * 1_024,
            onEvent: { event in Task { await recorder.record(event) } }
        )
        do {
            try await adapter.load()
        } catch {
            let diagnostics = try? await adapter.webView.callAsyncJavaScript(
                "return { state: document.readyState, terminal: typeof Terminal, capsule: typeof CapsuleTerminal, handler: typeof window.webkit.messageHandlers.terminalBridge }",
                contentWorld: .page
            )
            XCTFail(
                "load failed url=\(String(describing: adapter.webView.url)) diagnostics=\(String(describing: diagnostics)) events=\(await recorder.snapshot()) error=\(error)"
            )
            return
        }
        try await recorder.waitForReady()

        let bytes = Array("split-雪\u{001B}[31mRED\u{001B}[0m".utf8)
        let split = bytes.firstIndex(of: 0xE9)! + 1
        try await adapter.write(token: 1, bytes: Data(bytes[..<split]))
        try await adapter.write(token: 2, bytes: Data(bytes[split...]))
        try await recorder.waitForAcknowledgements([1, 2])
        let metrics = try await adapter.metrics()

        XCTAssertEqual(metrics.cursorX, 11)
        XCTAssertEqual(metrics.cursorY, 0)
        XCTAssertEqual(adapter.webView.configuration.websiteDataStore.isPersistent, false)
        XCTAssertFalse(adapter.webView.isInspectable)
        XCTAssertFalse(adapter.webView.allowsBackForwardNavigationGestures)
    }

    func testOSCAndNavigationAttemptsHaveNoLocalSideEffect() async throws {
        let recorder = TerminalAdapterEventRecorder()
        let adapter = try TerminalEmulatorAdapter(
            sessionID: UUID(),
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 16 * 1_024,
            onEvent: { event in Task { await recorder.record(event) } }
        )
        try await adapter.load()
        try await recorder.waitForReady()
        let value = "\u{001B}]52;c;U0VDUkVULUNMSVBCT0FSRA==\u{0007}" +
            "\u{001B}]777;notify;SECRET-NOTIFICATION\u{0007}" +
            "\u{001B}]8;;https://example.invalid/SECRET-LINK\u{001B}\\link\u{001B}]8;;\u{001B}\\"

        try await adapter.write(token: 1, bytes: Data(value.utf8))
        try await recorder.waitForAcknowledgements([1])
        let historyBefore = adapter.webView.backForwardList.backList.count
        let opened = try await adapter.webView.callAsyncJavaScript(
            "return window.open(url)",
            arguments: ["url": "https://example.invalid/new-window"],
            contentWorld: .page
        )
        _ = adapter.webView.load(URLRequest(url: URL(string: "https://example.invalid/")!))
        try await Task.sleep(for: .milliseconds(200))

        XCTAssertTrue(opened is NSNull)
        XCTAssertNil(adapter.webView.url?.host)
        XCTAssertEqual(adapter.webView.backForwardList.backList.count, historyBefore)
    }

    func testScrollbackIsBoundedAndTruncationBecomesSticky() async throws {
        let recorder = TerminalAdapterEventRecorder()
        let adapter = try TerminalEmulatorAdapter(
            sessionID: UUID(),
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 1 * 1_024 * 1_024,
            onEvent: { event in Task { await recorder.record(event) } }
        )
        try await adapter.load()
        try await recorder.waitForReady()
        let payload = (0..<5_200).map { "line-\($0)\r\n" }.joined()

        try await adapter.write(token: 1, bytes: Data(payload.utf8))
        try await recorder.waitForAcknowledgements([1])
        try await recorder.waitForTruncation()
        let metrics = try await adapter.metrics()

        XCTAssertLessThanOrEqual(metrics.length, 5_024)
        XCTAssertGreaterThanOrEqual(metrics.baseY, 5_000)
        XCTAssertTrue(adapter.isScrollbackTruncated)
    }

    func testPasteCaptureEmitsCandidateWithoutTerminalInput() async throws {
        let recorder = TerminalAdapterEventRecorder()
        let adapter = try TerminalEmulatorAdapter(
            sessionID: UUID(),
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 16 * 1_024,
            onEvent: { event in Task { await recorder.record(event) } }
        )
        try await adapter.load()
        try await recorder.waitForReady()

        _ = try await adapter.webView.callAsyncJavaScript(
            "const transfer = new DataTransfer(); transfer.setData('text/plain', text); const textarea = document.querySelector('.xterm-helper-textarea'); textarea.dispatchEvent(new ClipboardEvent('paste', { bubbles: true, cancelable: true, clipboardData: transfer }));",
            arguments: ["text": "echo first\necho second"],
            contentWorld: .page
        )
        let candidate = try await recorder.waitForPaste()

        XCTAssertEqual(candidate.bytes, Data("echo first\necho second".utf8))
        XCTAssertEqual(candidate.summary.lineCount, 2)
        XCTAssertTrue(candidate.summary.requiresConfirmation)
        let inputCount = await recorder.inputCount()
        XCTAssertEqual(inputCount, 0)
    }

    func testInvalidBridgeMessageFailsExplicitlyAndAdapterDeallocates() async throws {
        let recorder = TerminalAdapterEventRecorder()
        var adapter: TerminalEmulatorAdapter? = try TerminalEmulatorAdapter(
            sessionID: UUID(),
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 16 * 1_024,
            onEvent: { event in Task { await recorder.record(event) } }
        )
        weak let weakAdapter = adapter
        try await adapter?.load()
        try await recorder.waitForReady()

        _ = try await adapter?.webView.callAsyncJavaScript(
            "window.webkit.messageHandlers.terminalBridge.postMessage({ type: 'ready', sessionID: sessionID, extra: true })",
            arguments: ["sessionID": UUID().uuidString],
            contentWorld: .page
        )
        try await recorder.waitForFailure(.invalidTerminalBridgeMessage)
        await adapter?.dispose()
        adapter = nil

        for _ in 0..<100 where weakAdapter != nil {
            await Task.yield()
        }
        XCTAssertNil(weakAdapter)
    }

    func testDisposeDoesNotReportEmulatorFailure() async throws {
        let recorder = TerminalAdapterEventRecorder()
        let adapter = try TerminalEmulatorAdapter(
            sessionID: UUID(),
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 16 * 1_024,
            onEvent: { event in Task { await recorder.record(event) } }
        )
        try await adapter.load()
        try await recorder.waitForReady()

        await adapter.dispose()
        try await Task.sleep(for: .milliseconds(200))

        let hasFailure = await recorder.hasFailure()
        XCTAssertFalse(hasFailure)
    }

    func testSlowParserKeepsOneChunkBackpressureGateClosed() async throws {
        let recorder = TerminalAdapterEventRecorder()
        let adapter = try TerminalEmulatorAdapter(
            sessionID: UUID(),
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 16 * 1_024,
            onEvent: { event in Task { await recorder.record(event) } }
        )
        try await adapter.load()
        try await recorder.waitForReady()
        _ = try await adapter.webView.callAsyncJavaScript(
            "const original = CapsuleTerminal.write; CapsuleTerminal.write = (token, base64) => setTimeout(() => original(token, base64), 200);",
            contentWorld: .page
        )
        let first = Task { try await adapter.write(token: 1, bytes: Data("first".utf8)) }
        try await Task.sleep(for: .milliseconds(20))

        do {
            try await adapter.write(token: 2, bytes: Data("second".utf8))
            XCTFail("Expected emulator backpressure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .terminalEmulatorBusy)
        }
        try await first.value
        try await recorder.waitForAcknowledgements([1])
    }

    func testThemeChangesWithoutReplacingTerminalContentsOrSession() async throws {
        let recorder = TerminalAdapterEventRecorder()
        let adapter = try TerminalEmulatorAdapter(
            sessionID: UUID(),
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 16 * 1_024,
            theme: .dark,
            onEvent: { event in Task { await recorder.record(event) } }
        )
        try await adapter.load()
        try await recorder.waitForReady()
        try await adapter.write(token: 1, bytes: Data("before".utf8))
        let before = try await adapter.metrics()

        try await adapter.applyTheme(.light)
        try await adapter.write(token: 2, bytes: Data("-after".utf8))
        try await recorder.waitForAcknowledgements([1, 2])
        let after = try await adapter.metrics()
        let theme = try await adapter.currentTheme()

        XCTAssertEqual(before.cursorX, 6)
        XCTAssertEqual(after.cursorX, 12)
        XCTAssertEqual(theme, .light)
        XCTAssertEqual(adapter.appliedTheme, .light)
    }

    func testDarkThemeAppliesReadableModernTerminalPresentation() async throws {
        let recorder = TerminalAdapterEventRecorder()
        let adapter = try TerminalEmulatorAdapter(
            sessionID: UUID(),
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 16 * 1_024,
            theme: .dark,
            onEvent: { event in Task { await recorder.record(event) } }
        )
        try await adapter.load()
        try await recorder.waitForReady()

        let value = try await adapter.webView.callAsyncJavaScript(
            "const xterm = getComputedStyle(document.querySelector('.xterm')); const measure = getComputedStyle(document.querySelector('.xterm-char-measure-element')); return { html: getComputedStyle(document.documentElement).color, body: getComputedStyle(document.body).color, fontFamily: measure.fontFamily, fontSize: measure.fontSize, paddingTop: xterm.paddingTop, paddingRight: xterm.paddingRight }",
            contentWorld: .page
        )
        let presentation = try XCTUnwrap(value as? [String: String])

        XCTAssertEqual(presentation["html"], "rgb(238, 243, 241)")
        XCTAssertEqual(presentation["body"], "rgb(238, 243, 241)")
        XCTAssertTrue(
            presentation["fontFamily"]?.contains("SFMono-Regular") == true
        )
        XCTAssertEqual(presentation["fontSize"], "15px")
        XCTAssertEqual(presentation["paddingTop"], "14px")
        XCTAssertEqual(presentation["paddingRight"], "16px")
    }

    func testThemeSelectedBeforeLoadBecomesInitialTheme() async throws {
        let recorder = TerminalAdapterEventRecorder()
        let adapter = try TerminalEmulatorAdapter(
            sessionID: UUID(),
            initialSize: TerminalSize(columns: 80, rows: 24),
            maximumChunkBytes: 16 * 1_024,
            theme: .dark,
            onEvent: { event in Task { await recorder.record(event) } }
        )

        try await adapter.applyTheme(.light)
        try await adapter.load()
        try await recorder.waitForReady()

        let theme = try await adapter.currentTheme()
        XCTAssertEqual(theme, .light)
        XCTAssertEqual(adapter.appliedTheme, .light)
    }

}

private actor TerminalAdapterEventRecorder {
    private(set) var events: [TerminalEmulatorAdapter.Event] = []

    func record(_ event: TerminalEmulatorAdapter.Event) {
        events.append(event)
    }

    func waitForReady() async throws {
        try await wait { $0.contains(.ready) }
    }

    func waitForAcknowledgements(_ tokens: [UInt64]) async throws {
        try await wait { events in
            events.compactMap {
                if case .acknowledged(let token) = $0 { token } else { nil }
            } == tokens
        }
    }

    func waitForTruncation() async throws {
        try await wait { $0.contains(.scrollbackTruncated) }
    }

    func inputCount() -> Int {
        events.reduce(into: 0) { count, event in
            if case .input = event { count += 1 }
        }
    }

    func waitForPaste() async throws -> TerminalPasteCandidate {
        for _ in 0..<300 {
            for event in events {
                if case .paste(let candidate) = event { return candidate }
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CapsuleError.operationTimedOut
    }

    func waitForFailure(_ error: CapsuleError) async throws {
        try await wait { $0.contains(.failed(error)) }
    }

    func snapshot() -> [TerminalEmulatorAdapter.Event] {
        events
    }

    func hasFailure() -> Bool {
        events.contains {
            if case .failed = $0 { return true }
            return false
        }
    }

    private func wait(
        _ predicate: ([TerminalEmulatorAdapter.Event]) -> Bool
    ) async throws {
        for _ in 0..<300 {
            if predicate(events) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CapsuleError.operationTimedOut
    }
}
