import CapsuleCore
import SwiftUI

struct HostRail: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @Binding var editorDraft: HostDraft?
    let isDrawer: Bool
    let workspaceFocus: FocusState<WorkspaceFocus?>.Binding
    let close: () -> Void
    @State private var search = ""
    @FocusState private var searchFocused: Bool

    private var filteredHosts: [CapsuleCore.Host] {
        guard !search.isEmpty else { return model.visibleHosts }
        return model.visibleHosts.filter { host in
            [
                host.name, host.hostname, host.username, host.group,
                host.tags.joined(separator: " ")
            ]
            .joined(separator: " ")
            .localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: CapsuleSpacing.sm) {
                CapsuleField(
                    label: copy("shell.command.searchHosts"),
                    hint: "⌘K",
                    error: nil
                ) {
                    TextField(
                        copy("shell.host.searchPlaceholder"),
                        text: $search
                    )
                    .focused($searchFocused)
                    .accessibilityIdentifier("workspace.host-search")
                }
                CapsuleSegmentedControl(selection: hostFilter) { value in
                    value == .allHosts
                        ? copy("shell.host.all")
                        : copy("shell.host.needsAttention")
                }
                .accessibilityIdentifier("workspace.host-filter")
            }
            .padding(CapsuleSpacing.sm)
            Divider().overlay(theme.palette.subtleBorder.color)
            hostList
        }
        .background(theme.palette.railBackground.color)
        .accessibilityIdentifier("workspace.host-rail")
        .onChange(of: model.shellCommand, initial: true) { _, command in
            guard command == .focusHostSearch else { return }
            searchFocused = true
            model.shellCommand = nil
        }
    }

    private var header: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(copy("shell.app.hosts").uppercased(with: locale))
                    .font(CapsuleTypography.metadata.weight(.semibold))
                    .foregroundStyle(theme.palette.tertiaryText.color)
                Text(
                    model.destination == .unhealthy
                        ? copy("shell.host.needsAttention")
                        : copy("shell.host.all")
                )
                .font(CapsuleTypography.sectionTitle)
                .foregroundStyle(theme.palette.primaryText.color)
            }
            Spacer()
            CapsuleIconButton(
                symbol: "plus",
                label: copy("shell.host.add"),
                help: model.vaultState == .unlocked
                    ? copy("shell.host.add")
                    : copy("shell.host.add.unlock"),
                identifier: "workspace.host-add",
                action: { editorDraft = HostDraft() }
            )
            .disabled(model.vaultState != .unlocked)
            if isDrawer {
                CapsuleIconButton(
                    symbol: "xmark",
                    label: copy("shell.host.close"),
                    help: copy("shell.host.close"),
                    identifier: "workspace.host-rail.close",
                    action: close
                )
                .focusable()
                .focused(workspaceFocus, equals: .drawerClose)
            }
        }
        .padding(CapsuleSpacing.md)
        .frame(minHeight: 68)
    }

    @ViewBuilder
    private var hostList: some View {
        if filteredHosts.isEmpty {
            CapsuleEmptyState(
                symbol: "server.rack",
                title: model.document.hosts.isEmpty
                    ? copy("shell.host.empty.noHosts")
                    : copy("shell.host.empty.noMatches"),
                detail: model.vaultState == .unlocked
                    ? copy("shell.host.empty.addDetail")
                    : copy("shell.host.empty.lockedDetail"),
                actionTitle: nil,
                action: nil
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filteredHosts) { host in
                        HostRow(
                            host: host,
                            snapshot: model.snapshot(for: host.id),
                            health: model.health(for: host),
                            isSelected: model.selectedHostID == host.id,
                            isRefreshing: model.activeProbeHostIDs.contains(host.id)
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Task {
                                await model.selectHost(host.id)
                                if isDrawer { close() }
                            }
                        }
                        .accessibilityIdentifier(
                            "workspace.host.\(host.id.uuidString)"
                        )
                    }
                }
            }
        }
    }

    private var hostFilter: Binding<HostFilter> {
        Binding(
            get: {
                model.destination == .unhealthy
                    ? .needsAttention
                    : .allHosts
            },
            set: {
                model.destination = $0 == .allHosts
                    ? .allHosts
                    : .unhealthy
            }
        )
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct HostRow: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host
    let snapshot: HostSnapshot?
    let health: HostHealth
    let isSelected: Bool
    let isRefreshing: Bool

    var body: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            Circle().fill(statusColor).frame(width: 8, height: 8)
                .accessibilityLabel(healthLabel)
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                HStack {
                    Text(host.name).font(CapsuleTypography.label).lineLimit(1)
                    Spacer()
                    if isRefreshing { ProgressView().controlSize(.small) }
                    StatusPill(text: healthLabel, kind: healthKind)
                }
                Text("\(host.username)@\(host.hostname):\(host.port)")
                    .font(CapsuleTypography.caption.monospaced())
                    .foregroundStyle(theme.palette.secondaryText.color)
                    .lineLimit(1)
                    .help("\(host.username)@\(host.hostname):\(host.port)")
                HStack {
                    Text(copy("host.environment.\(host.environment.rawValue)"))
                    if !host.group.isEmpty { Text("· \(host.group)") }
                    Spacer()
                    Text(latencyText)
                        .font(CapsuleTypography.metadata.monospaced())
                        .foregroundStyle(statusColor)
                }
                .font(CapsuleTypography.metadata)
                .foregroundStyle(theme.palette.tertiaryText.color)
                .lineLimit(1)
            }
        }
        .padding(.horizontal, CapsuleSpacing.sm)
        .frame(minHeight: 72)
        .background(isSelected ? theme.palette.selection.color : Color.clear)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle().fill(theme.palette.accent.color).frame(width: 3)
            }
        }
        .overlay(alignment: .bottom) {
            Divider().overlay(theme.palette.subtleBorder.color)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(host.name), \(healthLabel)")
    }

    private var latencyText: String {
        switch health.freshness {
        case .lastKnown: copy("shell.host.freshness.lastKnown")
        case .stale: copy("shell.host.freshness.stale")
        case .unavailable: copy("shell.host.freshness.offline")
        case .neverRefreshed: "—"
        case .fresh:
            snapshot?.latencyMilliseconds.map { "\(Int($0)) ms" } ?? "—"
        }
    }

    private var statusColor: Color {
        switch health.state {
        case .healthy: theme.palette.accent.color
        case .warning, .stale: theme.palette.warning.color
        case .offline: theme.palette.danger.color
        case .unknown: theme.palette.secondaryText.color
        }
    }

    private var healthLabel: String {
        switch health.state {
        case .healthy: copy("host.health.healthy")
        case .warning: copy("host.health.warning")
        case .stale: copy("host.health.stale")
        case .offline: copy("host.health.offline")
        case .unknown: copy("host.health.unknown")
        }
    }

    private var healthKind: CapsuleStatusKind {
        switch health.state {
        case .healthy: .healthy
        case .warning, .stale: .warning
        case .offline: .danger
        case .unknown: .neutral
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
