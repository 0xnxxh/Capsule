import CapsuleCore
import SwiftUI
import WebKit

struct TerminalView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if let presentation = model.terminalPresentation {
            TerminalSessionView(
                model: model,
                presentation: presentation
            )
        } else {
            EmptyView()
        }
    }
}

private struct TerminalSessionView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    let presentation: TerminalPresentation

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            bodyContent
            Divider()
            footer
        }
        .background(Theme.canvas)
        .frame(minWidth: 760, minHeight: 520)
        .confirmationDialog(
            "Paste into SSH Terminal?",
            isPresented: Binding(
                get: { model.terminalPresentation?.pasteCandidate != nil },
                set: { if !$0 { model.rejectTerminalPaste() } }
            ),
            titleVisibility: .visible
        ) {
            Button("Paste Exact Bytes") {
                Task { await model.confirmTerminalPaste() }
            }
            Button("Cancel", role: .cancel) { model.rejectTerminalPaste() }
        } message: {
            Text(pasteMessage)
        }
        .confirmationDialog(
            "Open in Terminal.app?",
            isPresented: Binding(
                get: {
                    model.terminalPresentation?.handoffConfirmationRequested
                        == true
                },
                set: {
                    if !$0 {
                        model.terminalPresentation?
                            .handoffConfirmationRequested = false
                    }
                }
            )
        ) {
            Button("Open in Terminal.app") {
                model.performTerminalHandoff()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(TerminalHandoff.boundaryWarning)
        }
        .sheet(
            isPresented: Binding(
                get: { model.terminalSecurityPrompt != nil },
                set: { if !$0 { model.abortTerminalSecurityPrompt() } }
            )
        ) {
            switch model.terminalSecurityPrompt {
            case .trust?:
                if let trust = model.pendingTrust {
                    KnownHostSheet(model: model, trust: trust)
                }
            case .passphrase?:
                PassphraseSheet(model: model)
            case nil:
                EmptyView()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(presentation.request.host.name)
                    .font(.headline)
                Text(address)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Label(stateLabel, systemImage: stateSymbol)
                    .foregroundStyle(stateColor)
                Text(presentation.request.id.uuidString)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 66)
    }

    @ViewBuilder
    private var bodyContent: some View {
        ZStack(alignment: .top) {
            if let adapter = model.terminalAdapter,
               presentation.outcome == nil {
                GeometryReader { geometry in
                    TerminalWebView(
                        adapter: adapter,
                        theme: TerminalTheme(colorScheme: colorScheme),
                        onThemeFailure: {
                            await model.failTerminalPresentation(
                                .terminalEmulatorFailed
                            )
                        }
                    )
                        .onAppear {
                            Task {
                                await model.resizeTerminalViewport(
                                    geometry.size
                                )
                            }
                        }
                        .onChange(of: geometry.size) { _, size in
                            Task { await model.resizeTerminalViewport(size) }
                        }
                }
            } else if presentation.outcome != nil {
                TerminalOutcomeView(presentation: presentation)
            } else {
                ProgressView(stateLabel)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if presentation.isScrollbackTruncated {
                Label(
                    "Older terminal rows were evicted at the 5,000-line limit.",
                    systemImage: "text.badge.minus"
                )
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Theme.warning.opacity(0.18), in: Capsule())
                .padding(10)
            }
        }
        .background(Color(red: 0.067, green: 0.075, blue: 0.094))
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button("Open in Terminal.app", systemImage: "arrow.up.forward.app") {
                model.requestTerminalHandoff()
            }
            .help(TerminalHandoff.boundaryWarning)
            Spacer()
            if presentation.canDisconnect {
                Button("Disconnect", systemImage: "xmark.circle") {
                    Task { await model.disconnectTerminal() }
                }
            }
            if presentation.isTerminal {
                Button("Reconnect", systemImage: "arrow.clockwise") {
                    Task { await model.reconnectTerminal() }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                Button("Close") {
                    Task { await model.dismissTerminal() }
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
    }

    private var pasteMessage: String {
        guard let candidate = presentation.pasteCandidate else { return "" }
        let summary = candidate.summary
        return "\(summary.byteCount) bytes · \(summary.lineCount) lines · \(summary.controlByteCount) control bytes · ESC \(summary.containsEscape ? "yes" : "no") · NUL \(summary.containsNUL ? "yes" : "no")\n\n\(TerminalPastePreview.make(candidate))"
    }

    private var address: String {
        let host = presentation.request.host
        return "\(host.username)@\(host.hostname):\(host.port)"
    }

    private var stateLabel: String {
        switch presentation.state {
        case .idle: "Idle"
        case .connecting: "Connecting"
        case .awaitingTrust: "Awaiting trust"
        case .awaitingCredential: "Awaiting passphrase"
        case .allocatingPTY: "Allocating PTY"
        case .active: "Active"
        case .closing: "Closing"
        case .closed: "Closed"
        case .failed(let failure): "Failed: \(failure.rawValue)"
        }
    }

    private var stateSymbol: String {
        switch presentation.state {
        case .active: "terminal.fill"
        case .closed: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        default: "circle.dotted.circle"
        }
    }

    private var stateColor: Color {
        switch presentation.state {
        case .active, .closed: Theme.accent
        case .failed: Theme.danger
        default: Theme.warning
        }
    }
}

@MainActor
private struct TerminalWebView: NSViewRepresentable {
    let adapter: TerminalEmulatorAdapter
    let theme: TerminalTheme
    let onThemeFailure: @MainActor () async -> Void

    func makeNSView(context: Context) -> WKWebView {
        applyTheme()
        return adapter.webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        guard adapter.appliedTheme != theme else { return }
        applyTheme()
    }

    private func applyTheme() {
        Task { @MainActor in
            do {
                try await adapter.applyTheme(theme)
            } catch {
                await onThemeFailure()
            }
        }
    }
}

private struct TerminalOutcomeView: View {
    let presentation: TerminalPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("SSH Terminal ended", systemImage: "terminal")
                .font(.title3.weight(.semibold))
            LabeledContent("Termination", value: termination)
            LabeledContent("Exit status", value: exitStatus)
            LabeledContent("Duration", value: duration)
            LabeledContent("Failure category", value: failureCategory)
            LabeledContent(
                "Output history",
                value: presentation.isScrollbackTruncated
                    ? "Truncated at 5,000 rows"
                    : "Not persisted"
            )
            if presentation.outcome?.auditPersistenceFailed == true {
                Label(
                    "Terminal outcome completed, but its allowlisted Audit record could not be saved.",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(Theme.warning)
            }
            if let error = presentation.emulatorFailure {
                Text(error.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(Theme.danger)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var result: SSHTerminalResult? {
        guard case .completed(let result) = presentation.outcome?.terminal else {
            return nil
        }
        return result
    }

    private var failure: SSHTerminalFailureResult? {
        guard case .failed(let failure) = presentation.outcome?.terminal else {
            return nil
        }
        return failure
    }

    private var termination: String {
        format(result?.terminationReason ?? failure?.terminationReason)
    }

    private var exitStatus: String {
        (result?.exitStatus ?? failure?.exitStatus).map(String.init) ?? "Not provided"
    }

    private var duration: String {
        let milliseconds = result?.durationMilliseconds
            ?? failure?.durationMilliseconds
            ?? 0
        return Duration.seconds(milliseconds / 1_000).formatted()
    }

    private var failureCategory: String {
        failure?.failure.rawValue ?? "None"
    }

    private func format(_ reason: SSHTerminalTerminationReason?) -> String {
        switch reason {
        case .localClose: "Local close"
        case .localCancel: "Local cancel"
        case .remoteExit: "Remote exit"
        case .networkDisconnect: "Network disconnect"
        case .keepaliveFailure: "Keepalive failure"
        case .failed(let failure): "Failed: \(failure.rawValue)"
        case nil: "Unknown"
        }
    }
}
