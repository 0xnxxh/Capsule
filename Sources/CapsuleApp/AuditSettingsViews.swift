import CapsuleCore
import SwiftUI
import UniformTypeIdentifiers

struct AuditLogView: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let hostID: UUID?
    @State private var selectedKind: AuditKind?
    @State private var selectedOutcome: AuditOutcome?
    @State private var query = ""
    @State private var showingClear = false

    init(model: AppModel, hostID: UUID? = nil) {
        self.model = model
        self.hostID = hostID
    }

    private var records: [AuditRecord] {
        AuditLogFilter(
            hostID: hostID,
            query: query,
            kind: selectedKind,
            outcome: selectedOutcome
        )
        .apply(to: model.document.auditRecords)
        .sorted { $0.occurredAt > $1.occurredAt }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(theme.palette.subtleBorder.color)
            filters
            Divider().overlay(theme.palette.subtleBorder.color)
            content
        }
        .background(theme.palette.mainBackground.color)
        .accessibilityHidden(showingClear)
        .overlay {
            if showingClear {
                ZStack {
                    theme.palette.appBackground.color.opacity(0.72)
                        .ignoresSafeArea()
                    CapsuleMessageModal(
                        symbol: "trash",
                        title: copy("audit.clear.title"),
                        detail: copy("audit.clear.detail"),
                        confirmTitle: copy("audit.clear.action"),
                        confirmRole: .danger,
                        cancelTitle: copy("common.cancel"),
                        confirm: clearAudit,
                        cancel: { showingClear = false }
                    )
                    .padding(CapsuleSpacing.lg)
                    .accessibilityIdentifier("audit.clear.review")
                }
            }
        }
        .capsuleErrorOverlay(message: $model.alertMessage)
        .accessibilityIdentifier("audit.workspace")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: CapsuleSpacing.md) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(copy(hostID == nil ? "audit.eyebrow.global" : "audit.eyebrow.host"))
                    .font(CapsuleTypography.metadata)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Text(copy("audit.title"))
                    .font(CapsuleTypography.pageTitle)
                    .foregroundStyle(theme.palette.primaryText.color)
                Text(copy("audit.detail"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
            Spacer(minLength: CapsuleSpacing.sm)
            if hostID == nil {
                Button(copy("audit.clear.action"), systemImage: "trash") {
                    showingClear = true
                }
                .buttonStyle(.capsuleDanger)
                .disabled(model.document.auditRecords.isEmpty)
            }
        }
        .padding(.horizontal, CapsuleSpacing.lg)
        .frame(minHeight: 82)
    }

    private var filters: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: CapsuleSpacing.sm) {
                searchField.frame(maxWidth: 360)
                outcomeFilter.frame(width: 170)
                kindFilter.frame(width: 220)
                Spacer(minLength: 0)
                clearFilters
            }
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                searchField
                HStack(spacing: CapsuleSpacing.sm) {
                    outcomeFilter
                    kindFilter
                    clearFilters
                }
            }
        }
        .padding(CapsuleSpacing.md)
    }

    private var searchField: some View {
        CapsuleField(label: copy("audit.search.label"), hint: nil, error: nil) {
            HStack(spacing: CapsuleSpacing.xs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(theme.palette.secondaryText.color)
                TextField(copy("audit.search.placeholder"), text: $query)
                    .accessibilityIdentifier("audit.search")
            }
        }
    }

    private var outcomeFilter: some View {
        CapsuleSelect(
            label: copy("audit.filter.outcome"),
            selection: $selectedOutcome,
            options: [nil] + AuditOutcome.allCases.map(Optional.some),
            optionLabel: { value in
                value.map { copy("audit.outcome.\($0.rawValue)") }
                    ?? copy("audit.filter.allOutcomes")
            }
        )
    }

    private var kindFilter: some View {
        CapsuleSelect(
            label: copy("audit.filter.kind"),
            selection: $selectedKind,
            options: [nil] + AuditKind.allCases.map(Optional.some),
            optionLabel: { value in
                value.map { $0.rawValue } ?? copy("audit.filter.allKinds")
            }
        )
    }

    @ViewBuilder
    private var clearFilters: some View {
        if !query.isEmpty || selectedOutcome != nil || selectedKind != nil {
            Button(copy("common.clear")) {
                query = ""
                selectedOutcome = nil
                selectedKind = nil
            }
            .buttonStyle(.capsuleSecondary)
        }
    }

    @ViewBuilder
    private var content: some View {
        if records.isEmpty {
            CapsuleEmptyState(
                symbol: "list.clipboard",
                title: copy(
                    model.document.auditRecords.isEmpty
                        ? "audit.empty.title"
                        : "audit.filterEmpty.title"
                ),
                detail: copy(
                    model.document.auditRecords.isEmpty
                        ? "audit.empty.detail"
                        : "audit.filterEmpty.detail"
                ),
                actionTitle: model.document.auditRecords.isEmpty
                    ? nil
                    : copy("common.clear"),
                action: model.document.auditRecords.isEmpty ? nil : {
                    query = ""
                    selectedOutcome = nil
                    selectedKind = nil
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            CapsuleDataTable(
                rows: records.map(AuditRecordRow.init),
                selection: .constant(nil),
                minimumWidth: 780,
                axes: [.horizontal, .vertical]
            ) {
                columns
            } rowContent: { row in
                columns(row.record)
            }
            .padding(CapsuleSpacing.md)
        }
    }

    private var columns: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            column(copy("audit.column.time"), width: 170)
            column(copy("audit.column.event"), width: 210)
            column(copy("audit.column.outcome"), width: 110)
            column(copy("audit.column.summary"), width: 300)
        }
        .padding(.horizontal, CapsuleSpacing.sm)
    }

    private func columns(_ record: AuditRecord) -> some View {
        HStack(spacing: CapsuleSpacing.sm) {
            value(
                record.occurredAt.formatted(date: .abbreviated, time: .standard),
                width: 170,
                mono: true
            )
            value(record.kind.rawValue, width: 210, mono: true)
            StatusPill(
                text: copy("audit.outcome.\(record.outcome.rawValue)"),
                kind: record.outcome.capsuleStatusKind
            )
            .frame(width: 110, alignment: .leading)
            value(record.summary, width: 300)
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .accessibilityIdentifier("audit.row.\(record.id.uuidString)")
    }

    private func clearAudit() {
        showingClear = false
        Task { await model.clearAudit() }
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
            .lineLimit(2)
            .help(text)
            .textSelection(.enabled)
            .frame(width: width, alignment: .leading)
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct AuditRecordRow: Identifiable {
    let record: AuditRecord
    var id: UUID { record.id }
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
    @State private var section = SettingsSection.general
    @State private var timeout = 12
    @State private var metadataDocument = BackupFileDocument()
    @State private var showingMetadataExporter = false
    @State private var showingMetadataImporter = false
    @State private var pendingMetadataRestore: Data?
    @State private var showingMetadataRestoreReview = false
    @State private var showingAuditClear = false
    @State private var showingGallery = false

    init(
        model: AppModel,
        showingVault: Binding<Bool>,
        initialSection: SettingsSection = .general
    ) {
        self.model = model
        _showingVault = showingVault
        _section = State(initialValue: initialSection)
    }

    var body: some View {
        VStack(spacing: 0) {
            settingsHeader
            Divider().overlay(theme.palette.subtleBorder.color)
            GeometryReader { geometry in
                let layout = ToolsWorkspaceLayout(width: geometry.size.width)
                if layout == .split {
                    HStack(spacing: 0) {
                        settingsNavigation
                            .frame(width: 220)
                        Divider().overlay(theme.palette.subtleBorder.color)
                        sectionContent
                    }
                } else {
                    VStack(spacing: 0) {
                        compactNavigation
                        Divider().overlay(theme.palette.subtleBorder.color)
                        sectionContent
                    }
                }
            }
        }
        .background(theme.palette.mainBackground.color)
        .navigationTitle(copy("settings.title"))
        .onAppear { timeout = model.document.settings.probeTimeoutSeconds }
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
        .accessibilityHidden(showingMetadataRestoreReview || showingAuditClear)
        .overlay {
            if showingMetadataRestoreReview {
                ZStack {
                    theme.palette.appBackground.color.opacity(0.72)
                        .ignoresSafeArea()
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
            } else if showingAuditClear {
                ZStack {
                    theme.palette.appBackground.color.opacity(0.72)
                        .ignoresSafeArea()
                    CapsuleMessageModal(
                        symbol: "trash",
                        title: copy("audit.clear.title"),
                        detail: copy("audit.clear.detail"),
                        confirmTitle: copy("audit.clear.action"),
                        confirmRole: .danger,
                        cancelTitle: copy("common.cancel"),
                        confirm: {
                            showingAuditClear = false
                            Task { await model.clearAudit() }
                        },
                        cancel: { showingAuditClear = false }
                    )
                    .padding(CapsuleSpacing.lg)
                }
                .accessibilityIdentifier("audit.clear.review")
            }
        }
        .capsuleErrorOverlay(message: $model.alertMessage)
        .accessibilityIdentifier("settings.workspace")
    }

    private var settingsHeader: some View {
        HStack(alignment: .center, spacing: CapsuleSpacing.md) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(copy("settings.eyebrow"))
                    .font(CapsuleTypography.metadata)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Text(copy("settings.title"))
                    .font(CapsuleTypography.pageTitle)
                    .foregroundStyle(theme.palette.primaryText.color)
                Text(copy("settings.detail"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
            Spacer(minLength: CapsuleSpacing.sm)
            if showsGalleryControl {
                Button(copy("gallery.title")) { showingGallery = true }
                    .buttonStyle(.capsuleSecondary)
            }
            if section == .general {
                Button(copy("common.save")) { saveMetadataSettings() }
                    .buttonStyle(.capsulePrimary)
                    .accessibilityIdentifier("settings.save")
            }
        }
        .padding(.horizontal, CapsuleSpacing.lg)
        .frame(minHeight: 82)
    }

    private var settingsNavigation: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            ForEach(SettingsSection.allCases) { item in
                settingsSectionButton(item)
            }
            Spacer(minLength: 0)
        }
        .padding(CapsuleSpacing.md)
        .background(theme.palette.railBackground.color)
        .accessibilityIdentifier("settings.navigation")
    }

    private var compactNavigation: some View {
        ScrollView(.horizontal) {
            HStack(spacing: CapsuleSpacing.xs) {
                ForEach(SettingsSection.allCases) { item in
                    settingsSectionButton(item)
                }
            }
            .padding(CapsuleSpacing.sm)
        }
        .scrollIndicators(.hidden)
        .background(theme.palette.railBackground.color)
        .accessibilityIdentifier("settings.navigation")
    }

    private func settingsSectionButton(_ item: SettingsSection) -> some View {
        Button {
            section = item
        } label: {
            HStack(spacing: CapsuleSpacing.sm) {
                Image(systemName: item.symbol)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(copy(item.copyKey))
                Spacer(minLength: 0)
            }
            .font(CapsuleTypography.label)
            .foregroundStyle(
                section == item
                    ? theme.palette.primaryText.color
                    : theme.palette.secondaryText.color
            )
            .padding(.horizontal, CapsuleSpacing.sm)
            .frame(minHeight: CapsuleSize.navigationRowHeight)
            .background(
                section == item ? theme.palette.selection.color : .clear,
                in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
            )
            .overlay(alignment: .leading) {
                if section == item {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(theme.palette.accent.color)
                        .frame(width: 2, height: 24)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(section == item ? .isSelected : [])
        .accessibilityIdentifier("settings.section.\(item.rawValue)")
    }

    private var sectionContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                switch section {
                case .general:
                    generalSection
                case .security:
                    securitySection
                case .localData:
                    localDataSection
                case .terminal:
                    terminalSection
                }
            }
            .padding(CapsuleSpacing.lg)
            .frame(maxWidth: 920, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .accessibilityIdentifier("settings.content.\(section.rawValue)")
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
            appearancePanel
            languagePanel
            probePanel
            SurfacePanel {
                CapsuleSectionHeader(
                    title: copy("settings.refresh.title"),
                    detail: copy("settings.refresh.detail")
                )
                settingsValueRow(
                    copy("settings.refresh.cadence"),
                    copy("settings.refresh.cadence.value")
                )
                Text(copy("settings.refresh.boundary"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        }
    }

    private var securitySection: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
            SurfacePanel {
                VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                    CapsuleSectionHeader(
                        title: copy("settings.credential.title"),
                        detail: copy("settings.credential.detail")
                    )
                    HStack(spacing: CapsuleSpacing.sm) {
                        StatusPill(text: vaultState, kind: vaultStatusKind)
                        Spacer()
                        if model.vaultState == .unlocked {
                            Button(copy("settings.credential.lock")) {
                                Task { await model.lockVault() }
                            }
                            .buttonStyle(.capsuleDanger)
                        }
                        Button(copy("settings.credential.manage")) {
                            showingVault = true
                        }
                        .buttonStyle(.capsuleSecondary)
                    }
                    settingsValueRow(
                        copy("settings.credential.count"),
                        "\(model.document.credentialReferences.count)"
                    )
                    settingsValueRow(
                        copy("settings.credential.location"),
                        model.paths.vaultURL.path,
                        monospaced: true
                    )
                }
            }
            SurfacePanel {
                VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                    CapsuleSectionHeader(
                        title: copy("settings.trust.title"),
                        detail: copy("settings.trust.detail")
                    )
                    settingsValueRow(
                        copy("settings.trust.acceptedCount"),
                        "\(model.document.knownHosts.count)"
                    )
                    Label(
                        copy("settings.trust.failClosed"),
                        systemImage: "checkmark.shield"
                    )
                    .font(CapsuleTypography.body)
                    .foregroundStyle(theme.palette.primaryText.color)
                    Text(copy("settings.trust.cleanup"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
            }
        }
    }

    private var localDataSection: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
            SurfacePanel {
                VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                    CapsuleSectionHeader(
                        title: copy("settings.localData.title"),
                        detail: copy("settings.localData.detail")
                    )
                    settingsValueRow(
                        copy("settings.localData.directory"),
                        model.paths.dataDirectory.path,
                        monospaced: true
                    )
                    settingsValueRow(
                        copy("settings.localData.schema"),
                        "v\(model.document.formatVersion)"
                    )
                    settingsValueRow(
                        copy("settings.localData.permissions"),
                        "0700 / 0600",
                        monospaced: true
                    )
                    HStack(spacing: CapsuleSpacing.sm) {
                        Button(copy("settings.localData.export")) { exportMetadata() }
                            .buttonStyle(.capsuleSecondary)
                        Button(copy("settings.localData.restore")) {
                            showingMetadataImporter = true
                        }
                        .buttonStyle(.capsuleSecondary)
                    }
                }
            }
            SurfacePanel {
                VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                    CapsuleSectionHeader(
                        title: copy("settings.audit.title"),
                        detail: copy("settings.audit.detail")
                    )
                    settingsValueRow(
                        copy("settings.audit.count"),
                        "\(model.document.auditRecords.count)"
                    )
                    Button(copy("audit.clear.action")) { showingAuditClear = true }
                        .buttonStyle(.capsuleDanger)
                        .disabled(model.document.auditRecords.isEmpty)
                }
            }
        }
    }

    private var terminalSection: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
            SurfacePanel {
                VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                    CapsuleSectionHeader(
                        title: copy("settings.terminal.presentation.title"),
                        detail: copy("settings.terminal.presentation.detail")
                    )
                    settingsValueRow(
                        copy("settings.terminal.theme"),
                        copy("settings.terminal.theme.value")
                    )
                    settingsValueRow(
                        copy("settings.terminal.scrollback"),
                        "5,000"
                    )
                    Text(copy("settings.terminal.fixed.detail"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
            }
            SurfacePanel {
                VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                    CapsuleSectionHeader(
                        title: copy("settings.terminal.safety.title"),
                        detail: copy("settings.terminal.safety.detail")
                    )
                    settingsValueRow(
                        copy("settings.terminal.pasteLimit"),
                        ByteCountFormatter.string(
                            fromByteCount: Int64(TerminalPasteSafetyPolicy.maximumBytes),
                            countStyle: .memory
                        )
                    )
                    Label(
                        copy("settings.terminal.pasteReview"),
                        systemImage: "checkmark.shield"
                    )
                    .font(CapsuleTypography.body)
                    .foregroundStyle(theme.palette.primaryText.color)
                    Text(copy("settings.terminal.transcript"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
            }
        }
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
                    case .simplifiedChinese: copy("language.simplifiedChinese")
                    }
                } symbol: { _ in "globe" }
                .accessibilityIdentifier("settings.language")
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
        ProcessInfo.processInfo.environment["CAPSULE_SHOW_DESIGN_SYSTEM_GALLERY"] == "1"
    }

    private var vaultStatusKind: CapsuleStatusKind {
        switch model.vaultState {
        case .missing: .neutral
        case .locked: .warning
        case .unlocked: .healthy
        }
    }

    private var vaultState: String {
        switch model.vaultState {
        case .missing: copy("vault.missing")
        case .locked: copy("vault.locked")
        case .unlocked: copy("vault.unlocked")
        }
    }

    private func saveMetadataSettings() {
        Task {
            await model.saveSettings(
                AppSettings(
                    probeTimeoutSeconds: timeout,
                    preferDarkAppearance: model.document.settings.preferDarkAppearance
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
}
