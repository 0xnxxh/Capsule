import CapsuleCore
import SwiftUI
import WebKit

struct TerminalView: View {
    let model: AppModel
    @Bindable private var terminalState: TerminalFeatureState

    init(model: AppModel) {
        self.model = model
        self._terminalState = Bindable(model.terminalState)
    }

    var body: some View {
        if let presentation = terminalState.presentation {
            TerminalSessionView(model: model, presentation: presentation)
        } else {
            EmptyView()
        }
    }
}

private struct TerminalSessionView: View {
    let model: AppModel
    @Bindable private var terminalState: TerminalFeatureState
    @Bindable private var securityState: SecurityPromptFeatureState
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    let presentation: TerminalPresentation

    init(model: AppModel, presentation: TerminalPresentation) {
        self.model = model
        self.presentation = presentation
        self._terminalState = Bindable(model.terminalState)
        self._securityState = Bindable(model.securityState)
    }

    private var showsReview: Bool {
        presentation.pasteCandidate != nil
            || presentation.handoffConfirmationRequested
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider().overlay(theme.palette.subtleBorder.color)
            bodyContent
            Divider().overlay(theme.palette.subtleBorder.color)
            footer
        }
        .background(theme.palette.mainBackground.color)
        .frame(minWidth: 760, minHeight: 520)
        .accessibilityHidden(showsReview)
        .accessibilityIdentifier("terminal.workspace")
        .overlay {
            if let candidate = presentation.pasteCandidate {
                pasteReview(candidate)
            } else if presentation.handoffConfirmationRequested {
                handoffReview
            }
        }
        .sheet(
            isPresented: Binding(
                get: { terminalState.securityPrompt != nil },
                set: { if !$0 { model.abortTerminalSecurityPrompt() } }
            )
        ) {
            Group {
                switch terminalState.securityPrompt {
                case .trust?:
                    if let trust = securityState.pendingTrust {
                        KnownHostSheet(model: model, trust: trust)
                    }
                case .passphrase?:
                    PassphraseSheet(model: model)
                case nil:
                    EmptyView()
                }
            }
            .environment(\.locale, locale)
        }
        .capsuleErrorOverlay(message: $securityState.alertMessage)
    }

    private var toolbar: some View {
        HStack(spacing: CapsuleSpacing.md) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                HStack(spacing: CapsuleSpacing.sm) {
                    StatusPill(text: stateLabel, kind: stateKind)
                    Text(presentation.request.host.name)
                        .font(CapsuleTypography.sectionTitle)
                        .foregroundStyle(theme.palette.primaryText.color)
                }
                Text(
                    CapsuleCopy.formatted(
                        "terminal.identity.format",
                        locale: locale,
                        address,
                        presentation.request.terminalType,
                        presentation.currentSize.columns,
                        presentation.currentSize.rows
                    )
                )
                .font(CapsuleTypography.mono)
                .foregroundStyle(theme.palette.secondaryText.color)
                .lineLimit(1)
            }
            Spacer()
            Button(copy("terminal.handoff.action"), systemImage: "arrow.up.forward.app") {
                model.requestTerminalHandoff()
            }
            .buttonStyle(.capsuleSecondary)
            .help(copy("terminal.handoff.boundary"))
            .accessibilityIdentifier("terminal.handoff")
            if presentation.canDisconnect {
                Button(copy("terminal.disconnect"), systemImage: "xmark.circle") {
                    Task { await model.disconnectTerminal() }
                }
                .buttonStyle(.capsuleDanger)
                .accessibilityIdentifier("terminal.disconnect")
            }
            if presentation.isTerminal {
                Button(copy("terminal.reconnect"), systemImage: "arrow.clockwise") {
                    Task { await model.reconnectTerminal() }
                }
                .buttonStyle(.capsulePrimary)
                .accessibilityIdentifier("terminal.reconnect")
                Button(copy("common.close")) {
                    Task { await model.dismissTerminal() }
                }
                .buttonStyle(.capsuleSecondary)
                .accessibilityIdentifier("terminal.close")
            }
        }
        .padding(.horizontal, CapsuleSpacing.md)
        .frame(minHeight: 72)
    }

    @ViewBuilder
    private var bodyContent: some View {
        ZStack(alignment: .top) {
            if presentation.startFailure != nil {
                TerminalOutcomeView(presentation: presentation)
            } else if let adapter = model.terminalAdapter,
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
                        Task { await model.resizeTerminalViewport(geometry.size) }
                    }
                    .onChange(of: geometry.size) { _, size in
                        Task { await model.resizeTerminalViewport(size) }
                    }
                }
            } else if presentation.outcome != nil
                        || presentation.emulatorFailure != nil {
                TerminalOutcomeView(presentation: presentation)
            } else {
                SurfacePanel {
                    HStack(spacing: CapsuleSpacing.sm) {
                        ProgressView().controlSize(.small)
                        VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                            Text(stateLabel).font(CapsuleTypography.sectionTitle)
                            Text(copy("terminal.connecting.detail"))
                                .font(CapsuleTypography.caption)
                                .foregroundStyle(theme.palette.secondaryText.color)
                        }
                    }
                }
                .frame(maxWidth: 460)
                .padding(CapsuleSpacing.xl)
            }

            if presentation.isScrollbackTruncated {
                Label(
                    copy("terminal.truncated"),
                    systemImage: "text.badge.minus"
                )
                .font(CapsuleTypography.caption)
                .foregroundStyle(theme.palette.warning.color)
                .padding(.horizontal, CapsuleSpacing.sm)
                .padding(.vertical, CapsuleSpacing.xs)
                .background(
                    theme.palette.warning.color.opacity(0.16),
                    in: Capsule()
                )
                .padding(CapsuleSpacing.sm)
                .accessibilityIdentifier("terminal.truncated")
            }
        }
        .background(terminalBackground)
    }

    private var footer: some View {
        HStack(spacing: CapsuleSpacing.md) {
            Label(copy("terminal.privacy"), systemImage: "eye.slash")
            Spacer()
            Text(
                CapsuleCopy.formatted(
                    "terminal.footer.format",
                    locale: locale,
                    presentation.request.encoding.rawValue.uppercased(),
                    presentation.request.terminalType
                )
            )
            Label(copy("terminal.paste.enabled"), systemImage: "checkmark.shield")
        }
        .font(CapsuleTypography.caption)
        .foregroundStyle(theme.palette.secondaryText.color)
        .padding(.horizontal, CapsuleSpacing.md)
        .frame(minHeight: 48)
    }

    private func pasteReview(_ candidate: TerminalPasteCandidate) -> some View {
        let facts = TerminalPasteReviewFacts(candidate: candidate)
        return reviewScrim(identifier: "terminal.paste.review") {
            CapsuleModal {
                CapsuleSectionHeader(
                    title: copy("terminal.paste.title"),
                    detail: copy("terminal.paste.detail")
                )
            } bodyContent: {
                VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                    HStack(spacing: CapsuleSpacing.sm) {
                        reviewFact("terminal.paste.bytes", String(facts.byteCount))
                        reviewFact("terminal.paste.lines", String(facts.lineCount))
                        reviewFact("terminal.paste.controls", String(facts.controlByteCount))
                        reviewFact("terminal.paste.escape", yesNo(facts.containsEscape))
                        reviewFact("terminal.paste.nul", yesNo(facts.containsNUL))
                    }
                    SurfacePanel(padding: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(copy("terminal.paste.preview"))
                                .font(CapsuleTypography.caption.weight(.semibold))
                                .padding(CapsuleSpacing.sm)
                            Divider().overlay(theme.palette.subtleBorder.color)
                            ScrollView([.horizontal, .vertical]) {
                                Text(facts.preview)
                                    .font(CapsuleTypography.mono)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(minHeight: 120, maxHeight: 220)
                            .padding(CapsuleSpacing.md)
                        }
                    }
                    Label(
                        copy("terminal.paste.warning"),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.warning.color)
                }
            } footer: {
                HStack {
                    Button(copy("common.cancel")) { model.rejectTerminalPaste() }
                        .buttonStyle(.capsuleSecondary)
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(copy("terminal.paste.confirm"), systemImage: "doc.on.clipboard") {
                        Task { await model.confirmTerminalPaste() }
                    }
                    .buttonStyle(.capsulePrimary)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .frame(width: 680, height: 520)
            .onExitCommand { model.rejectTerminalPaste() }
        }
    }

    private var handoffReview: some View {
        reviewScrim(identifier: "terminal.handoff.review") {
            CapsuleModal {
                CapsuleSectionHeader(
                    title: copy("terminal.handoff.title"),
                    detail: copy("terminal.handoff.detail")
                )
            } bodyContent: {
                SurfacePanel {
                    HStack(alignment: .top, spacing: CapsuleSpacing.md) {
                        Image(systemName: "shield.checkered")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(theme.palette.accent.color)
                        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                            Text(copy("terminal.handoff.safe"))
                                .font(CapsuleTypography.sectionTitle)
                            Text(copy("terminal.handoff.boundary"))
                                .font(CapsuleTypography.body)
                                .foregroundStyle(theme.palette.secondaryText.color)
                            Text(address)
                                .font(CapsuleTypography.mono)
                                .textSelection(.enabled)
                        }
                    }
                }
            } footer: {
                HStack {
                    Button(copy("common.cancel")) {
                        terminalState.presentation?.handoffConfirmationRequested = false
                    }
                    .buttonStyle(.capsuleSecondary)
                    .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(copy("terminal.handoff.continue"), systemImage: "arrow.up.forward.app") {
                        model.performTerminalHandoff()
                    }
                    .buttonStyle(.capsulePrimary)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .frame(width: 600, height: 360)
            .onExitCommand {
                terminalState.presentation?.handoffConfirmationRequested = false
            }
        }
    }

    private func reviewScrim<Content: View>(
        identifier: String,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        CapsuleModalScrim(opacity: 0.6, identifier: identifier) {
            content()
        }
    }

    private func reviewFact(_ key: String, _ value: String) -> some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(copy(key))
                    .font(CapsuleTypography.metadata.weight(.semibold))
                    .foregroundStyle(theme.palette.tertiaryText.color)
                Text(value).font(CapsuleTypography.mono)
            }
        }
    }

    private func yesNo(_ value: Bool) -> String {
        copy(value ? "common.yes" : "common.no")
    }

    private var terminalBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.067, green: 0.075, blue: 0.094)
            : Color(red: 0.965, green: 0.97, blue: 0.975)
    }

    private var address: String {
        let host = presentation.request.host
        return "\(host.username)@\(host.hostname):\(host.port)"
    }

    private var stateLabel: String {
        switch presentation.state {
        case .idle: copy("terminal.state.idle")
        case .connecting: copy("terminal.state.connecting")
        case .awaitingTrust: copy("terminal.state.awaitingTrust")
        case .awaitingCredential: copy("terminal.state.awaitingCredential")
        case .allocatingPTY: copy("terminal.state.allocatingPTY")
        case .active: copy("terminal.state.active")
        case .closing: copy("terminal.state.closing")
        case .closed: copy("terminal.state.closed")
        case .failed: copy("terminal.state.failed")
        }
    }

    private var stateKind: CapsuleStatusKind {
        switch presentation.state {
        case .active: .healthy
        case .closed: .neutral
        case .failed: .danger
        case .awaitingTrust, .awaitingCredential: .warning
        case .idle, .connecting, .allocatingPTY, .closing: .info
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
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
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let presentation: TerminalPresentation

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                CapsuleSectionHeader(
                    title: copy("terminal.outcome.title"),
                    detail: copy("terminal.outcome.detail")
                ) {
                    StatusPill(
                        text: failure == nil
                            ? copy("terminal.outcome.closed")
                            : copy("terminal.outcome.failed"),
                        kind: failure == nil ? .neutral : .danger
                    )
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 180), spacing: CapsuleSpacing.sm)],
                    spacing: CapsuleSpacing.sm
                ) {
                    fact("terminal.outcome.termination", termination)
                    fact("terminal.outcome.exit", exitStatus)
                    fact("terminal.outcome.duration", duration)
                    fact("terminal.outcome.failure", failureCategory)
                    fact(
                        "terminal.outcome.history",
                        presentation.isScrollbackTruncated
                            ? copy("terminal.outcome.history.truncated")
                            : copy("terminal.outcome.history.notPersisted")
                    )
                }
                if let failure {
                    FailurePanel(
                        category: copy("terminal.outcome.failed"),
                        summary: failure.error.localizedDescription,
                        evidence: failure.failure.rawValue,
                        recovery: copy("terminal.outcome.recovery"),
                        retry: nil
                    )
                }
                if presentation.outcome?.auditPersistenceFailed == true {
                    Label(
                        copy("terminal.outcome.auditWarning"),
                        systemImage: "externaldrive.badge.exclamationmark"
                    )
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.warning.color)
                }
                if let error = presentation.startFailure {
                    FailurePanel(
                        category: copy("terminal.outcome.failed"),
                        summary: error.localizedDescription,
                        evidence: presentationFailureCategory,
                        recovery: copy("terminal.outcome.recovery"),
                        retry: nil
                    )
                }
                if presentation.outcome == nil,
                   let error = presentation.emulatorFailure {
                    FailurePanel(
                        category: copy("terminal.outcome.emulatorFailure"),
                        summary: error.localizedDescription,
                        evidence: nil,
                        recovery: copy("terminal.outcome.recovery"),
                        retry: nil
                    )
                }
            }
            .padding(CapsuleSpacing.xl)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .accessibilityIdentifier("terminal.outcome")
    }

    private func fact(_ key: String, _ value: String) -> some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(copy(key))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Text(value)
                    .font(CapsuleTypography.mono)
                    .foregroundStyle(theme.palette.primaryText.color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
        (result?.exitStatus ?? failure?.exitStatus).map(String.init)
            ?? copy("terminal.outcome.notProvided")
    }

    private var duration: String {
        let milliseconds = result?.durationMilliseconds
            ?? failure?.durationMilliseconds
            ?? 0
        return Duration.seconds(milliseconds / 1_000).formatted()
    }

    private var failureCategory: String {
        guard let failure else { return copy("common.none") }
        return copy(failure.failure.copyKey)
    }

    private var presentationFailureCategory: String? {
        guard case .failed(let failure) = presentation.state else { return nil }
        return failure.rawValue
    }

    private func format(_ reason: SSHTerminalTerminationReason?) -> String {
        switch reason {
        case .localClose: copy("terminal.termination.localClose")
        case .localCancel: copy("terminal.termination.localCancel")
        case .remoteExit: copy("terminal.termination.remoteExit")
        case .networkDisconnect: copy("terminal.termination.networkDisconnect")
        case .keepaliveFailure: copy("terminal.termination.keepaliveFailure")
        case .failed: copy("terminal.termination.failed")
        case nil: copy("common.unknown")
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
