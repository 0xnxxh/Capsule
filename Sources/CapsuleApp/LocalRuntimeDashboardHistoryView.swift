import CapsuleCore
import SwiftUI
import UniformTypeIdentifiers

struct LocalRuntimeDashboardHistoryView: View {
    @ObservedObject var model: AppModel
    let sections: Set<LocalRuntimeSection>
    @State private var actionFilter: LocalRuntimeHistoryAction?
    @State private var outcomeFilter: LocalRuntimeHistoryOutcome?
    @State private var retentionLimit = 200
    @State private var exportDocument: LocalRuntimeJSONDocument?
    @State private var exportName = ""
    @State private var exporting = false
    @State private var showDiagnosticsPreview = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if sections.contains(.dashboard) { dashboardCard }
            if sections.contains(.history) { historyCard }
            if sections.contains(.diagnostics) { diagnosticsCard }
        }
        .onAppear { retentionLimit = model.document.localRuntimePreferences.historyRetentionLimit }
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
    private var dashboardCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Dashboard", systemImage: "gauge.with.dots.needle.50percent")
                .font(.headline)
            if let dashboard = model.localRuntimeDashboard {
                runtimeFact("CLI", dashboard.cliVersion)
                runtimeFact("Capability schema", "v\(dashboard.capabilitySchemaVersion)")
                runtimeFact("Service", dashboard.service.rawValue)
                runtimeFact("Attempted", dashboard.sampledAt.formatted(date: .abbreviated, time: .standard))
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                    dashboardHeader
                    dashboardRow("Containers", dashboard.containers)
                    dashboardRow("Images", dashboard.images)
                    dashboardRow("Volumes", dashboard.volumes)
                    dashboardRow("Networks", dashboard.networks)
                    dashboardRow("Registries", dashboard.registries)
                }
                .font(.caption)
                .accessibilityElement(children: .contain)
            } else {
                Text("Refresh Local Runtime to aggregate current CLI truth.")
                    .foregroundStyle(.secondary)
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-dashboard")
    }

    private var dashboardHeader: some View {
        GridRow {
            Text("Domain").foregroundStyle(.secondary)
            Text("State").foregroundStyle(.secondary)
            Text("Current").foregroundStyle(.secondary)
            Text("Last known").foregroundStyle(.secondary)
            Text("Issues").foregroundStyle(.secondary)
        }
    }

    private func dashboardRow(
        _ title: String,
        _ domain: LocalRuntimeDashboardDomain
    ) -> some View {
        GridRow {
            Text(title)
            Text(domain.availability.localRuntimeTitle)
            Text("\(domain.currentCount)")
            Text("\(domain.lastKnownCount)")
            Text("\(domain.issueCount)")
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(title), \(domain.availability.localRuntimeTitle), "
                + "\(domain.currentCount) current, \(domain.lastKnownCount) last known, "
                + "\(domain.issueCount) issues"
        )
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Command History", systemImage: "clock.arrow.circlepath")
                .font(.headline)
            Text("User-visible typed outcomes only. Audit remains separate; raw commands, output, inspect payloads, stdin, and secrets are never stored here.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Picker("Action", selection: $actionFilter) {
                    Text("All actions").tag(nil as LocalRuntimeHistoryAction?)
                    ForEach(LocalRuntimeHistoryAction.allCases, id: \.self) {
                        Text($0.displayName).tag($0 as LocalRuntimeHistoryAction?)
                    }
                }
                Picker("Outcome", selection: $outcomeFilter) {
                    Text("All outcomes").tag(nil as LocalRuntimeHistoryOutcome?)
                    ForEach(LocalRuntimeHistoryOutcome.allCases, id: \.self) {
                        Text($0.displayName).tag($0 as LocalRuntimeHistoryOutcome?)
                    }
                }
            }
            .pickerStyle(.menu)
            if filteredHistory.isEmpty {
                Text("No matching history entries.").foregroundStyle(.secondary)
            } else {
                ForEach(filteredHistory.reversed()) { entry in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.action.displayName).fontWeight(.medium)
                            Text("\(entry.target.kind.rawValue): \(entry.target.value)")
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(entry.outcome.displayName)
                            Text(entry.occurredAt.formatted(date: .abbreviated, time: .standard))
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Divider()
            HStack {
                Stepper("Retain \(retentionLimit)", value: $retentionLimit, in: 1...1_000)
                    .frame(maxWidth: 190)
                Button("Save Retention") {
                    Task { await model.updateLocalRuntimeHistoryRetention(retentionLimit) }
                }
                Spacer()
                Button("Export Filtered") { exportHistory() }
                    .disabled(filteredHistory.isEmpty)
                Button("Clear", role: .destructive) {
                    Task { await model.clearLocalRuntimeHistory() }
                }
                .disabled(model.document.localRuntimeHistory.isEmpty)
            }
            if model.localRuntimeHistoryPersistenceFailed {
                Label("A runtime outcome was observed, but its History entry could not be persisted.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-history")
    }

    private var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Privacy-safe Diagnostics", systemImage: "doc.badge.gearshape")
                .font(.headline)
            Text("Preview the allowlisted summary before choosing a destination. Runtime items and History target values are not included.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if showDiagnosticsPreview {
                let preview = LocalRuntimeDiagnostics.preview()
                runtimeFact("Format", "v\(preview.formatVersion)")
                runtimeFact(
                    "Included",
                    preview.sections.map(\.displayName).sorted().joined(separator: ", ")
                )
                runtimeFact(
                    "Excluded",
                    preview.excludedCategories.map(\.displayName).sorted().joined(separator: ", ")
                )
            }
            HStack {
                Button(showDiagnosticsPreview ? "Hide Preview" : "Preview Contents") {
                    showDiagnosticsPreview.toggle()
                }
                Spacer()
                Button("Export Diagnostics") { exportDiagnostics() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(model.localRuntimeDashboard == nil || !showDiagnosticsPreview)
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-diagnostics")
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

private extension LocalRuntimeHistoryAction {
    var displayName: String { rawValue.camelCaseDisplayName }
}

private extension LocalRuntimeHistoryOutcome {
    var displayName: String { rawValue.camelCaseDisplayName }
}

private extension LocalRuntimeDiagnosticSection {
    var displayName: String { rawValue.camelCaseDisplayName }
}

private extension LocalRuntimeDiagnosticExcludedCategory {
    var displayName: String { rawValue.camelCaseDisplayName }
}

private extension String {
    var camelCaseDisplayName: String {
        unicodeScalars.reduce(into: "") { result, scalar in
            if CharacterSet.uppercaseLetters.contains(scalar), !result.isEmpty {
                result.append(" ")
            }
            result.append(Character(scalar))
        }.capitalized
    }
}
