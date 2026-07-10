import CapsuleCore
import SwiftUI

struct RemoteCommandView: View {
    @ObservedObject var model: AppModel
    let host: CapsuleCore.Host
    @State private var source: Source = .manual
    @State private var manualCommand = ""
    @State private var selectedSnippetID: UUID?
    @State private var values: [String: String] = [:]
    @State private var timeoutSeconds = RemoteCommandPolicy.defaultTimeoutSeconds
    @State private var pendingRequest: RemoteCommandExecutionRequest?

    private enum Source: String, CaseIterable {
        case manual = "Manual"
        case snippet = "Snippet"
    }

    private var compatibleSnippets: [CommandSnippet] {
        model.document.commandSnippets
            .filter { $0.allowedEnvironments.contains(host.environment) }
            .sorted { $0.name < $1.name }
    }

    private var selectedSnippet: CommandSnippet? {
        compatibleSnippets.first { $0.id == selectedSnippetID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Remote Command",
                subtitle: "One explicit SSH exec request; no PTY, background task, or sudo fallback"
            )
            Picker("Source", selection: $source) {
                ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if source == .manual {
                TextField("Command", text: $manualCommand, axis: .vertical)
                    .font(.system(.body, design: .monospaced))
                    .lineLimit(3...8)
            } else {
                snippetForm
            }
            Stepper(
                "Timeout: \(timeoutSeconds) seconds",
                value: $timeoutSeconds,
                in: RemoteCommandPolicy.timeoutRange
            )
            HStack {
                Text("Output: 1 MiB stdout · 1 MiB stderr · 2 MiB combined")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if isRunning {
                    Button("Cancel", role: .destructive) {
                        Task { await model.cancelActiveRemoteCommand() }
                    }
                } else {
                    Button("Preview") { preparePreview() }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .disabled(!canPreview)
                }
            }
            if let presentation = model.remoteCommandPresentation(for: host.id) {
                RemoteCommandResultView(presentation: presentation)
            }
        }
        .padding(16)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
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
    }

    @ViewBuilder
    private var snippetForm: some View {
        if compatibleSnippets.isEmpty {
            ContentUnavailableView(
                "No Compatible Snippets",
                systemImage: "nosign",
                description: Text("Create a Snippet that allows the \(host.environment.rawValue) environment.")
            )
            .frame(height: 140)
        } else {
            Picker("Snippet", selection: $selectedSnippetID) {
                ForEach(compatibleSnippets) { snippet in
                    Text("\(snippet.name) · \(snippet.riskLevel.rawValue)")
                        .tag(Optional(snippet.id))
                }
            }
            if let snippet = selectedSnippet {
                Text(snippet.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(snippet.variables, id: \.key) { variable in
                    CommandSnippetValueField(
                        variable: variable,
                        value: valueBinding(for: variable)
                    )
                }
            }
        }
    }

    private var canPreview: Bool {
        guard model.vaultState == .unlocked, !isRunning else { return false }
        return switch source {
        case .manual: !manualCommand.isEmpty
        case .snippet: selectedSnippet != nil
        }
    }

    private var isRunning: Bool {
        model.activeRemoteCommandRequest?.host.id == host.id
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

    private func resetValues() {
        values = [:]
    }

    private func valueBinding(
        for variable: CommandSnippetVariable
    ) -> Binding<String> {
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
}

private struct CommandSnippetValueField: View {
    let variable: CommandSnippetVariable
    @Binding var value: String

    var body: some View {
        switch variable.kind {
        case .secret:
            SecureField(label, text: $value)
        case .boolean:
            Picker(label, selection: $value) {
                Text("False").tag("false")
                Text("True").tag("true")
            }
        case .choice:
            Picker(label, selection: $value) {
                ForEach(variable.options, id: \.self) { Text($0).tag($0) }
            }
        case .integer:
            TextField(label, text: $value)
                .font(.system(.body, design: .monospaced))
        case .text:
            TextField(label, text: $value)
        }
    }

    private var label: String {
        variable.required ? "\(variable.label) (required)" : variable.label
    }
}

private struct RemoteCommandPreviewSheet: View {
    @ObservedObject var model: AppModel
    let request: RemoteCommandExecutionRequest
    let dismissAction: () -> Void
    @State private var primaryConfirmed = false
    @State private var elevatedConfirmed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Command Preview").font(.title3.weight(.semibold))
            Text("The immutable request below is the exact request Capsule will send.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Group {
                LabeledContent("Host", value: "\(request.host.username)@\(request.host.hostname):\(request.host.port)")
                LabeledContent("Environment", value: request.host.environment.rawValue)
                LabeledContent("Risk", value: request.riskLevel.rawValue)
                LabeledContent("Timeout", value: "\(request.timeoutSeconds) seconds")
                LabeledContent("Output policy", value: outputPolicy)
            }
            Text(request.displayCommand)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 6))
            Toggle("I reviewed this exact Host, command, timeout, and output policy.", isOn: $primaryConfirmed)
            if request.requiresElevatedConfirmation {
                Toggle(
                    request.host.environment == .production
                        ? "I confirm this elevated-risk command targets production."
                        : "I confirm this high-risk command.",
                    isOn: $elevatedConfirmed
                )
                .foregroundStyle(Theme.warning)
            }
            Spacer()
            HStack {
                Button("Cancel", role: .cancel, action: dismissAction)
                Spacer()
                Button("Execute") {
                    let confirmation = RemoteCommandConfirmation(
                        previewConfirmed: primaryConfirmed,
                        elevatedConfirmed: elevatedConfirmed
                    )
                    dismissAction()
                    Task {
                        await model.submitRemoteCommand(
                            request,
                            confirmation: confirmation
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(request.requiresElevatedConfirmation ? Theme.warning : Theme.accent)
                .disabled(
                    !primaryConfirmed
                        || request.requiresElevatedConfirmation && !elevatedConfirmed
                )
            }
        }
        .padding(22)
        .frame(width: 680, height: 520)
        .interactiveDismissDisabled()
    }

    private var outputPolicy: String {
        let policy = request.outputPolicy
        return "\(policy.maximumStandardOutputBytes) / \(policy.maximumStandardErrorBytes) / \(policy.maximumCombinedOutputBytes) bytes"
    }
}

private struct RemoteCommandResultView: View {
    let presentation: RemoteCommandPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Label(title, systemImage: icon)
                    .fontWeight(.semibold)
                    .foregroundStyle(color)
                Spacer()
                if case .running = presentation.state { ProgressView().controlSize(.small) }
            }
            if presentation.auditPersistenceFailed {
                Label(
                    "The remote outcome is shown, but terminal Audit persistence failed.",
                    systemImage: "externaldrive.badge.exclamationmark"
                )
                .font(.caption)
                .foregroundStyle(Theme.warning)
            }
            Text(presentation.displayCommand)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
            switch presentation.state {
            case .running:
                Text("Waiting for a bounded terminal result…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .succeeded(let result):
                resultContent(result)
            case .failed(let error):
                LabeledContent("Category", value: error.remoteCommandFailureCategory.rawValue)
                Text(error.localizedDescription).foregroundStyle(Theme.danger)
                if case .remoteCommandRemoteExit(let result) = error {
                    resultContent(result)
                }
            }
        }
    }

    @ViewBuilder
    private func resultContent(_ result: RemoteCommandResult) -> some View {
        HStack {
            LabeledContent("Exit", value: String(result.exitStatus))
            LabeledContent("Duration", value: String(format: "%.0f ms", result.durationMilliseconds))
        }
        output(title: "stdout", text: result.standardOutput)
        output(title: "stderr", text: result.standardError)
    }

    private func output(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView([.horizontal, .vertical]) {
                Text(text.isEmpty ? "(empty)" : text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44, maxHeight: 160)
            .padding(8)
            .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 5))
        }
    }

    private var title: String {
        switch presentation.state {
        case .running: "Running"
        case .succeeded: "Succeeded"
        case .failed(let error): error == .operationCancelled ? "Cancelled" : "Failed"
        }
    }

    private var icon: String {
        switch presentation.state {
        case .running: "hourglass"
        case .succeeded: "checkmark.circle"
        case .failed: "xmark.octagon"
        }
    }

    private var color: Color {
        switch presentation.state {
        case .running: Theme.warning
        case .succeeded: Theme.accent
        case .failed: Theme.danger
        }
    }
}
