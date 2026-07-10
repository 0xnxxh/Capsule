import CapsuleCore
import SwiftUI
import UniformTypeIdentifiers

struct AuditLogView: View {
    @ObservedObject var model: AppModel
    @State private var selectedKind: AuditKind?
    @State private var selectedOutcome: AuditOutcome?
    @State private var showingClear = false

    private var records: [AuditRecord] {
        model.document.auditRecords
            .filter { selectedKind == nil || $0.kind == selectedKind }
            .filter { selectedOutcome == nil || $0.outcome == selectedOutcome }
            .sorted { $0.occurredAt > $1.occurredAt }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Audit Log").font(.title3.weight(.semibold))
                    Text("Local, redacted records of trust, Vault, Host, and probe events.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Kind", selection: $selectedKind) {
                    Text("All kinds").tag(AuditKind?.none)
                    ForEach(AuditKind.allCases, id: \.self) { Text($0.rawValue).tag(AuditKind?.some($0)) }
                }
                .frame(width: 170)
                Picker("Outcome", selection: $selectedOutcome) {
                    Text("All outcomes").tag(AuditOutcome?.none)
                    ForEach(AuditOutcome.allCases, id: \.self) { Text($0.rawValue).tag(AuditOutcome?.some($0)) }
                }
                .frame(width: 140)
                Button("Clear", role: .destructive) { showingClear = true }
            }
            .padding(20)
            Divider()
            if records.isEmpty {
                ContentUnavailableView("No Audit Records", systemImage: "list.clipboard")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(records) {
                    TableColumn("Time") { record in
                        Text(record.occurredAt.formatted(date: .abbreviated, time: .standard))
                    }
                    .width(min: 150, ideal: 180)
                    TableColumn("Event") { record in Text(record.kind.rawValue) }
                    TableColumn("Outcome") { record in
                        Text(record.outcome.rawValue)
                            .foregroundStyle(record.outcome == .success ? Theme.accent : Theme.danger)
                    }
                    .width(90)
                    TableColumn("Summary") { record in Text(record.summary) }
                }
            }
        }
        .background(Theme.canvas)
        .confirmationDialog("Delete all Audit Records?", isPresented: $showingClear) {
            Button("Delete All", role: .destructive) { Task { await model.clearAudit() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This action removes local audit history. It does not delete Hosts or credentials.")
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Binding var showingVault: Bool
    @State private var timeout = 12
    @State private var preferDark = true
    @State private var metadataDocument = BackupFileDocument()
    @State private var showingMetadataExporter = false
    @State private var showingMetadataImporter = false
    @State private var pendingMetadataRestore: Data?

    var body: some View {
        Form {
            Section("Credential Storage") {
                LabeledContent("Provider", value: "Capsule Encrypted Credential Vault")
                LabeledContent("State", value: vaultState)
                LabeledContent("Location", value: model.paths.vaultURL.path)
                Button("Manage Vault") { showingVault = true }
                Text("Capsule does not use Apple Keychain. The master password is never persisted and cannot be recovered.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Remote Probe") {
                Stepper("Timeout: \(timeout) seconds", value: $timeout, in: 5...60)
                Text("Only Capsule's built-in read-only Linux probe is allowed. Raw output is not retained.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Appearance") {
                Toggle("Prefer dark appearance", isOn: $preferDark)
            }
            Section("Local Data") {
                LabeledContent("Directory", value: model.paths.dataDirectory.path)
                HStack {
                    Button("Export Metadata Backup") {
                        Task {
                            guard let data = await model.exportMetadataBackup() else { return }
                            metadataDocument = BackupFileDocument(data: data)
                            showingMetadataExporter = true
                        }
                    }
                    Button("Restore Metadata Backup") {
                        showingMetadataImporter = true
                    }
                }
                Text("Metadata backup includes Hosts, credential references, trusted keys, snapshots, settings, and Audit Records. It never includes credential secrets or Vault ciphertext.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Save Settings") {
                    Task {
                        await model.saveSettings(
                            AppSettings(
                                probeTimeoutSeconds: timeout,
                                preferDarkAppearance: preferDark
                            )
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .onAppear {
            timeout = model.document.settings.probeTimeoutSeconds
            preferDark = model.document.settings.preferDarkAppearance
        }
        .fileExporter(
            isPresented: $showingMetadataExporter,
            document: metadataDocument,
            contentType: .json,
            defaultFilename: "capsule-metadata-backup"
        ) { result in
            if case .failure(let error) = result { model.show(error) }
        }
        .fileImporter(
            isPresented: $showingMetadataImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            do {
                guard let url = try result.get().first else { return }
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                pendingMetadataRestore = try Data(contentsOf: url)
            } catch {
                model.show(error)
            }
        }
        .confirmationDialog(
            "Replace Local Metadata?",
            isPresented: Binding(
                get: { pendingMetadataRestore != nil },
                set: { if !$0 { pendingMetadataRestore = nil } }
            )
        ) {
            Button("Restore Metadata", role: .destructive) {
                guard let data = pendingMetadataRestore else { return }
                pendingMetadataRestore = nil
                Task { _ = await model.restoreMetadataBackup(data) }
            }
            Button("Cancel", role: .cancel) { pendingMetadataRestore = nil }
        } message: {
            Text("Restore is atomic and requires an unlocked Vault containing every referenced credential. No missing credential will be skipped or created automatically.")
        }
        .background(Theme.canvas)
    }

    private var vaultState: String {
        switch model.vaultState {
        case .missing: "Not created"
        case .locked: "Locked"
        case .unlocked: "Unlocked"
        }
    }
}
