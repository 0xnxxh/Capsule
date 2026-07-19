import CapsuleCore
import SwiftUI

struct HostDetailView: View {
    let model: AppModel
    @Bindable private var hostState: HostFeatureState
    @Bindable private var workspaceState: WorkspaceFeatureState
    @Bindable private var securityState: SecurityPromptFeatureState
    @Bindable private var terminalState: TerminalFeatureState
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host
    let compactHeader: Bool
    let openHostRail: (() -> Void)?
    let editAction: () -> Void
    let deleteAction: () -> Void
    @State private var section = HostWorkspaceSection.overview

    init(
        model: AppModel,
        host: CapsuleCore.Host,
        compactHeader: Bool,
        openHostRail: (() -> Void)?,
        editAction: @escaping () -> Void,
        deleteAction: @escaping () -> Void
    ) {
        self.model = model
        self.host = host
        self.compactHeader = compactHeader
        self.openHostRail = openHostRail
        self.editAction = editAction
        self.deleteAction = deleteAction
        self._hostState = Bindable(model.hostState)
        self._workspaceState = Bindable(model.workspaceState)
        self._securityState = Bindable(model.securityState)
        self._terminalState = Bindable(model.terminalState)
    }

    private var snapshot: HostSnapshot? { model.snapshot(for: host.id) }
    private var knownHost: KnownHostRecord? {
        workspaceState.document.knownHosts.first { $0.hostID == host.id }
    }
    private var recentActivity: [AuditRecord] {
        Array(
            workspaceState.document.auditRecords
                .filter { $0.hostID == host.id }
                .sorted { $0.occurredAt > $1.occurredAt }
                .prefix(4)
        )
    }
    private var health: HostHealth { model.health(for: host) }
    private var freshness: SnapshotFreshness {
        SnapshotFreshness(snapshot: snapshot, now: hostState.freshnessNow)
    }
    private var showsHistoricalMetrics: Bool {
        freshness.state == .stale || freshness.state == .lastKnown
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            hostTabs
            Divider()
            switch section {
            case .overview:
                overviewContent
            case .docker:
                RemoteDockerView(model: model, host: host)
            case .commands:
                featureContent { RemoteCommandView(model: model, host: host) }
            case .terminal:
                HostTerminalLauncher(model: model, host: host)
            case .audit:
                AuditLogView(model: model, hostID: host.id)
            }
        }
        .background(Theme.canvas)
        .onAppear {
            if ProcessInfo.processInfo.environment[
                "CAPSULE_REMOTE_DOCKER_UI_FIXTURE"
            ] == "1" {
                section = .docker
            }
        }
        .onChange(of: host.id) { _, _ in section = .overview }
    }

    private var header: some View {
        HStack(spacing: 14) {
            if let openHostRail {
                CapsuleIconButton(
                    symbol: "sidebar.left",
                    label: copy("shell.host.select.show"),
                    help: copy("shell.host.select.show"),
                    identifier: "workspace.host-rail.open",
                    action: openHostRail
                )
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: CapsuleSpacing.sm) {
                    Text(host.name)
                        .font(CapsuleTypography.pageTitle)
                        .foregroundStyle(theme.palette.primaryText.color)
                    StatusPill(
                        text: hostHealthLabel,
                        kind: hostHealthKind
                    )
                }
                Text("\(host.username)@\(host.hostname):\(host.port)")
                    .font(CapsuleTypography.mono)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Text(hostContext)
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.tertiaryText.color)
            }
            Spacer()
            if compactHeader {
                CapsuleIconButton(
                    symbol: "terminal",
                    label: copy("shell.host.openTerminal"),
                    help: copy("shell.host.openTerminal"),
                    identifier: "workspace.host-terminal",
                    action: { Task { await model.openTerminal(for: host) } }
                )
                .disabled(
                    securityState.vaultState != .unlocked
                        || terminalState.presentation != nil
                )
                CapsuleIconButton(
                    symbol: "arrow.clockwise",
                    label: copy("shell.host.refresh"),
                    help: copy("shell.host.refresh"),
                    identifier: "workspace.host-refresh",
                    action: {
                        Task {
                            await model.refresh(
                                hostID: host.id,
                                unsavedPassphrase: nil
                            )
                        }
                    }
                )
                .disabled(hostState.activeProbeHostIDs.contains(host.id))
            } else {
                Button(copy("shell.host.openTerminal"), systemImage: "terminal") {
                    Task { await model.openTerminal(for: host) }
                }
                .buttonStyle(.capsuleSecondary)
                .disabled(
                    model.vaultState != .unlocked
                        || model.terminalPresentation != nil
                )
                Button(copy("shell.host.refresh"), systemImage: "arrow.clockwise") {
                    Task {
                        await model.refresh(
                            hostID: host.id,
                            unsavedPassphrase: nil
                        )
                    }
                }
                .buttonStyle(.capsulePrimary)
                .disabled(model.activeProbeHostIDs.contains(host.id))
            }
            Menu {
                Button(copy("host.action.edit"), systemImage: "pencil", action: editAction)
                Button(
                    copy("host.action.delete"),
                    systemImage: "trash",
                    role: .destructive,
                    action: deleteAction
                )
            } label: {
                Image(systemName: "ellipsis")
                    .frame(
                        width: CapsuleSize.controlHeight,
                        height: CapsuleSize.controlHeight
                    )
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
        }
        .padding(.horizontal, 20)
        .frame(height: 72)
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }

    private var hostTabs: some View {
        CapsuleSegmentedControl(selection: $section) { copy($0.copyKey) }
            .padding(.horizontal, CapsuleSpacing.md)
            .padding(.vertical, CapsuleSpacing.sm)
            .accessibilityIdentifier("workspace.host-tabs")
    }

    private var overviewContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                snapshotState
                overview
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 320), spacing: 16)],
                    alignment: .leading,
                    spacing: 16
                ) {
                    connection
                    recentActivityPanel
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var snapshotState: some View {
        if model.activeProbeHostIDs.contains(host.id) {
            SurfacePanel {
                HStack(alignment: .top, spacing: CapsuleSpacing.md) {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                        Text(copy("host.snapshot.loading.title"))
                            .font(CapsuleTypography.sectionTitle)
                        Text(copy("host.snapshot.loading.detail"))
                            .font(CapsuleTypography.caption)
                            .foregroundStyle(theme.palette.secondaryText.color)
                    }
                }
            }
            .accessibilityIdentifier("host.snapshot.loading")
        } else {
            switch freshness.state {
            case .neverRefreshed:
                SurfacePanel {
                    Label {
                        VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                            Text(copy("host.snapshot.never.title"))
                                .font(CapsuleTypography.sectionTitle)
                            Text(copy("host.snapshot.never.detail"))
                                .font(CapsuleTypography.caption)
                                .foregroundStyle(theme.palette.secondaryText.color)
                        }
                    } icon: {
                        Image(systemName: "questionmark.circle")
                            .foregroundStyle(theme.palette.info.color)
                    }
                }
                .accessibilityIdentifier("host.snapshot.never")
            case .stale, .lastKnown:
                SnapshotAgeBanner(freshness: freshness)
            case .unavailable:
                FailurePanel(
                    category: copy("host.snapshot.offline.title"),
                    summary: copy("host.snapshot.offline.detail"),
                    evidence: failureEvidence,
                    recovery: copy("host.snapshot.offline.recovery"),
                    retry: {
                        Task {
                            await model.refresh(
                                hostID: host.id,
                                unsavedPassphrase: nil
                            )
                        }
                    }
                )
                .accessibilityIdentifier("host.snapshot.offline")
            case .fresh:
                FreshSnapshotBanner(sampledAt: freshness.sampledAt)
            }
        }
    }

    private var failureEvidence: String? {
        guard let failure = freshness.failure else { return nil }
        return "[\(failure.stage.rawValue)/\(failure.code)] \(failure.message)"
    }

    private func featureContent<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView {
            content()
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 12) {
            CapsuleSectionHeader(
                title: copy("host.overview.title"),
                detail: hostHealthLabel
            )
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                MetricView(
                    title: copy("host.metric.latency"),
                    value: snapshot?.latencyMilliseconds.map { "\(Int($0)) ms" } ?? copy("common.unknown"),
                    isHistorical: showsHistoricalMetrics
                )
                MetricView(title: copy("host.metric.cpu"), value: percent(snapshot?.cpuPercent), isHistorical: showsHistoricalMetrics)
                MetricView(title: copy("host.metric.memory"), value: percent(snapshot?.memoryPercent), isHistorical: showsHistoricalMetrics)
                MetricView(title: copy("host.metric.rootDisk"), value: percent(snapshot?.diskPercent), isHistorical: showsHistoricalMetrics)
                MetricView(title: copy("host.metric.uptime"), value: uptime(snapshot?.uptimeSeconds), isHistorical: showsHistoricalMetrics)
                MetricView(
                    title: copy("host.metric.sampled"),
                    value: snapshot?.sampledAt?.formatted(date: .abbreviated, time: .shortened) ?? copy("common.never"),
                    isHistorical: showsHistoricalMetrics
                )
            }
            if let errors = snapshot?.fieldErrors, !errors.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(errors.keys.sorted(), id: \.self) { key in
                        Label("\(key): \(errors[key] ?? copy("common.unknown"))", systemImage: "questionmark.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var connection: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("host.connection.title"),
                    detail: copy("host.connection.detail")
                )
                connectionRow("host.connection.address", host.hostname)
                connectionRow("host.connection.port", String(host.port))
                connectionRow("host.connection.username", host.username)
                connectionRow(
                    "host.connection.credential",
                    model.credentialReference(for: host)?.displayName
                        ?? copy("common.missing")
                )
                connectionRow(
                    "host.connection.knownHost",
                    knownHost?.fingerprint ?? copy("host.connection.notVerified")
                )
                connectionRow(
                    "host.connection.defaultPath",
                    host.defaultRemotePath.isEmpty
                        ? copy("common.notSet")
                        : host.defaultRemotePath
                )
                connectionRow(
                    "host.connection.tags",
                    host.tags.isEmpty
                        ? copy("common.none")
                        : host.tags.joined(separator: ", ")
                )
            }
        }
    }

    private var recentActivityPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("host.activity.title"),
                    detail: copy("host.activity.detail")
                ) {
                    Button(copy("host.activity.viewAll")) { section = .audit }
                        .buttonStyle(.capsuleSecondary)
                }
                if recentActivity.isEmpty {
                    Text(copy("host.activity.empty"))
                        .font(CapsuleTypography.body)
                        .foregroundStyle(theme.palette.secondaryText.color)
                } else {
                    ForEach(recentActivity) { record in
                        HStack(alignment: .top, spacing: CapsuleSpacing.sm) {
                            Image(systemName: auditSymbol(record.outcome))
                                .foregroundStyle(auditColor(record.outcome))
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                                Text(record.summary)
                                    .font(CapsuleTypography.label)
                                    .foregroundStyle(theme.palette.primaryText.color)
                                    .lineLimit(2)
                                Text(
                                    record.occurredAt.formatted(
                                        date: .abbreviated,
                                        time: .shortened
                                    )
                                )
                                .font(CapsuleTypography.metadata)
                                .foregroundStyle(theme.palette.tertiaryText.color)
                            }
                            Spacer(minLength: CapsuleSpacing.sm)
                            StatusPill(
                                text: auditOutcomeLabel(record.outcome),
                                kind: auditStatusKind(record.outcome)
                            )
                        }
                    }
                }
            }
        }
    }

    private func percent(_ value: Double?) -> String {
        value.map { "\(Int($0))%" } ?? copy("common.unknown")
    }

    private func uptime(_ value: Double?) -> String {
        guard let value else { return copy("common.unknown") }
        return Duration.seconds(value).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated))
    }

    private var hostContext: String {
        [copy("host.environment.\(host.environment.rawValue)"), host.group]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private var hostHealthLabel: String {
        switch health.state {
        case .healthy: copy("host.health.healthy")
        case .warning: copy("host.health.warning")
        case .stale: copy("host.health.stale")
        case .offline: copy("host.health.offline")
        case .unknown: copy("host.health.unknown")
        }
    }

    private var hostHealthKind: CapsuleStatusKind {
        switch health.state {
        case .healthy: .healthy
        case .warning, .stale: .warning
        case .offline: .danger
        case .unknown: .neutral
        }
    }

    private func connectionRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: CapsuleSpacing.md) {
            Text(copy(key))
                .font(CapsuleTypography.label)
                .foregroundStyle(theme.palette.secondaryText.color)
            Spacer()
            Text(value)
                .font(CapsuleTypography.mono)
                .foregroundStyle(theme.palette.primaryText.color)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
    }

    private func auditOutcomeLabel(_ outcome: AuditOutcome) -> String {
        copy("host.activity.outcome.\(outcome.rawValue)")
    }

    private func auditStatusKind(_ outcome: AuditOutcome) -> CapsuleStatusKind {
        switch outcome {
        case .success: .healthy
        case .failure: .danger
        case .cancelled: .neutral
        case .blocked: .warning
        }
    }

    private func auditColor(_ outcome: AuditOutcome) -> Color {
        switch outcome {
        case .success: theme.palette.accent.color
        case .failure: theme.palette.danger.color
        case .cancelled: theme.palette.secondaryText.color
        case .blocked: theme.palette.warning.color
        }
    }

    private func auditSymbol(_ outcome: AuditOutcome) -> String {
        switch outcome {
        case .success: "checkmark.circle"
        case .failure: "xmark.circle"
        case .cancelled: "minus.circle"
        case .blocked: "hand.raised"
        }
    }
}

private struct HostTerminalLauncher: View {
    @Bindable var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host

    var body: some View {
        CapsuleEmptyState(
            symbol: "terminal",
            title: copy("shell.host.terminal.title"),
            detail: copy("shell.host.terminal.detail"),
            actionTitle: copy("shell.host.openTerminal"),
            action: { Task { await model.openTerminal(for: host) } }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.palette.mainBackground.color)
        .disabled(
            model.vaultState != .unlocked
                || model.terminalPresentation != nil
        )
        .accessibilityIdentifier("workspace.host-terminal-launcher")
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct SnapshotAgeBanner: View {
    @Environment(\.locale) private var locale
    let freshness: SnapshotFreshness

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: freshness.state == .lastKnown ? "wifi.slash" : "clock.badge.exclamationmark")
                .foregroundStyle(freshness.state == .lastKnown ? Theme.danger : Theme.warning)
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    copy(
                        freshness.state == .lastKnown
                            ? "host.snapshot.lastKnown.title"
                            : "host.snapshot.stale.title"
                    )
                )
                    .fontWeight(.semibold)
                Text(message)
                if let failure = freshness.failure {
                    Text("[\(failure.stage.rawValue)/\(failure.code)] \(failure.message)")
                        .font(CapsuleTypography.mono)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if let sampledAt = freshness.sampledAt {
                    Text(
                        CapsuleCopy.formatted(
                            "host.snapshot.sampled",
                            locale: locale,
                            sampledAt.formatted(
                                date: .abbreviated,
                                time: .shortened
                            )
                        )
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bannerColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(bannerColor.opacity(0.35)))
    }

    private var message: String {
        if freshness.failure != nil {
            return copy("host.snapshot.lastKnown.detail")
        }
        if freshness.restoredAt != nil {
            return copy("host.snapshot.restored.detail")
        }
        return copy("host.snapshot.stale.detail")
    }

    private var bannerColor: Color {
        freshness.state == .lastKnown ? Theme.danger : Theme.warning
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct FreshSnapshotBanner: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let sampledAt: Date?

    var body: some View {
        SurfacePanel {
            HStack(alignment: .top, spacing: CapsuleSpacing.md) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(theme.palette.accent.color)
                VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                    Text(copy("host.snapshot.fresh.title"))
                        .font(CapsuleTypography.sectionTitle)
                    Text(copy("host.snapshot.fresh.detail"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                    if let sampledAt {
                        Text(
                            CapsuleCopy.formatted(
                                "host.snapshot.sampled",
                                locale: locale,
                                sampledAt.formatted(
                                    date: .abbreviated,
                                    time: .shortened
                                )
                            )
                        )
                        .font(CapsuleTypography.metadata)
                        .foregroundStyle(theme.palette.tertiaryText.color)
                    }
                }
                Spacer()
                StatusPill(
                    text: copy("host.snapshot.fresh.live"),
                    kind: .healthy
                )
            }
        }
        .accessibilityIdentifier("host.snapshot.fresh")
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct MetricView: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let title: String
    let value: String
    let isHistorical: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 18, weight: .medium, design: .monospaced))
            if isHistorical {
                Text(CapsuleCopy.localized("host.metric.historical", locale: locale))
                    .font(.caption2)
                    .foregroundStyle(Theme.warning)
            }
        }
        .padding(CapsuleSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            theme.palette.panelBackground.color,
            in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
        )
        .overlay {
            RoundedRectangle(cornerRadius: CapsuleRadius.control)
                .stroke(theme.palette.subtleBorder.color)
        }
    }
}

struct SectionHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
    }
}
