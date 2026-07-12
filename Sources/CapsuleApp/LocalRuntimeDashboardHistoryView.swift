import CapsuleCore
import SwiftUI
import UniformTypeIdentifiers

struct LocalRuntimeDashboardHistoryView: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let sections: Set<LocalRuntimeSection>
    @State private var actionFilter: LocalRuntimeHistoryAction?
    @State private var outcomeFilter: LocalRuntimeHistoryOutcome?
    @State private var retentionLimit = 200
    @State private var exportDocument: LocalRuntimeJSONDocument?
    @State private var exportName = ""
    @State private var exporting = false
    @State private var showDiagnosticsPreview = false

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
            if sections.contains(.dashboard) { dashboardPanel }
            if sections.contains(.history) { historyPanel }
            if sections.contains(.diagnostics) { diagnosticsPanel }
        }
        .onAppear {
            retentionLimit = model.document.localRuntimePreferences.historyRetentionLimit
        }
        .onChange(of: model.document.localRuntimePreferences.historyRetentionLimit) {
            retentionLimit = model.document.localRuntimePreferences.historyRetentionLimit
        }
        .fileExporter(
            isPresented: $exporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportName
        ) { result in
            if case .failure(let error) = result { model.show(error) }
            exportDocument = nil
        }
    }

    @ViewBuilder
    private var dashboardPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                CapsuleSectionHeader(
                    title: copy("runtime.dashboard.title"),
                    detail: copy("runtime.dashboard.detail")
                )
                if let dashboard = model.localRuntimeDashboard {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: CapsuleSpacing.sm) {
                            metric(copy("runtime.fact.cli"), dashboard.cliVersion)
                            metric(copy("runtime.fact.service"), dashboard.service.rawValue)
                            metric(copy("runtime.dashboard.schema"), "v\(dashboard.capabilitySchemaVersion)")
                        }
                        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                            metric(copy("runtime.fact.cli"), dashboard.cliVersion)
                            metric(copy("runtime.fact.service"), dashboard.service.rawValue)
                            metric(copy("runtime.dashboard.schema"), "v\(dashboard.capabilitySchemaVersion)")
                        }
                    }
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                        GridRow {
                            header(copy("runtime.table.domain"))
                            header(copy("runtime.table.state"))
                            header(copy("runtime.table.current"))
                            header(copy("runtime.table.lastKnown"))
                            header(copy("runtime.table.issues"))
                        }
                        dashboardRow(copy("shell.runtime.section.containers"), dashboard.containers)
                        dashboardRow(copy("shell.runtime.section.images"), dashboard.images)
                        dashboardRow(copy("shell.runtime.section.volumes"), dashboard.volumes)
                        dashboardRow(copy("shell.runtime.section.networks"), dashboard.networks)
                        dashboardRow(copy("shell.runtime.section.registries"), dashboard.registries)
                    }
                    .font(CapsuleTypography.caption)
                } else {
                    CapsuleEmptyState(
                        symbol: "arrow.clockwise",
                        title: copy("runtime.empty.refresh.title"),
                        detail: copy("runtime.empty.refresh.detail"),
                        actionTitle: nil,
                        action: nil
                    )
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityIdentifier("local-runtime-dashboard")
    }

    private var historyPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                CapsuleSectionHeader(
                    title: copy("runtime.history.title"),
                    detail: copy("runtime.history.detail")
                )
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: CapsuleSpacing.sm) { historyFilters; Spacer(); historyActions }
                    VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                        historyFilters
                        historyActions
                    }
                }
                if filteredHistory.isEmpty {
                    CapsuleEmptyState(
                        symbol: "clock.arrow.circlepath",
                        title: copy("runtime.history.empty"),
                        detail: copy("runtime.history.empty.detail"),
                        actionTitle: nil,
                        action: nil
                    )
                    .frame(maxWidth: .infinity)
                } else {
                    ForEach(filteredHistory.reversed()) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: CapsuleSpacing.sm) {
                            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                                Text(actionName(entry.action)).font(CapsuleTypography.label)
                                Text("\(entry.target.kind.rawValue): \(entry.target.value)")
                                    .font(CapsuleTypography.mono)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: CapsuleSpacing.xxs) {
                                StatusPill(
                                    text: outcomeName(entry.outcome),
                                    kind: entry.outcome == .verified ? .healthy : .warning
                                )
                                Text(entry.occurredAt.formatted(date: .abbreviated, time: .standard))
                                    .font(CapsuleTypography.metadata)
                            }
                            .foregroundStyle(theme.palette.secondaryText.color)
                        }
                        Divider().overlay(theme.palette.subtleBorder.color)
                    }
                }
                if model.localRuntimeHistoryPersistenceFailed {
                    Label(copy("runtime.history.persistenceFailure"), systemImage: "exclamationmark.triangle")
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.warning.color)
                }
            }
        }
        .accessibilityIdentifier("local-runtime-history")
    }

    private var historyFilters: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            CapsuleSelect(
                label: copy("runtime.history.filter.action"),
                selection: $actionFilter,
                options: [nil] + LocalRuntimeHistoryAction.allCases.map(Optional.some),
                optionLabel: { $0.map(actionName) ?? copy("runtime.history.filter.allActions") }
            )
            CapsuleSelect(
                label: copy("runtime.history.filter.outcome"),
                selection: $outcomeFilter,
                options: [nil] + LocalRuntimeHistoryOutcome.allCases.map(Optional.some),
                optionLabel: { $0.map(outcomeName) ?? copy("runtime.history.filter.allOutcomes") }
            )
        }
    }

    private var historyActions: some View {
        HStack(spacing: CapsuleSpacing.xs) {
            CapsuleSelect(
                label: copy("runtime.history.retention"),
                selection: $retentionLimit,
                options: [50, 100, 200, 500, 1_000],
                optionLabel: { "\($0)" }
            )
            Button(copy("runtime.history.saveRetention")) {
                Task { await model.updateLocalRuntimeHistoryRetention(retentionLimit) }
            }
            .buttonStyle(.capsuleSecondary)
            Button(copy("runtime.history.export")) { exportHistory() }
                .buttonStyle(.capsuleSecondary)
                .disabled(filteredHistory.isEmpty)
            Button(copy("runtime.history.clear")) {
                Task { await model.clearLocalRuntimeHistory() }
            }
            .buttonStyle(.capsuleDanger)
            .disabled(model.document.localRuntimeHistory.isEmpty)
        }
    }

    private var diagnosticsPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                CapsuleSectionHeader(
                    title: copy("runtime.diagnostics.title"),
                    detail: copy("runtime.diagnostics.detail")
                )
                if showDiagnosticsPreview {
                    let preview = LocalRuntimeDiagnostics.preview()
                    RuntimeFactRow(title: copy("runtime.diagnostics.format"), value: "v\(preview.formatVersion)")
                    RuntimeFactRow(
                        title: copy("runtime.diagnostics.included"),
                        value: preview.sections.map { diagnosticSectionName($0) }.sorted().joined(separator: ", ")
                    )
                    RuntimeFactRow(
                        title: copy("runtime.diagnostics.excluded"),
                        value: preview.excludedCategories.map { diagnosticExcludedName($0) }.sorted().joined(separator: ", ")
                    )
                } else {
                    CapsuleEmptyState(
                        symbol: "doc.badge.gearshape",
                        title: copy("runtime.diagnostics.preview.title"),
                        detail: copy("runtime.diagnostics.preview.detail"),
                        actionTitle: nil,
                        action: nil
                    )
                    .frame(maxWidth: .infinity)
                }
                HStack {
                    Button(copy(showDiagnosticsPreview ? "runtime.diagnostics.hide" : "runtime.diagnostics.preview")) {
                        showDiagnosticsPreview.toggle()
                    }
                    .buttonStyle(.capsuleSecondary)
                    Spacer()
                    Button(copy("runtime.diagnostics.export")) { exportDiagnostics() }
                        .buttonStyle(.capsulePrimary)
                        .disabled(model.localRuntimeDashboard == nil || !showDiagnosticsPreview)
                }
            }
        }
        .accessibilityIdentifier("local-runtime-diagnostics")
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
            Text(title)
                .font(CapsuleTypography.metadata)
                .foregroundStyle(theme.palette.secondaryText.color)
            Text(value)
                .font(CapsuleTypography.sectionTitle)
                .foregroundStyle(theme.palette.primaryText.color)
        }
        .padding(CapsuleSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            theme.palette.raisedBackground.color,
            in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
        )
    }

    private func header(_ title: String) -> some View {
        Text(title).foregroundStyle(theme.palette.secondaryText.color)
    }

    private func dashboardRow(
        _ title: String,
        _ domain: LocalRuntimeDashboardDomain
    ) -> some View {
        GridRow {
            Text(title)
            StatusPill(
                text: domain.availability.localizedTitle(locale: locale),
                kind: domain.availability.statusKind
            )
            Text("\(domain.currentCount)")
            Text("\(domain.lastKnownCount)")
            Text("\(domain.issueCount)")
        }
    }

    private var filteredHistory: [LocalRuntimeHistoryEntry] {
        model.document.localRuntimeHistory.filter {
            (actionFilter == nil || $0.action == actionFilter)
                && (outcomeFilter == nil || $0.outcome == outcomeFilter)
        }
    }

    private func exportHistory() {
        do {
            exportDocument = LocalRuntimeJSONDocument(
                data: try LocalRuntimeHistoryExporter.data(entries: filteredHistory)
            )
            exportName = "Capsule-Local-Runtime-History"
            exporting = true
        } catch {
            model.show(error)
        }
    }

    private func exportDiagnostics() {
        guard let dashboard = model.localRuntimeDashboard else { return }
        do {
            exportDocument = LocalRuntimeJSONDocument(
                data: try LocalRuntimeDiagnostics().data(
                    dashboard: dashboard,
                    history: model.document.localRuntimeHistory
                )
            )
            exportName = "Capsule-Local-Runtime-Diagnostics"
            exporting = true
        } catch {
            model.show(error)
        }
    }

    private func actionName(_ value: LocalRuntimeHistoryAction) -> String {
        copy("runtime.history.action.\(value.rawValue)")
    }

    private func outcomeName(_ value: LocalRuntimeHistoryOutcome) -> String {
        copy("runtime.history.outcome.\(value.rawValue)")
    }

    private func diagnosticSectionName(_ value: LocalRuntimeDiagnosticSection) -> String {
        copy("runtime.diagnostics.section.\(value.rawValue)")
    }

    private func diagnosticExcludedName(
        _ value: LocalRuntimeDiagnosticExcludedCategory
    ) -> String {
        copy("runtime.diagnostics.excluded.\(value.rawValue)")
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

struct LocalRuntimeJSONDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
