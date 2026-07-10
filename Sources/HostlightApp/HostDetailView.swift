import HostlightCore
import SwiftUI

struct HostDetailView: View {
    @ObservedObject var model: AppModel
    let host: HostlightCore.Host
    let editAction: () -> Void
    let deleteAction: () -> Void

    private var snapshot: HostSnapshot? { model.snapshot(for: host.id) }
    private var health: HostHealth { model.health(for: host) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let failure = snapshot?.failure {
                        LastKnownBanner(failure: failure, sampledAt: snapshot?.sampledAt)
                    }
                    overview
                    connection
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Theme.canvas)
    }

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(host.name).font(.title3.weight(.semibold))
                Text("\(host.username)@\(host.hostname):\(host.port) · \(host.environment.rawValue)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Refresh", systemImage: "arrow.clockwise") {
                Task { await model.refresh(hostID: host.id, unsavedPassphrase: nil) }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .disabled(model.activeProbeHostIDs.contains(host.id))
            Menu {
                Button("Edit Host", systemImage: "pencil", action: editAction)
                Button("Delete Host", systemImage: "trash", role: .destructive, action: deleteAction)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 32)
        }
        .padding(.horizontal, 20)
        .frame(height: 72)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Overview", subtitle: health.reason)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                MetricView(title: "Latency", value: snapshot?.latencyMilliseconds.map { "\(Int($0)) ms" } ?? "Unknown")
                MetricView(title: "CPU", value: percent(snapshot?.cpuPercent))
                MetricView(title: "Memory", value: percent(snapshot?.memoryPercent))
                MetricView(title: "Root Disk", value: percent(snapshot?.diskPercent))
                MetricView(title: "Uptime", value: uptime(snapshot?.uptimeSeconds))
                MetricView(title: "Sampled", value: snapshot?.sampledAt.formatted(date: .abbreviated, time: .shortened) ?? "Never")
            }
            if let errors = snapshot?.fieldErrors, !errors.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(errors.keys.sorted(), id: \.self) { key in
                        Label("\(key): \(errors[key] ?? "Unknown")", systemImage: "questionmark.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Connection", subtitle: "SSH trust and credential metadata")
            LabeledContent("Address", value: host.hostname)
            LabeledContent("Port", value: String(host.port))
            LabeledContent("Username", value: host.username)
            LabeledContent("Credential", value: model.credentialReference(for: host)?.displayName ?? "Missing")
            LabeledContent("Default remote path", value: host.defaultRemotePath.isEmpty ? "Not set" : host.defaultRemotePath)
            LabeledContent("Tags", value: host.tags.isEmpty ? "None" : host.tags.joined(separator: ", "))
        }
        .font(.system(size: 13))
    }

    private func percent(_ value: Double?) -> String {
        value.map { "\(Int($0))%" } ?? "Unknown"
    }

    private func uptime(_ value: Double?) -> String {
        guard let value else { return "Unknown" }
        return Duration.seconds(value).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated))
    }
}

private struct LastKnownBanner: View {
    let failure: ProbeFailure
    let sampledAt: Date?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "wifi.slash").foregroundStyle(Theme.danger)
            VStack(alignment: .leading, spacing: 4) {
                Text("Last-Known View").fontWeight(.semibold)
                Text(failure.message)
                if let sampledAt {
                    Text("Showing snapshot from \(sampledAt.formatted(date: .abbreviated, time: .shortened)).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.danger.opacity(0.35)))
    }
}

private struct MetricView: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size: 18, weight: .medium, design: .monospaced))
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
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
