import Foundation
import CapsuleCore
import WebKit

@MainActor
final class TerminalEmulatorAdapter: NSObject {
    enum Event: Equatable, Sendable {
        case ready
        case acknowledged(UInt64)
        case input(Data)
        case resize(TerminalSize)
        case paste(TerminalPasteCandidate)
        case scrollbackTruncated
        case failed(CapsuleError)
    }

    struct Metrics: Sendable {
        let columns: Int
        let rows: Int
        let baseY: Int
        let length: Int
        let cursorX: Int
        let cursorY: Int
    }

    let webView: WKWebView
    private(set) var isScrollbackTruncated = false
    private(set) var appliedTheme: TerminalTheme

    private let sessionID: UUID
    private let initialSize: TerminalSize
    private let maximumChunkBytes: Int
    private let onEvent: @Sendable (Event) -> Void
    private let decoder: TerminalBridgeMessageDecoder
    private let resources: TerminalResources
    private let bridgeHandler: TerminalBridgeHandler
    private var outputGate: TerminalEmulatorOutputGate
    private var ready = false
    private var failure: CapsuleError?
    private var isDisposing = false

    init(
        sessionID: UUID,
        initialSize: TerminalSize,
        maximumChunkBytes: Int,
        theme: TerminalTheme = .dark,
        onEvent: @escaping @Sendable (Event) -> Void
    ) throws {
        self.sessionID = sessionID
        self.initialSize = initialSize
        self.maximumChunkBytes = maximumChunkBytes
        appliedTheme = theme
        self.onEvent = onEvent
        decoder = TerminalBridgeMessageDecoder(
            sessionID: sessionID,
            maximumPayloadBytes: TerminalPasteSafetyPolicy.maximumBytes
        )
        resources = try TerminalResourceCatalog.verify()
        bridgeHandler = TerminalBridgeHandler()
        outputGate = TerminalEmulatorOutputGate(
            maximumChunkBytes: maximumChunkBytes
        )

        let controller = WKUserContentController()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController = controller
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        webView = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 800, height: 480),
            configuration: configuration
        )
        super.init()
        bridgeHandler.owner = self
        controller.addScriptMessageHandler(
            bridgeHandler,
            contentWorld: .page,
            name: "terminalBridge"
        )
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isInspectable = false
        webView.allowsBackForwardNavigationGestures = false
    }

    func load() async throws {
        ready = false
        failure = nil
        webView.loadFileURL(
            resources.page,
            allowingReadAccessTo: resources.directory
        )
        for _ in 0..<300 {
            if let failure { throw failure }
            if ready { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CapsuleError.operationTimedOut
    }

    func write(token: UInt64, bytes: Data) async throws {
        guard ready else { throw CapsuleError.terminalEmulatorFailed }
        try outputGate.begin(token: token, byteCount: bytes.count)
        do {
            _ = try await webView.callAsyncJavaScript(
                "CapsuleTerminal.write(token, base64)",
                arguments: [
                    "token": String(token),
                    "base64": bytes.base64EncodedString()
                ],
                contentWorld: .page
            )
        } catch {
            outputGate = TerminalEmulatorOutputGate(
                maximumChunkBytes: maximumChunkBytes
            )
            reportFailure(.terminalEmulatorFailed)
            throw CapsuleError.terminalEmulatorFailed
        }
        try await waitForAcknowledgement(token)
    }

    func resize(_ size: TerminalSize) async throws {
        guard ready else { throw CapsuleError.terminalEmulatorFailed }
        do {
            _ = try await webView.callAsyncJavaScript(
                "CapsuleTerminal.resize(columns, rows)",
                arguments: ["columns": size.columns, "rows": size.rows],
                contentWorld: .page
            )
        } catch {
            throw CapsuleError.terminalEmulatorFailed
        }
    }

    func applyTheme(_ theme: TerminalTheme) async throws {
        guard ready else {
            appliedTheme = theme
            return
        }
        do {
            _ = try await webView.callAsyncJavaScript(
                "CapsuleTerminal.applyTheme(theme)",
                arguments: ["theme": theme.payload.bridgeValue],
                contentWorld: .page
            )
            appliedTheme = theme
        } catch {
            throw CapsuleError.terminalEmulatorFailed
        }
    }

    func currentTheme() async throws -> TerminalTheme {
        let value = try await webView.callAsyncJavaScript(
            "return CapsuleTerminal.currentTheme()",
            contentWorld: .page
        )
        guard let rawValue = value as? String,
              let theme = TerminalTheme(rawValue: rawValue) else {
            throw CapsuleError.terminalEmulatorFailed
        }
        return theme
    }

    func metrics() async throws -> Metrics {
        let value = try await webView.callAsyncJavaScript(
            "return CapsuleTerminal.metrics()",
            contentWorld: .page
        )
        guard let result = value as? [String: Any],
              let columns = exactInteger(result["columns"]),
              let rows = exactInteger(result["rows"]),
              let baseY = exactInteger(result["baseY"]),
              let length = exactInteger(result["length"]),
              let cursorX = exactInteger(result["cursorX"]),
              let cursorY = exactInteger(result["cursorY"]) else {
            throw CapsuleError.terminalEmulatorFailed
        }
        return Metrics(
            columns: columns,
            rows: rows,
            baseY: baseY,
            length: length,
            cursorX: cursorX,
            cursorY: cursorY
        )
    }

    func dispose() async {
        guard !isDisposing else { return }
        isDisposing = true
        ready = false
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        bridgeHandler.owner = nil
        webView.configuration.userContentController.removeScriptMessageHandler(
            forName: "terminalBridge"
        )
        _ = try? await webView.callAsyncJavaScript(
            "if (globalThis.CapsuleTerminal) { CapsuleTerminal.dispose() }",
            contentWorld: .page
        )
        webView.stopLoading()
    }

    private func startBridge() async {
        do {
            _ = try await webView.callAsyncJavaScript(
                "CapsuleTerminal.start(configuration)",
                arguments: [
                    "configuration": [
                        "sessionID": sessionID.uuidString,
                        "columns": initialSize.columns,
                        "rows": initialSize.rows,
                        "theme": appliedTheme.payload.bridgeValue
                    ]
                ],
                contentWorld: .page
            )
        } catch {
            reportFailure(.terminalEmulatorFailed)
        }
    }

    func focus() async {
        guard ready else { return }
        _ = try? await webView.callAsyncJavaScript(
            "CapsuleTerminal.focus()",
            contentWorld: .page
        )
    }

    fileprivate func receive(_ body: Any) {
        do {
            let event = try decoder.decode(body)
            switch event {
            case .ready:
                ready = true
                onEvent(.ready)
            case .acknowledged(let token):
                try outputGate.acknowledge(token: token)
                onEvent(.acknowledged(token))
            case .input(let bytes):
                onEvent(.input(bytes))
            case .resize(let size):
                onEvent(.resize(size))
            case .paste(let candidate):
                onEvent(.paste(candidate))
            case .scrollbackTruncated:
                isScrollbackTruncated = true
                onEvent(.scrollbackTruncated)
            }
        } catch let error as CapsuleError {
            reportFailure(error)
        } catch {
            reportFailure(.invalidTerminalBridgeMessage)
        }
    }

    private func waitForAcknowledgement(_ token: UInt64) async throws {
        for _ in 0..<3_000 {
            if let failure { throw failure }
            if outputGate.pendingToken == nil { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        throw CapsuleError.operationTimedOut
    }

    private func reportFailure(_ error: CapsuleError) {
        guard !isDisposing, failure == nil else { return }
        failure = error
        outputGate = TerminalEmulatorOutputGate(
            maximumChunkBytes: maximumChunkBytes
        )
        onEvent(.failed(error))
    }

    private func exactInteger(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        guard double.rounded() == double else { return nil }
        return Int(double)
    }
}

@MainActor
private final class TerminalBridgeHandler: NSObject,
    WKScriptMessageHandlerWithReply {
    weak var owner: TerminalEmulatorAdapter?

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        owner?.receive(message.body)
        return (nil, nil)
    }
}

extension TerminalEmulatorAdapter: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        didFinish navigation: WKNavigation!
    ) {
        guard webView.url?.standardizedFileURL
                == resources.page.standardizedFileURL else { return }
        Task { await startBridge() }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        let url = navigationAction.request.url?.standardizedFileURL
        let targetsInitialPage = navigationAction.targetFrame == nil
            && webView.url == nil
        let targetsMainFrame = navigationAction.targetFrame?.isMainFrame == true
        let allowed = url == resources.page.standardizedFileURL
            && (targetsMainFrame || targetsInitialPage)
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        reportFailure(.terminalEmulatorFailed)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        reportFailure(.terminalEmulatorFailed)
    }
}

extension TerminalEmulatorAdapter: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        nil
    }
}
