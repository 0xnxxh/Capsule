import CapsuleCore
import SwiftUI

struct CommandSnippetLibraryView: View {
    @ObservedObject var model: AppModel
    @State private var editorDraft: CommandSnippetDraft?
    @State private var pendingDelete: CommandSnippet?

    private var snippets: [CommandSnippet] {
        model.document.commandSnippets.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Command Snippets").font(.title3.weight(.semibold))
                    Text("Typed, environment-bound one-shot command templates.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("New Snippet", systemImage: "plus") {
                    editorDraft = CommandSnippetDraft()
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            }
            .padding(20)
            Divider()
            if snippets.isEmpty {
                ContentUnavailableView(
                    "No Command Snippets",
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    description: Text("Create a bounded template with typed variables, risk, and allowed environments.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(snippets) { snippet in
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(snippet.name).fontWeight(.semibold)
                                riskBadge(snippet.riskLevel)
                            }
                            Text(snippet.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(snippet.commandTemplate)
                                .font(.system(.caption, design: .monospaced))
                                .lineLimit(2)
                                .textSelection(.enabled)
                            Text(snippet.allowedEnvironments.map(\.rawValue).joined(separator: ", "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit") { editorDraft = CommandSnippetDraft(snippet: snippet) }
                        Button("Delete", role: .destructive) { pendingDelete = snippet }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .background(Theme.canvas)
        .sheet(item: $editorDraft) { draft in
            CommandSnippetEditorSheet(model: model, initialDraft: draft)
        }
        .confirmationDialog(
            "Delete Command Snippet?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )
        ) {
            Button("Delete", role: .destructive) {
                guard let snippet = pendingDelete else { return }
                pendingDelete = nil
                Task { await model.deleteCommandSnippet(snippet) }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("This removes the reusable definition only. Capsule does not persist command output or Command History.")
        }
    }

    private func riskBadge(_ risk: CommandRiskLevel) -> some View {
        Text(risk.rawValue.uppercased())
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(riskColor(risk).opacity(0.15), in: Capsule())
            .foregroundStyle(riskColor(risk))
    }

    private func riskColor(_ risk: CommandRiskLevel) -> Color {
        switch risk {
        case .low: Theme.accent
        case .medium: Theme.warning
        case .high: Theme.danger
        }
    }
}

private struct CommandSnippetEditorSheet: View {
    @ObservedObject var model: AppModel
    @State private var draft: CommandSnippetDraft
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, initialDraft: CommandSnippetDraft) {
        self.model = model
        _draft = State(initialValue: initialDraft)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(draft.isNew ? "New Command Snippet" : "Edit Command Snippet")
                        .font(.title3.weight(.semibold))
                    Text("Every declared variable must appear exactly through a {{key}} placeholder outside shell quotes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(20)
            Divider()
            Form {
                Section("Definition") {
                    TextField("Name", text: $draft.name)
                    TextField("Summary", text: $draft.summary)
                    TextField("Command template", text: $draft.commandTemplate, axis: .vertical)
                        .font(.system(.body, design: .monospaced))
                        .lineLimit(3...8)
                    Picker("Risk", selection: $draft.riskLevel) {
                        ForEach(CommandRiskLevel.allCases, id: \.self) {
                            Text($0.rawValue.capitalized).tag($0)
                        }
                    }
                }
                Section("Allowed Environments") {
                    ForEach(HostEnvironment.allCases, id: \.self) { environment in
                        Toggle(
                            environment.rawValue.capitalized,
                            isOn: environmentBinding(environment)
                        )
                    }
                }
                Section("Variables") {
                    ForEach($draft.variables) { $variable in
                        CommandSnippetVariableRow(variable: $variable) {
                            draft.variables.removeAll { $0.id == variable.id }
                        }
                    }
                    Button("Add Variable", systemImage: "plus") {
                        draft.variables.append(CommandSnippetVariableDraft())
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                Spacer()
                Button("Save") {
                    Task {
                        if await model.saveCommandSnippet(draft) { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(draft.allowedEnvironments.isEmpty)
            }
            .padding(16)
        }
        .frame(width: 720, height: 720)
    }

    private func environmentBinding(
        _ environment: HostEnvironment
    ) -> Binding<Bool> {
        Binding(
            get: { draft.allowedEnvironments.contains(environment) },
            set: { enabled in
                if enabled {
                    draft.allowedEnvironments.insert(environment)
                } else {
                    draft.allowedEnvironments.remove(environment)
                }
            }
        )
    }
}

private struct CommandSnippetVariableRow: View {
    @Binding var variable: CommandSnippetVariableDraft
    let deleteAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("key", text: $variable.key)
                    .font(.system(.body, design: .monospaced))
                TextField("Label", text: $variable.label)
                Picker("Type", selection: $variable.kind) {
                    ForEach(CommandSnippetVariableKind.allCases, id: \.self) {
                        Text($0.rawValue.capitalized).tag($0)
                    }
                }
                .frame(width: 130)
                Button("Remove", systemImage: "minus.circle", role: .destructive, action: deleteAction)
                    .labelStyle(.iconOnly)
            }
            HStack {
                Toggle("Required", isOn: $variable.required)
                if variable.kind == .choice {
                    TextField("Choice options, comma separated", text: $variable.options)
                } else if variable.kind != .secret {
                    TextField("Optional default", text: $variable.defaultValue)
                } else {
                    Text("Secret values are execution-only and cannot have defaults.")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                }
            }
        }
        .onChange(of: variable.kind) { _, kind in
            if kind == .secret { variable.defaultValue = "" }
            if kind != .choice { variable.options = "" }
        }
    }
}
