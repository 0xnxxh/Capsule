import CapsuleCore
import SwiftUI
import UniformTypeIdentifiers

struct AuditLogView: View {
    @ObservedObject var model: AppModel
    let hostID: UUID?
    @State private var selectedKind: AuditKind?
    @State private var selectedOutcome: AuditOutcome?
    @State private var showingClear = false

    private var records: [AuditRecord] {
        model.document.auditRecords
            .filter { hostID == nil || $0.hostID == hostID }
            .filter { selectedKind == nil || $0.kind == selectedKind }
            .filter { selectedOutcome == nil || $0.outcome == selectedOutcome }
            .sorted { $0.occurredAt > $1.occurredAt }
    }

    init(model: AppModel, hostID: UUID? = nil) {
        self.model = model
        self.hostID = hostID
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
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @AppStorage(AppPreferenceKeys.appearanceMode)
    private var appearanceRawValue = AppearanceMode.system.rawValue
    @AppStorage(AppPreferenceKeys.language)
    private var languageRawValue = AppLanguage.system.rawValue
    @State private var timeout = 12
    @State private var metadataDocument = BackupFileDocument()
    @State private var showingMetadataExporter = false
    @State private var showingMetadataImporter = false
    @State private var pendingMetadataRestore: Data?
    @State private var showingMetadataRestoreReview = false
    @State private var showingGallery = false

    var body: some View {
        VStack(spacing: 0) {
            settingsHeader
            Divider().overlay(theme.palette.subtleBorder.color)
            ScrollView {
                VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                    appearancePanel
                    languagePanel
                    credentialPanel
                    probePanel
                    localDataPanel
                }
                .padding(CapsuleSpacing.lg)
                .frame(maxWidth: 900, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .background(theme.palette.mainBackground.color)
        .navigationTitle(copy("settings.title"))
        .onAppear {
            timeout = model.document.settings.probeTimeoutSeconds
        }
        .sheet(isPresented: $showingGallery) {
            CapsuleThemeHost {
                ComponentGallery()
                    .environment(\.locale, locale)
                    .frame(minWidth: 760, minHeight: 600)
            }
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
                showingMetadataRestoreReview = true
            } catch {
                model.show(error)
            }
        }
        .accessibilityHidden(showingMetadataRestoreReview)
        .overlay {
            if showingMetadataRestoreReview {
                ZStack {
                    Color.black.opacity(0.58).ignoresSafeArea()
                    CapsuleMessageModal(
                        symbol: "externaldrive.badge.timemachine",
                        title: copy("settings.restore.title"),
                        detail: copy("settings.restore.detail"),
                        confirmTitle: copy("settings.restore.action"),
                        confirmRole: .danger,
                        cancelTitle: copy("common.cancel"),
                        confirm: restoreMetadata,
                        cancel: cancelMetadataRestore
                    )
                    .padding(CapsuleSpacing.lg)
                }
                .accessibilityIdentifier("settings.metadata-restore.review")
            }
        }
        .capsuleErrorOverlay(message: $model.alertMessage)
    }

    private var settingsHeader: some View {
        HStack(alignment: .center, spacing: CapsuleSpacing.md) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(copy("settings.title"))
                    .font(CapsuleTypography.pageTitle)
                    .foregroundStyle(theme.palette.primaryText.color)
                Text(copy("settings.detail"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
            Spacer()
            if showsGalleryControl {
                Button(copy("gallery.title")) {
                    showingGallery = true
                }
                .buttonStyle(.capsuleSecondary)
            }
            Button(copy("common.save")) {
                saveMetadataSettings()
            }
            .buttonStyle(.capsulePrimary)
        }
        .padding(.horizontal, CapsuleSpacing.lg)
        .frame(minHeight: 72)
    }

    private var appearancePanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("appearance.title"),
                    detail: copy("appearance.detail")
                )
                CapsuleSegmentedControl(selection: appearanceMode) { value in
                    switch value {
                    case .system: copy("appearance.system")
                    case .light: copy("appearance.light")
                    case .dark: copy("appearance.dark")
                    }
                } symbol: { value in
                    switch value {
                    case .system: "display"
                    case .light: "sun.max"
                    case .dark: "moon"
                    }
                }
                .accessibilityIdentifier("settings.appearance")
            }
        }
    }

    private var languagePanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("language.title"),
                    detail: copy("language.detail")
                )
                CapsuleSegmentedControl(selection: language) { value in
                    switch value {
                    case .system: copy("language.system")
                    case .english: copy("language.english")
                    case .simplifiedChinese:
                        copy("language.simplifiedChinese")
                    }
                } symbol: { _ in "globe" }
                .accessibilityIdentifier("settings.language")
            }
        }
    }

    private var credentialPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("settings.credential.title")
                )
                settingsValueRow(
                    copy("settings.credential.provider"),
                    copy("settings.credential.provider.value")
                )
                settingsValueRow(
                    copy("settings.credential.state"),
                    vaultState
                )
                settingsValueRow(
                    copy("settings.credential.location"),
                    model.paths.vaultURL.path,
                    monospaced: true
                )
                Button(copy("settings.credential.manage")) {
                    showingVault = true
                }
                .buttonStyle(.capsuleSecondary)
                Text(copy("settings.credential.detail"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        }
    }

    private var probePanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("settings.probe.title"),
                    detail: copy("settings.probe.detail")
                )
                HStack(spacing: CapsuleSpacing.sm) {
                    Text(
                        CapsuleCopy.formatted(
                            "settings.probe.timeout",
                            locale: locale,
                            Int64(timeout)
                        )
                    )
                    .font(CapsuleTypography.body)
                    .foregroundStyle(theme.palette.primaryText.color)
                    Spacer()
                    CapsuleIconButton(
                        symbol: "minus",
                        label: copy("settings.probe.decrease"),
                        help: copy("settings.probe.decrease"),
                        identifier: "settings.probe.decrease",
                        action: { timeout = max(5, timeout - 1) }
                    )
                    .disabled(timeout <= 5)
                    CapsuleIconButton(
                        symbol: "plus",
                        label: copy("settings.probe.increase"),
                        help: copy("settings.probe.increase"),
                        identifier: "settings.probe.increase",
                        action: { timeout = min(60, timeout + 1) }
                    )
                    .disabled(timeout >= 60)
                }
            }
        }
    }

    private var localDataPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("settings.localData.title")
                )
                settingsValueRow(
                    copy("settings.localData.directory"),
                    model.paths.dataDirectory.path,
                    monospaced: true
                )
                HStack {
                    Button(copy("settings.localData.export")) {
                        exportMetadata()
                    }
                    .buttonStyle(.capsuleSecondary)
                    Button(copy("settings.localData.restore")) {
                        showingMetadataImporter = true
                    }
                    .buttonStyle(.capsuleSecondary)
                }
                Text(copy("settings.localData.detail"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        }
    }

    private func settingsValueRow(
        _ label: String,
        _ value: String,
        monospaced: Bool = false
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CapsuleSpacing.md) {
            Text(label)
                .font(CapsuleTypography.label)
                .foregroundStyle(theme.palette.secondaryText.color)
            Spacer(minLength: CapsuleSpacing.md)
            Text(value)
                .font(monospaced ? CapsuleTypography.mono : CapsuleTypography.body)
                .foregroundStyle(theme.palette.primaryText.color)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
    }

    private var appearanceMode: Binding<AppearanceMode> {
        Binding(
            get: { AppearanceMode(storedValue: appearanceRawValue) },
            set: { appearanceRawValue = $0.rawValue }
        )
    }

    private var language: Binding<AppLanguage> {
        Binding(
            get: { AppLanguage(storedValue: languageRawValue) },
            set: { languageRawValue = $0.rawValue }
        )
    }

    private var showsGalleryControl: Bool {
        ProcessInfo.processInfo.environment[
            "CAPSULE_SHOW_DESIGN_SYSTEM_GALLERY"
        ] == "1"
    }

    private func saveMetadataSettings() {
        Task {
            await model.saveSettings(
                AppSettings(
                    probeTimeoutSeconds: timeout,
                    preferDarkAppearance:
                        model.document.settings.preferDarkAppearance
                )
            )
        }
    }

    private func exportMetadata() {
        Task {
            guard let data = await model.exportMetadataBackup() else { return }
            metadataDocument = BackupFileDocument(data: data)
            showingMetadataExporter = true
        }
    }

    private func restoreMetadata() {
        guard let data = pendingMetadataRestore else { return }
        pendingMetadataRestore = nil
        showingMetadataRestoreReview = false
        Task { _ = await model.restoreMetadataBackup(data) }
    }

    private func cancelMetadataRestore() {
        pendingMetadataRestore = nil
        showingMetadataRestoreReview = false
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }

    private var vaultState: String {
        switch model.vaultState {
        case .missing: copy("vault.missing")
        case .locked: copy("vault.locked")
        case .unlocked: copy("vault.unlocked")
        }
    }
}
