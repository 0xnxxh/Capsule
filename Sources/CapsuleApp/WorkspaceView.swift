import CapsuleCore
import SwiftUI

struct WorkspaceView: View {
    @ObservedObject var model: AppModel
    @State private var editorDraft: HostDraft?
    @State private var showingVault = false
    @State private var showingDelete = false
    @State private var deleteCredential = false

    var body: some View {
        HSplitView {
            SidebarView(model: model, showingVault: $showingVault)
                .frame(minWidth: 220, idealWidth: 220, maxWidth: 220)
            if model.destination != .localRuntime {
                HostListView(model: model, editorDraft: $editorDraft)
                    .frame(minWidth: 320, idealWidth: 360, maxWidth: 420)
            }
            detail
                .frame(minWidth: 360, maxWidth: .infinity)
        }
        .background(Theme.canvas)
        .sheet(item: $editorDraft) { draft in
            HostEditorSheet(
                model: model,
                initialDraft: draft,
                isNew: draft.hostID == nil
            )
        }
        .sheet(isPresented: $showingVault) {
            VaultSheet(model: model)
        }
        .sheet(item: Binding(
            get: {
                guard model.pendingTrust?.terminalRequest == nil else {
                    return nil
                }
                return model.pendingTrust
            },
            set: { model.pendingTrust = $0 }
        )) { trust in
            KnownHostSheet(model: model, trust: trust)
        }
        .sheet(
            isPresented: Binding(
                get: { model.terminalPresentation != nil },
                set: {
                    if !$0,
                       model.terminalPresentation?.isTerminal == true {
                        Task { await model.dismissTerminal() }
                    } else if !$0 {
                        Task { await model.abortPendingTerminal() }
                    }
                }
            )
        ) {
            TerminalView(model: model)
                .interactiveDismissDisabled(
                    model.terminalPresentation?.isTerminal != true
                )
        }
        .sheet(
            isPresented: Binding(
                get: {
                    guard case .terminal = model.pendingPassphrase else {
                        return model.pendingPassphrase != nil
                    }
                    return false
                },
                set: { if !$0 { model.pendingPassphrase = nil } }
            )
        ) {
            PassphraseSheet(model: model)
        }
        .alert(
            "Capsule",
            isPresented: Binding(
                get: { model.alertMessage != nil },
                set: { if !$0 { model.alertMessage = nil } }
            )
        ) {
            Button("OK") { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
        .confirmationDialog(
            "Delete Host?",
            isPresented: $showingDelete,
            titleVisibility: .visible
        ) {
            Toggle("Also delete the credential entry", isOn: $deleteCredential)
            Button("Delete Host", role: .destructive) {
                guard let host = model.selectedHost else { return }
                Task { await model.deleteHost(host, deleteCredential: deleteCredential) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Snapshots and the trusted host key for this Host will be deleted. Credential deletion is optional.")
        }
        .overlay {
            if let blocker = model.startupBlocker {
                ContentUnavailableView(
                    "Local Data Needs Attention",
                    systemImage: "exclamationmark.triangle",
                    description: Text(blocker)
                )
                .padding(32)
                .background(Theme.canvas.opacity(0.96))
            } else if !model.isReady {
                ProgressView("Loading local workspace…")
                    .padding(24)
                    .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch model.destination {
        case .localRuntime:
            LocalRuntimeView(model: model)
        case .snippets:
            CommandSnippetLibraryView(model: model)
        case .audit:
            AuditLogView(model: model)
        case .settings:
            SettingsView(model: model, showingVault: $showingVault)
        case .allHosts, .unhealthy:
            if let host = model.selectedHost {
                HostDetailView(
                    model: model,
                    host: host,
                    editAction: {
                        editorDraft = HostDraft(
                            host: host,
                            reference: model.credentialReference(for: host)
                        )
                    },
                    deleteAction: {
                        deleteCredential = false
                        showingDelete = true
                    }
                )
            } else {
                ContentUnavailableView(
                    "Select a Host",
                    systemImage: "sidebar.right",
                    description: Text("Host details and last-known status appear here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.canvas)
            }
        }
    }
}

private struct SidebarView: View {
    @ObservedObject var model: AppModel
    @Binding var showingVault: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Capsule", systemImage: "server.rack")
                .font(.headline)
            Text("SAFE HOST VISIBILITY")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Divider()
            sidebarButton("All Hosts", icon: "rectangle.stack", destination: .allHosts)
            sidebarButton("Unhealthy", icon: "waveform.path.ecg", destination: .unhealthy)
            sidebarButton("Local Runtime", icon: "shippingbox", destination: .localRuntime)
            sidebarButton("Command Snippets", icon: "chevron.left.forwardslash.chevron.right", destination: .snippets)
            Spacer()
            HStack {
                Circle()
                    .fill(vaultColor)
                    .frame(width: 7, height: 7)
                Text(vaultLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Vault") { showingVault = true }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
            }
            Divider()
            sidebarButton("Audit Log", icon: "list.clipboard", destination: .audit)
            sidebarButton("Settings", icon: "gearshape", destination: .settings)
        }
        .font(.system(size: 13))
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.sidebar)
    }

    private func sidebarButton(
        _ title: String,
        icon: String,
        destination: AppModel.Destination
    ) -> some View {
        Button {
            model.destination = destination
        } label: {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                if destination == .allHosts { Text("\(model.document.hosts.count)") }
            }
            .foregroundStyle(model.destination == destination ? Theme.primaryText : .secondary)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(
                model.destination == destination ? Theme.elevated : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var vaultLabel: String {
        switch model.vaultState {
        case .missing: "Vault not created"
        case .locked: "Vault locked"
        case .unlocked: "Vault unlocked"
        }
    }

    private var vaultColor: Color {
        switch model.vaultState {
        case .missing: Theme.warning
        case .locked: .secondary
        case .unlocked: Theme.accent
        }
    }
}

private struct HostListView: View {
    @ObservedObject var model: AppModel
    @Binding var editorDraft: HostDraft?
    @State private var search = ""

    private var filteredHosts: [CapsuleCore.Host] {
        guard !search.isEmpty else { return model.visibleHosts }
        return model.visibleHosts.filter { host in
            [host.name, host.hostname, host.username, host.group, host.tags.joined(separator: " ")]
                .joined(separator: " ")
                .localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.destination == .unhealthy ? "Unhealthy" : "All Hosts")
                    .font(.headline)
                Spacer()
                Button("Add Host", systemImage: "plus") {
                    editorDraft = HostDraft()
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(model.vaultState != .unlocked)
                .help(model.vaultState == .unlocked ? "Add Host" : "Unlock the Vault before adding a Host")
            }
            .padding(16)
            TextField("Search Hosts", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            Divider()
            if filteredHosts.isEmpty {
                ContentUnavailableView(
                    model.document.hosts.isEmpty ? "No Hosts" : "No Matching Hosts",
                    systemImage: "server.rack",
                    description: Text(
                        model.vaultState == .unlocked
                            ? "Add a Host to begin known-host verification and read-only status checks."
                            : "Unlock the encrypted credential Vault to add a Host."
                    )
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
                            .contentShape(Rectangle())
                            .onTapGesture {
                                Task { await model.selectHost(host.id) }
                            }
                        }
                    }
                }
            }
        }
        .background(Theme.panel)
    }
}

private struct HostRow: View {
    let host: CapsuleCore.Host
    let snapshot: HostSnapshot?
    let health: HostHealth
    let isSelected: Bool
    let isRefreshing: Bool

    var body: some View {
        HStack(spacing: 10) {
            Rectangle()
                .fill(isSelected ? Theme.accent : .clear)
                .frame(width: 3)
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
                .accessibilityLabel(health.reason)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(host.name).fontWeight(.semibold).lineLimit(1)
                    Spacer()
                    if isRefreshing { ProgressView().controlSize(.small) }
                    Text(latencyText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(statusColor)
                }
                Text("\(host.username)@\(host.hostname):\(host.port)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    Text(host.environment.rawValue)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 4))
                    Spacer()
                    metric("cpu", health.showsCurrentMetrics ? snapshot?.cpuPercent : nil)
                    metric("mem", health.showsCurrentMetrics ? snapshot?.memoryPercent : nil)
                    metric("disk", health.showsCurrentMetrics ? snapshot?.diskPercent : nil)
                }
            }
            .padding(.vertical, 8)
            .padding(.trailing, 12)
        }
        .frame(height: 72)
        .background(isSelected ? Theme.elevated : Color.clear)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(host.name), \(health.reason)")
    }

    private func metric(_ label: String, _ value: Double?) -> some View {
        Text(value.map { "\(label) \(Int($0))%" } ?? "\(label) —")
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(.secondary)
    }

    private var latencyText: String {
        switch health.freshness {
        case .lastKnown: "LAST-KNOWN"
        case .stale: "STALE"
        case .unavailable: "OFFLINE"
        case .neverRefreshed: "—"
        case .fresh: snapshot?.latencyMilliseconds.map { "\(Int($0)) ms" } ?? "—"
        }
    }

    private var statusColor: Color {
        switch health.state {
        case .healthy: Theme.accent
        case .warning: Theme.warning
        case .stale: Theme.warning
        case .offline: Theme.danger
        case .unknown: .secondary
        }
    }
}

enum Theme {
    static let canvas = Color(red: 0.043, green: 0.051, blue: 0.063)
    static let sidebar = Color(red: 0.063, green: 0.075, blue: 0.094)
    static let panel = Color(red: 0.082, green: 0.098, blue: 0.133)
    static let elevated = Color(red: 0.106, green: 0.125, blue: 0.165)
    static let border = Color(red: 0.145, green: 0.169, blue: 0.212)
    static let primaryText = Color(red: 0.949, green: 0.961, blue: 0.973)
    static let accent = Color(red: 0.4, green: 0.89, blue: 0.71)
    static let warning = Color(red: 0.965, green: 0.776, blue: 0.357)
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.42)
}
