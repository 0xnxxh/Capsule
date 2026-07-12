import CapsuleCore
import SwiftUI

struct RemoteCommandView: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host
    @State private var source: RemoteCommandSourceOption = .manual
    @State private var manualCommand = ""
    @State private var selectedSnippetID: UUID?
    @State private var values: [String: String] = [:]
    @State private var timeoutSeconds = RemoteCommandPolicy.defaultTimeoutSeconds
    @State private var pendingRequest: RemoteCommandExecutionRequest?

    private var compatibleSnippets: [CommandSnippet] {
        model.document.commandSnippets
            .filter { $0.allowedEnvironments.contains(host.environment) }
            .sorted { $0.name < $1.name }
    }

    private var selectedSnippet: CommandSnippet? {
        compatibleSnippets.first { $0.id == selectedSnippetID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
            CapsuleSectionHeader(
                title: copy("command.title"),
                detail: copy("command.detail")
            )
            composer
            if let presentation = model.remoteCommandPresentation(for: host.id) {
                RemoteCommandResultView(presentation: presentation)
            }
        }
        .accessibilityIdentifier("command.composer")
        .sheet(
            isPresented: Binding(
                get: { pendingRequest != nil },
                set: { if !$0 { pendingRequest = nil } }
            )
        ) {
            if let pendingRequest {
                RemoteCommandPreviewSheet(
                    model: model,
                    request: pendingRequest,
                    dismissAction: { self.pendingRequest = nil }
                )
            }
        }
        .onAppear { selectFirstCompatibleSnippet() }
        .onChange(of: source) { _, _ in selectFirstCompatibleSnippet() }
        .onChange(of: selectedSnippetID) { _, _ in resetValues() }
        .onChange(of: host.id) { _, _ in
            pendingRequest = nil
            resetValues()
        }
        .capsuleErrorOverlay(message: $model.alertMessage)
    }

    private var composer: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                HStack(alignment: .center, spacing: CapsuleSpacing.md) {
                    CapsuleSegmentedControl(selection: $source) {
                        copy($0.copyKey)
                    }
                    .accessibilityIdentifier("command.source")
                    Spacer()
                    Label(
                        copy("command.risk.derived"),
                        systemImage: "shield.checkered"
                    )
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
                }

                if source == .manual {
                    CapsuleField(
                        label: copy("command.field.command"),
                        hint: copy("command.field.command.hint"),
                        error: nil
                    ) {
                        TextField(
                            copy("command.field.command.placeholder"),
                            text: $manualCommand,
                            axis: .vertical
                        )
                        .font(CapsuleTypography.mono)
                        .lineLimit(3...8)
                        .accessibilityIdentifier("command.manual")
                    }
                } else {
                    snippetForm
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: CapsuleSpacing.md) {
                        timeoutControl
                        outputPolicy
                    }
                    VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                        timeoutControl
                        outputPolicy
                    }
                }

                Divider().overlay(theme.palette.subtleBorder.color)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: CapsuleSpacing.md) {
                        secretBoundary
                        Spacer(minLength: CapsuleSpacing.sm)
                        commandAction
                    }
                    VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                        secretBoundary
                        HStack {
                            Spacer()
                            commandAction
                        }
                    }
                }
            }
        }
    }

    private var secretBoundary: some View {
        Label(
            copy("command.secret.boundary"),
            systemImage: "lock.shield"
        )
        .font(CapsuleTypography.caption)
        .foregroundStyle(theme.palette.secondaryText.color)
    }

    @ViewBuilder
    private var commandAction: some View {
        if isRunning {
            Button(copy("command.cancel")) {
                Task { await model.cancelActiveRemoteCommand() }
            }
            .buttonStyle(.capsuleDanger)
            .accessibilityIdentifier("command.cancel")
        } else {
            Button(copy("command.preview"), systemImage: "shield.checkered") {
                preparePreview()
            }
            .buttonStyle(.capsulePrimary)
            .disabled(!canPreview)
            .accessibilityIdentifier("command.preview")
        }
    }

    @ViewBuilder
    private var snippetForm: some View {
        if compatibleSnippets.isEmpty {
            CapsuleEmptyState(
                symbol: "nosign",
                title: copy("command.snippet.empty.title"),
                detail: CapsuleCopy.formatted(
                    "command.snippet.empty.detail",
                    locale: locale,
                    copy("host.environment.\(host.environment.rawValue)")
                ),
                actionTitle: nil,
                action: nil
            )
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("command.snippet.empty")
        } else if let snippet = selectedSnippet {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                    Text(copy("command.snippet.select"))
                        .font(CapsuleTypography.label)
                    CapsuleSelect(
                        label: copy("command.snippet.select"),
                        selection: selectedSnippetSelection,
                        options: compatibleSnippets.map(\.id),
                        optionLabel: snippetLabel
                    )
                    .accessibilityIdentifier("command.snippet.select")
                }
                HStack {
                    Text(snippet.summary)
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                    Spacer()
                    StatusPill(
                        text: riskLabel(snippet.riskLevel),
                        kind: riskKind(snippet.riskLevel)
                    )
                }
                ForEach(snippet.variables, id: \.key) { variable in
                    CommandSnippetValueField(
                        variable: variable,
                        value: valueBinding(for: variable)
                    )
                }
            }
        }
    }

    private var timeoutControl: some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                Text(copy("command.timeout"))
                    .font(CapsuleTypography.label)
                HStack(spacing: CapsuleSpacing.sm) {
                    CapsuleIconButton(
                        symbol: "minus",
                        label: copy("command.timeout.decrease"),
                        help: copy("command.timeout.decrease"),
                        identifier: "command.timeout.decrease",
                        action: { adjustTimeout(by: -30) }
                    )
                    .disabled(timeoutSeconds == RemoteCommandPolicy.timeoutRange.lowerBound)
                    Text(
                        CapsuleCopy.formatted(
                            "command.timeout.format",
                            locale: locale,
                            timeoutSeconds
                        )
                    )
                    .font(CapsuleTypography.mono)
                    .frame(minWidth: 92)
                    CapsuleIconButton(
                        symbol: "plus",
                        label: copy("command.timeout.increase"),
                        help: copy("command.timeout.increase"),
                        identifier: "command.timeout.increase",
                        action: { adjustTimeout(by: 30) }
                    )
                    .disabled(timeoutSeconds == RemoteCommandPolicy.timeoutRange.upperBound)
                }
            }
        }
        .frame(maxWidth: 260)
    }

    private var outputPolicy: some View {
        let facts = RemoteCommandOutputLimitFacts(policy: .standard)
        return SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                Text(copy("command.outputPolicy"))
                    .font(CapsuleTypography.label)
                HStack(spacing: CapsuleSpacing.md) {
                    policyFact("stdout", facts.standardOutput)
                    policyFact("stderr", facts.standardError)
                    policyFact(copy("command.output.combined"), facts.combined)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func policyFact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
            Text(label)
                .font(CapsuleTypography.metadata.weight(.semibold))
                .foregroundStyle(theme.palette.tertiaryText.color)
            Text(value)
                .font(CapsuleTypography.mono)
                .foregroundStyle(theme.palette.primaryText.color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var canPreview: Bool {
        guard model.vaultState == .unlocked, !isRunning else { return false }
        return switch source {
        case .manual: !manualCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .snippet: selectedSnippet != nil
        }
    }

    private var isRunning: Bool {
        model.activeRemoteCommandRequest?.host.id == host.id
    }

    private var selectedSnippetSelection: Binding<UUID> {
        Binding(
            get: { selectedSnippetID ?? compatibleSnippets[0].id },
            set: { selectedSnippetID = $0 }
        )
    }

    private func preparePreview() {
        do {
            let request: RemoteCommandExecutionRequest
            switch source {
            case .manual:
                request = try RemoteCommandRequestFactory.makeManualRequest(
                    host: host,
                    command: manualCommand,
                    timeoutSeconds: timeoutSeconds,
                    outputPolicy: .standard
                )
            case .snippet:
                guard let snippet = selectedSnippet else {
                    throw CapsuleError.commandSnippetMissing
                }
                request = try RemoteCommandRequestFactory.makeSnippetRequest(
                    host: host,
                    snippet: snippet,
                    values: values,
                    timeoutSeconds: timeoutSeconds,
                    outputPolicy: .standard
                )
                clearSecretValues(in: snippet)
            }
            pendingRequest = RemoteCommandPreview(request: request).request
        } catch {
            model.show(error)
        }
    }

    private func selectFirstCompatibleSnippet() {
        guard source == .snippet else { return }
        if !compatibleSnippets.contains(where: { $0.id == selectedSnippetID }) {
            selectedSnippetID = compatibleSnippets.first?.id
        }
    }

    private func resetValues() { values = [:] }

    private func valueBinding(for variable: CommandSnippetVariable) -> Binding<String> {
        Binding(
            get: { values[variable.key] ?? variable.defaultValue ?? "" },
            set: { values[variable.key] = $0 }
        )
    }

    private func clearSecretValues(in snippet: CommandSnippet) {
        for variable in snippet.variables where variable.kind == .secret {
            values.removeValue(forKey: variable.key)
        }
    }

    private func snippetLabel(_ id: UUID) -> String {
        guard let snippet = compatibleSnippets.first(where: { $0.id == id }) else {
            return copy("common.missing")
        }
        return "\(snippet.name) · \(riskLabel(snippet.riskLevel))"
    }

    private func adjustTimeout(by delta: Int) {
        timeoutSeconds = min(
            RemoteCommandPolicy.timeoutRange.upperBound,
            max(RemoteCommandPolicy.timeoutRange.lowerBound, timeoutSeconds + delta)
        )
    }

    private func riskLabel(_ risk: CommandRiskLevel) -> String {
        copy("command.risk.\(risk.rawValue)")
    }

    private func riskKind(_ risk: CommandRiskLevel) -> CapsuleStatusKind {
        switch risk {
        case .low: .healthy
        case .medium: .warning
        case .high: .danger
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct CommandSnippetValueField: View {
    @Environment(\.locale) private var locale
    let variable: CommandSnippetVariable
    @Binding var value: String

    var body: some View {
        switch variable.kind {
        case .secret:
            CapsuleField(label: label, hint: copy("command.variable.secret.hint"), error: nil) {
                SecureField("", text: $value)
                    .accessibilityIdentifier("command.variable.\(variable.key)")
            }
        case .boolean:
            select(options: ["false", "true"]) { option in
                copy(option == "true" ? "common.on" : "common.off")
            }
        case .choice:
            select(options: variable.options) { $0 }
        case .integer:
            CapsuleField(label: label, hint: nil, error: nil) {
                TextField("", text: $value)
                    .font(CapsuleTypography.mono)
                    .accessibilityIdentifier("command.variable.\(variable.key)")
            }
        case .text:
            CapsuleField(label: label, hint: nil, error: nil) {
                TextField("", text: $value)
                    .accessibilityIdentifier("command.variable.\(variable.key)")
            }
        }
    }

    private func select(
        options: [String],
        label: @escaping (String) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            Text(self.label).font(CapsuleTypography.label)
            CapsuleSelect(
                label: self.label,
                selection: $value,
                options: options,
                optionLabel: label
            )
            .accessibilityIdentifier("command.variable.\(variable.key)")
        }
        .onAppear {
            if !options.contains(value), let first = options.first { value = first }
        }
    }

    private var label: String {
        variable.required
            ? CapsuleCopy.formatted(
                "command.variable.required.format",
                locale: locale,
                variable.label
            )
            : variable.label
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct RemoteCommandPreviewSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let request: RemoteCommandExecutionRequest
    let dismissAction: () -> Void
    @State private var primaryConfirmed = false
    @State private var elevatedConfirmed = false

    var body: some View {
        CapsuleModal {
            CapsuleSectionHeader(
                title: copy("command.review.title"),
                detail: copy("command.review.detail")
            )
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                summary
                executableRequest
                policySummary
                CapsuleToggle(
                    isOn: $primaryConfirmed,
                    label: copy("command.review.confirm"),
                    detail: copy("command.review.confirm.detail")
                )
                .accessibilityIdentifier("command.review.primary")
                if request.requiresElevatedConfirmation {
                    CapsuleToggle(
                        isOn: $elevatedConfirmed,
                        label: copy(
                            request.host.environment == .production
                                ? "command.review.elevated.production"
                                : "command.review.elevated.high"
                        ),
                        detail: copy("command.review.elevated.detail")
                    )
                    .accessibilityIdentifier("command.review.elevated")
                }
            }
        } footer: {
            HStack {
                Button(copy("common.cancel"), action: dismissAction)
                    .buttonStyle(.capsuleSecondary)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(copy("command.review.execute"), systemImage: "play.fill") {
                    execute()
                }
                .buttonStyle(
                    request.requiresElevatedConfirmation
                        ? .capsuleDanger
                        : .capsulePrimary
                )
                .keyboardShortcut(.defaultAction)
                .disabled(
                    !primaryConfirmed
                        || request.requiresElevatedConfirmation && !elevatedConfirmed
                )
                .accessibilityIdentifier("command.review.execute")
            }
        }
        .frame(width: 720, height: 620)
        .interactiveDismissDisabled()
        .onExitCommand(perform: dismissAction)
        .accessibilityIdentifier("command.review")
        .capsuleErrorOverlay(message: $model.alertMessage)
    }

    private var summary: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 130), spacing: CapsuleSpacing.sm)],
            spacing: CapsuleSpacing.sm
        ) {
            fact("command.review.host", "\(request.host.name)\n\(request.host.username)@\(request.host.hostname):\(request.host.port)")
            fact("command.review.environment", copy("host.environment.\(request.host.environment.rawValue)"))
            fact("command.review.risk", copy("command.risk.\(request.riskLevel.rawValue)"))
            fact(
                "command.review.timeout",
                CapsuleCopy.formatted(
                    "command.timeout.format",
                    locale: locale,
                    request.timeoutSeconds
                )
            )
        }
    }

    private func fact(_ key: String, _ value: String) -> some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(copy(key).uppercased(with: locale))
                    .font(CapsuleTypography.metadata.weight(.semibold))
                    .foregroundStyle(theme.palette.tertiaryText.color)
                Text(value)
                    .font(CapsuleTypography.mono)
                    .foregroundStyle(theme.palette.primaryText.color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var executableRequest: some View {
        SurfacePanel(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(copy("command.review.executable"))
                    .font(CapsuleTypography.caption.weight(.semibold))
                    .foregroundStyle(theme.palette.secondaryText.color)
                    .padding(CapsuleSpacing.sm)
                Divider().overlay(theme.palette.subtleBorder.color)
                Text(request.displayCommand)
                    .font(CapsuleTypography.mono)
                    .foregroundStyle(theme.palette.primaryText.color)
                    .textSelection(.enabled)
                    .padding(CapsuleSpacing.md)
                    .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
            }
        }
    }

    private var policySummary: some View {
        let facts = RemoteCommandOutputLimitFacts(policy: request.outputPolicy)
        return HStack(spacing: CapsuleSpacing.sm) {
            policyFact("stdout", facts.standardOutput)
            policyFact("stderr", facts.standardError)
            policyFact(copy("command.output.combined"), facts.combined)
        }
    }

    private func policyFact(_ label: String, _ value: String) -> some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            HStack {
                Text(label).font(CapsuleTypography.caption.weight(.semibold))
                Spacer()
                Text(value).font(CapsuleTypography.mono)
            }
        }
    }

    private func execute() {
        let confirmation = RemoteCommandConfirmation(
            previewConfirmed: primaryConfirmed,
            elevatedConfirmed: elevatedConfirmed
        )
        dismissAction()
        Task {
            await model.submitRemoteCommand(request, confirmation: confirmation)
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct RemoteCommandResultView: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let presentation: RemoteCommandPresentation

    var body: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("command.result.title"),
                    detail: presentation.displayCommand
                ) {
                    StatusPill(text: title, kind: statusKind)
                }
                if case .running = presentation.state {
                    HStack(spacing: CapsuleSpacing.sm) {
                        ProgressView().controlSize(.small)
                        Text(copy("command.result.running"))
                            .font(CapsuleTypography.caption)
                            .foregroundStyle(theme.palette.secondaryText.color)
                    }
                }
                if presentation.auditPersistenceFailed {
                    Label(
                        copy("command.result.auditWarning"),
                        systemImage: "externaldrive.badge.exclamationmark"
                    )
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.warning.color)
                }
                switch presentation.state {
                case .running:
                    EmptyView()
                case .succeeded(let result):
                    resultContent(result)
                case .failed(let error):
                    FailurePanel(
                        category: copy("command.failure.title"),
                        summary: error.localizedDescription,
                        evidence: error.remoteCommandFailureCategory.rawValue,
                        recovery: copy("command.failure.recovery"),
                        retry: nil
                    )
                    if case .remoteCommandRemoteExit(let result) = error {
                        resultContent(result)
                    }
                }
            }
        }
        .accessibilityIdentifier("command.result")
    }

    @ViewBuilder
    private func resultContent(_ result: RemoteCommandResult) -> some View {
        HStack(spacing: CapsuleSpacing.md) {
            resultFact("command.result.exit", String(result.exitStatus))
            resultFact(
                "command.result.duration",
                CapsuleCopy.formatted(
                    "command.result.duration.format",
                    locale: locale,
                    result.durationMilliseconds
                )
            )
        }
        output(title: "stdout", text: result.standardOutput)
            .accessibilityIdentifier("command.result.stdout")
        output(title: "stderr", text: result.standardError)
            .accessibilityIdentifier("command.result.stderr")
    }

    private func resultFact(_ key: String, _ value: String) -> some View {
        HStack(spacing: CapsuleSpacing.xs) {
            Text(copy(key))
                .font(CapsuleTypography.caption)
                .foregroundStyle(theme.palette.secondaryText.color)
            Text(value).font(CapsuleTypography.mono)
        }
    }

    private func output(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            Text(title)
                .font(CapsuleTypography.caption.weight(.semibold))
                .foregroundStyle(theme.palette.secondaryText.color)
            ScrollView([.horizontal, .vertical]) {
                Text(text.isEmpty ? copy("command.result.empty") : text)
                    .font(CapsuleTypography.mono)
                    .foregroundStyle(theme.palette.primaryText.color)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 54, maxHeight: 180)
            .padding(CapsuleSpacing.sm)
            .background(
                theme.palette.raisedBackground.color,
                in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
            )
            .overlay {
                RoundedRectangle(cornerRadius: CapsuleRadius.control)
                    .stroke(theme.palette.subtleBorder.color)
            }
        }
    }

    private var title: String {
        switch presentation.state {
        case .running: copy("command.state.running")
        case .succeeded: copy("command.state.succeeded")
        case .failed(let error):
            error == .operationCancelled
                ? copy("command.state.cancelled")
                : copy("command.state.failed")
        }
    }

    private var statusKind: CapsuleStatusKind {
        switch presentation.state {
        case .running: .warning
        case .succeeded: .healthy
        case .failed(let error): error == .operationCancelled ? .neutral : .danger
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
