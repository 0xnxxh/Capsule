import CapsuleCore
import SwiftUI

struct CommandSnippetLibraryView: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @State private var editorDraft: CommandSnippetDraft?
    @State private var pendingDelete: CommandSnippet?
    @State private var selection: UUID?
    @State private var query = ""
    @State private var selectedRisk: CommandRiskLevel?
    @State private var selectedEnvironment: HostEnvironment?

    private var snippets: [CommandSnippet] {
        SnippetLibraryFilter(
            query: query,
            risk: selectedRisk,
            environment: selectedEnvironment
        )
        .apply(to: model.document.commandSnippets)
        .sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = ToolsWorkspaceLayout(width: proxy.size.width)
            VStack(spacing: 0) {
                header
                Divider().overlay(theme.palette.subtleBorder.color)
                filters
                Divider().overlay(theme.palette.subtleBorder.color)
                workspace(layout: layout)
            }
        }
        .background(theme.palette.mainBackground.color)
        .sheet(item: $editorDraft) { draft in
            CommandSnippetEditorSheet(model: model, initialDraft: draft)
        }
        .accessibilityHidden(pendingDelete != nil)
        .overlay {
            if let pendingDelete {
                ZStack {
                    theme.palette.appBackground.color.opacity(0.72)
                        .ignoresSafeArea()
                    CapsuleMessageModal(
                        symbol: "trash",
                        title: copy("snippet.delete.title"),
                        detail: CapsuleCopy.formatted(
                            "snippet.delete.detail",
                            locale: locale,
                            pendingDelete.name
                        ),
                        confirmTitle: copy("snippet.delete.action"),
                        confirmRole: .danger,
                        cancelTitle: copy("common.cancel"),
                        confirm: deletePendingSnippet,
                        cancel: { self.pendingDelete = nil }
                    )
                    .padding(CapsuleSpacing.lg)
                    .accessibilityIdentifier("snippet.delete.review")
                }
            }
        }
        .capsuleErrorOverlay(message: $model.alertMessage)
        .accessibilityIdentifier("snippet.library")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: CapsuleSpacing.md) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(copy("snippet.library.eyebrow"))
                    .font(CapsuleTypography.metadata)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Text(copy("snippet.library.title"))
                    .font(CapsuleTypography.pageTitle)
                    .foregroundStyle(theme.palette.primaryText.color)
                Text(copy("snippet.library.detail"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
            Spacer(minLength: CapsuleSpacing.sm)
            Button(copy("snippet.new"), systemImage: "plus") {
                editorDraft = CommandSnippetDraft()
            }
            .buttonStyle(.capsulePrimary)
            .accessibilityIdentifier("snippet.new")
        }
        .padding(.horizontal, CapsuleSpacing.lg)
        .frame(minHeight: 82)
    }

    private var filters: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CapsuleSpacing.sm) {
                searchField.frame(maxWidth: 360)
                riskFilter.frame(width: 170)
                environmentFilter.frame(width: 210)
                Spacer(minLength: 0)
                clearFilters
            }
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                searchField
                HStack(spacing: CapsuleSpacing.sm) {
                    riskFilter
                    environmentFilter
                    clearFilters
                }
            }
        }
        .padding(CapsuleSpacing.md)
    }

    private var searchField: some View {
        CapsuleField(label: copy("snippet.search.label"), hint: nil, error: nil) {
            HStack(spacing: CapsuleSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(theme.palette.secondaryText.color)
                TextField(copy("snippet.search.placeholder"), text: $query)
                    .accessibilityIdentifier("snippet.search")
            }
        }
    }

    private var riskFilter: some View {
        CapsuleSelect(
            label: copy("snippet.filter.risk"),
            selection: $selectedRisk,
            options: [nil] + CommandRiskLevel.allCases.map(Optional.some),
            optionLabel: { value in
                value.map { copy("command.risk.\($0.rawValue)") }
                    ?? copy("snippet.filter.allRisks")
            }
        )
    }

    private var environmentFilter: some View {
        CapsuleSelect(
            label: copy("snippet.filter.environment"),
            selection: $selectedEnvironment,
            options: [nil] + HostEnvironment.allCases.map(Optional.some),
            optionLabel: { value in
                value.map { copy("host.environment.\($0.rawValue)") }
                    ?? copy("snippet.filter.allEnvironments")
            }
        )
    }

    @ViewBuilder
    private var clearFilters: some View {
        if !query.isEmpty || selectedRisk != nil || selectedEnvironment != nil {
            Button(copy("common.clear")) {
                query = ""
                selectedRisk = nil
                selectedEnvironment = nil
                selection = nil
            }
            .buttonStyle(.capsuleSecondary)
        }
    }

    @ViewBuilder
    private func workspace(layout: ToolsWorkspaceLayout) -> some View {
        if snippets.isEmpty {
            CapsuleEmptyState(
                symbol: "chevron.left.forwardslash.chevron.right",
                title: copy(
                    model.document.commandSnippets.isEmpty
                        ? "snippet.empty.title"
                        : "snippet.filterEmpty.title"
                ),
                detail: copy(
                    model.document.commandSnippets.isEmpty
                        ? "snippet.empty.detail"
                        : "snippet.filterEmpty.detail"
                ),
                actionTitle: model.document.commandSnippets.isEmpty
                    ? copy("snippet.new")
                    : copy("common.clear"),
                action: {
                    if model.document.commandSnippets.isEmpty {
                        editorDraft = CommandSnippetDraft()
                    } else {
                        query = ""
                        selectedRisk = nil
                        selectedEnvironment = nil
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let rows = snippets.map(CommandSnippetRow.init)
            let table = CapsuleDataTable(
                rows: rows,
                selection: $selection,
                minimumWidth: 800,
                axes: [.horizontal, .vertical]
            ) {
                columns
            } rowContent: { row in
                columns(row.snippet)
            }
            .padding(CapsuleSpacing.md)

            if let selectedSnippet {
                if layout == .split {
                    HStack(spacing: 0) {
                        table
                        snippetInspector(selectedSnippet)
                            .frame(width: 340)
                            .accessibilityIdentifier("snippet.inspector")
                    }
                } else {
                    ZStack(alignment: .trailing) {
                        table
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                        HStack(spacing: 0) {
                            theme.palette.appBackground.color.opacity(0.72)
                                .contentShape(Rectangle())
                                .onTapGesture { selection = nil }
                            snippetInspector(selectedSnippet)
                                .frame(width: 340)
                                .shadow(radius: 18)
                                .accessibilityIdentifier("snippet.inspector")
                        }
                    }
                }
            } else {
                table
            }
        }
    }

    private var columns: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            column(copy("snippet.column.name"), width: 190)
            column(copy("snippet.column.template"), width: 300)
            column(copy("snippet.column.risk"), width: 100)
            column(copy("snippet.column.environments"), width: 190)
        }
        .padding(.horizontal, CapsuleSpacing.sm)
    }

    private func columns(_ snippet: CommandSnippet) -> some View {
        HStack(spacing: CapsuleSpacing.sm) {
            value(snippet.name, width: 190)
            value(snippet.commandTemplate, width: 300, mono: true)
            StatusPill(
                text: copy("command.risk.\(snippet.riskLevel.rawValue)"),
                kind: snippet.riskLevel.capsuleStatusKind
            )
            .frame(width: 100, alignment: .leading)
            value(environments(snippet), width: 190)
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .accessibilityIdentifier("snippet.row.\(snippet.id.uuidString)")
    }

    private func snippetInspector(_ snippet: CommandSnippet) -> some View {
        ResourceInspector(
            title: copy("snippet.inspector.title"),
            identity: snippet.name
        ) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                fact(copy("snippet.column.template"), snippet.commandTemplate, mono: true)
                fact(copy("snippet.column.risk"), copy("command.risk.\(snippet.riskLevel.rawValue)"))
                fact(copy("snippet.column.environments"), environments(snippet))
                fact(copy("snippet.fact.variables"), "\(snippet.variables.count)")
                fact(copy("snippet.fact.timeout"), copy("snippet.timeout.execution"))
                Text(snippet.summary)
                    .font(CapsuleTypography.body)
                    .foregroundStyle(theme.palette.secondaryText.color)
                if snippet.variables.isEmpty {
                    Text(copy("snippet.variables.none"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                } else {
                    ForEach(snippet.variables, id: \.key) { variable in
                        SurfacePanel(padding: CapsuleSpacing.sm) {
                            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                                Text(variable.label)
                                    .font(CapsuleTypography.label)
                                Text(
                                    CapsuleCopy.formatted(
                                        "snippet.variable.summary",
                                        locale: locale,
                                        variable.key,
                                        copy("snippet.variable.kind.\(variable.kind.rawValue)"),
                                        variable.required
                                            ? copy("snippet.variable.required.short")
                                            : copy("snippet.variable.optional.short")
                                    )
                                )
                                .font(CapsuleTypography.caption.monospaced())
                                .foregroundStyle(theme.palette.secondaryText.color)
                            }
                        }
                    }
                }
            }
        } actions: {
            HStack(spacing: CapsuleSpacing.sm) {
                Button(copy("common.close")) { selection = nil }
                    .buttonStyle(.capsuleSecondary)
                Spacer()
                Button(copy("snippet.edit")) {
                    editorDraft = CommandSnippetDraft(snippet: snippet)
                }
                .buttonStyle(.capsuleSecondary)
                Button(copy("snippet.delete.action")) { pendingDelete = snippet }
                    .buttonStyle(.capsuleDanger)
            }
        }
    }

    private var selectedSnippet: CommandSnippet? {
        guard let selection else { return nil }
        return snippets.first { $0.id == selection }
    }

    private func deletePendingSnippet() {
        guard let snippet = pendingDelete else { return }
        pendingDelete = nil
        selection = nil
        Task { await model.deleteCommandSnippet(snippet) }
    }

    private func environments(_ snippet: CommandSnippet) -> String {
        snippet.allowedEnvironments
            .map { copy("host.environment.\($0.rawValue)") }
            .joined(separator: ", ")
    }

    private func fact(
        _ title: String,
        _ value: String,
        mono: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
            Text(title)
                .font(CapsuleTypography.caption)
                .foregroundStyle(theme.palette.secondaryText.color)
            Text(value)
                .font(mono ? CapsuleTypography.mono : CapsuleTypography.body)
                .foregroundStyle(theme.palette.primaryText.color)
                .textSelection(.enabled)
        }
    }

    private func column(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .font(CapsuleTypography.label)
            .foregroundStyle(theme.palette.secondaryText.color)
            .frame(width: width, alignment: .leading)
    }

    private func value(
        _ text: String,
        width: CGFloat,
        mono: Bool = false
    ) -> some View {
        Text(text)
            .font(mono ? CapsuleTypography.mono : CapsuleTypography.body)
            .foregroundStyle(theme.palette.primaryText.color)
            .lineLimit(1)
            .help(text)
            .frame(width: width, alignment: .leading)
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct CommandSnippetRow: Identifiable {
    let snippet: CommandSnippet
    var id: UUID { snippet.id }
}

private struct CommandSnippetEditorSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CommandSnippetDraft

    init(model: AppModel, initialDraft: CommandSnippetDraft) {
        self.model = model
        _draft = State(initialValue: initialDraft)
    }

    var body: some View {
        CapsuleModal {
            CapsuleSectionHeader(
                title: copy(
                    draft.isNew
                        ? "snippet.editor.title.new"
                        : "snippet.editor.title.edit"
                ),
                detail: copy("snippet.editor.detail")
            )
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                definitionSection
                environmentSection
                variableSection
            }
        } footer: {
            HStack(spacing: CapsuleSpacing.sm) {
                Button(copy("common.cancel")) { dismiss() }
                    .buttonStyle(.capsuleSecondary)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(copy("common.save")) {
                    Task {
                        if await model.saveCommandSnippet(draft) { dismiss() }
                    }
                }
                .buttonStyle(.capsulePrimary)
                .disabled(draft.allowedEnvironments.isEmpty)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("snippet.editor.save")
            }
        }
        .frame(
            minWidth: 620,
            idealWidth: 760,
            maxWidth: 820,
            minHeight: 520,
            idealHeight: 720,
            maxHeight: 780
        )
        .padding(CapsuleSpacing.md)
        .interactiveDismissDisabled()
        .capsuleErrorOverlay(message: $model.alertMessage)
        .accessibilityIdentifier("snippet.editor")
    }

    private var definitionSection: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(title: copy("snippet.definition.title"))
                CapsuleField(label: copy("snippet.field.name"), hint: nil, error: nil) {
                    TextField(copy("snippet.field.name"), text: $draft.name)
                }
                CapsuleField(label: copy("snippet.field.summary"), hint: nil, error: nil) {
                    TextField(copy("snippet.field.summary"), text: $draft.summary)
                }
                CapsuleField(
                    label: copy("snippet.field.template"),
                    hint: copy("snippet.field.template.hint"),
                    error: nil
                ) {
                    TextEditor(text: $draft.commandTemplate)
                        .font(CapsuleTypography.mono)
                        .frame(minHeight: 90)
                }
                CapsuleSelect(
                    label: copy("snippet.field.risk"),
                    selection: $draft.riskLevel,
                    options: CommandRiskLevel.allCases,
                    optionLabel: { copy("command.risk.\($0.rawValue)") }
                )
                fact(copy("snippet.fact.timeout"), copy("snippet.timeout.execution"))
            }
        }
    }

    private var environmentSection: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("snippet.environments.title"),
                    detail: copy("snippet.environments.detail")
                )
                ForEach(HostEnvironment.allCases, id: \.self) { environment in
                    CapsuleToggle(
                        isOn: environmentBinding(environment),
                        label: copy("host.environment.\(environment.rawValue)"),
                        detail: nil
                    )
                }
            }
        }
    }

    private var variableSection: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("snippet.variables.title"),
                    detail: copy("snippet.variables.detail")
                ) {
                    Button(copy("snippet.variable.add"), systemImage: "plus") {
                        draft.variables.append(CommandSnippetVariableDraft())
                    }
                    .buttonStyle(.capsuleSecondary)
                }
                if draft.variables.isEmpty {
                    Text(copy("snippet.variables.none"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
                ForEach($draft.variables) { $variable in
                    CommandSnippetVariableEditor(
                        variable: $variable,
                        deleteAction: {
                            draft.variables.removeAll { $0.id == variable.id }
                        }
                    )
                }
            }
        }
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

    private func fact(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CapsuleSpacing.md) {
            Text(title)
                .font(CapsuleTypography.label)
                .foregroundStyle(theme.palette.secondaryText.color)
            Spacer()
            Text(value)
                .font(CapsuleTypography.body)
                .foregroundStyle(theme.palette.primaryText.color)
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct CommandSnippetVariableEditor: View {
    @Binding var variable: CommandSnippetVariableDraft
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let deleteAction: () -> Void

    var body: some View {
        SurfacePanel(padding: CapsuleSpacing.md) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                HStack(alignment: .top, spacing: CapsuleSpacing.sm) {
                    CapsuleField(label: copy("snippet.variable.key"), hint: nil, error: nil) {
                        TextField(copy("snippet.variable.key"), text: $variable.key)
                            .font(CapsuleTypography.mono)
                    }
                    CapsuleField(label: copy("snippet.variable.label"), hint: nil, error: nil) {
                        TextField(copy("snippet.variable.label"), text: $variable.label)
                    }
                    CapsuleIconButton(
                        symbol: "minus.circle",
                        label: copy("snippet.variable.remove"),
                        help: copy("snippet.variable.remove"),
                        identifier: "snippet.variable.remove.\(variable.id.uuidString)",
                        isDanger: true,
                        action: deleteAction
                    )
                }
                CapsuleSelect(
                    label: copy("snippet.variable.kind"),
                    selection: $variable.kind,
                    options: CommandSnippetVariableKind.allCases,
                    optionLabel: { copy("snippet.variable.kind.\($0.rawValue)") }
                )
                CapsuleToggle(
                    isOn: $variable.required,
                    label: copy("snippet.variable.required"),
                    detail: nil
                )
                if variable.kind == .choice {
                    CapsuleField(
                        label: copy("snippet.variable.options"),
                        hint: copy("snippet.variable.options.hint"),
                        error: nil
                    ) {
                        TextField(copy("snippet.variable.options"), text: $variable.options)
                    }
                } else if variable.kind == .secret {
                    Label(
                        copy("snippet.variable.secret.detail"),
                        systemImage: "lock"
                    )
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.warning.color)
                } else {
                    CapsuleField(
                        label: copy("snippet.variable.default"),
                        hint: copy("snippet.variable.default.hint"),
                        error: nil
                    ) {
                        TextField(copy("snippet.variable.default"), text: $variable.defaultValue)
                    }
                }
            }
        }
        .onChange(of: variable.kind) { _, kind in
            if kind == .secret { variable.defaultValue = "" }
            if kind != .choice { variable.options = "" }
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
