import CapsuleCore
import SwiftUI

struct RemoteDockerView: View {
    @ObservedObject var model: AppModel
    let host: CapsuleCore.Host
    @State private var mutationDraft: RemoteDockerMutationDraft?

    private var presentation: RemoteDockerPresentation {
        model.remoteDockerPresentation(for: host)
    }

    private var snapshot: RemoteDockerSnapshot? {
        presentation.state.lastSuccess
    }

    private var freshness: RemoteDockerSnapshotFreshness {
        presentation.freshness(now: model.freshnessNow)
    }

    private var isRunning: Bool {
        model.activeRemoteDockerRequest?.hostID == host.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            status
            RemoteDockerMutationStatusView(
                model: model,
                host: host,
                mutation: presentation.mutation
            )
            if let snapshot {
                discovery(snapshot)
                images(snapshot.images)
                containers(snapshot)
                compose(snapshot)
                detail(presentation.detail)
            } else if freshness.state == .neverRefreshed {
                ContentUnavailableView(
                    "Docker Not Sampled",
                    systemImage: "shippingbox",
                    description: Text(
                        "Run a manual read for this Host. Capsule will not install Docker, use sudo, or change daemon permissions."
                    )
                )
                .frame(minHeight: 150)
            }
        }
        .padding(16)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
        .sheet(item: $mutationDraft) { draft in
            RemoteDockerMutationForm(
                host: host,
                draft: draft,
                submit: { action in
                    mutationDraft = nil
                    Task {
                        await model.prepareRemoteDockerMutation(
                            action,
                            hostID: host.id
                        )
                    }
                },
                cancel: { mutationDraft = nil }
            )
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                SectionHeader(
                    title: "Docker & Compose",
                    subtitle: "Typed CLI truth and mutations over the verified Host SSH transport"
                )
                Label(
                    "\(host.name) · \(host.username)@\(host.hostname):\(host.port) · \(host.environment.rawValue)",
                    systemImage: "server.rack"
                )
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            Spacer()
            if isRunning {
                ProgressView().controlSize(.small)
                Button("Cancel", role: .destructive) {
                    Task { await model.cancelRemoteDocker() }
                }
            } else {
                Button("Refresh Docker", systemImage: "arrow.clockwise") {
                    Task { await model.refreshRemoteDocker(hostID: host.id) }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(model.vaultState != .unlocked)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if freshness.state != .neverRefreshed {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: statusIcon)
                    .foregroundStyle(statusColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(statusTitle).fontWeight(.semibold)
                    if let failure = freshness.failure {
                        Text(failure.displayMessage)
                    } else if freshness.state == .stale {
                        Text("This Docker sample is outside the 10-minute freshness window.")
                    } else {
                        Text("This is sampled remote CLI state, not a local resource database.")
                    }
                    if let sampledAt = freshness.sampledAt {
                        Text("Sampled \(sampledAt.formatted(date: .abbreviated, time: .standard)).")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .font(.caption)
            .padding(10)
            .background(statusColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(statusColor.opacity(0.3)))
        }
        if presentation.auditPersistenceFailed {
            Label(
                "The read completed, but its Audit record could not be saved.",
                systemImage: "exclamationmark.triangle"
            )
            .font(.caption)
            .foregroundStyle(Theme.warning)
        }
    }

    private func discovery(_ snapshot: RemoteDockerSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: "Discovery & Capability",
                subtitle: "Binary, daemon access, versions, and structured-output probes"
            )
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 145), spacing: 12)],
                spacing: 10
            ) {
                DockerMetric(title: "Docker CLI", value: version(snapshot.capabilityVersion.dockerCLI))
                DockerMetric(title: "Daemon", value: snapshot.capabilityVersion.engine == nil ? "Unavailable" : "Accessible")
                DockerMetric(title: "Engine", value: version(snapshot.capabilityVersion.engine))
                DockerMetric(title: "API", value: snapshot.capabilityVersion.apiVersion ?? "Unknown")
                DockerMetric(title: "Compose", value: composeValue(snapshot.composeAvailability))
                DockerMetric(title: "Capability schema", value: "v\(snapshot.capabilityVersion.schemaVersion)")
            }
            Text(snapshot.capabilityVersion.capabilities.map(\.rawValue).sorted().joined(separator: " · "))
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    private func images(_ values: [RemoteDockerImage]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionHeader(title: "Images", subtitle: "\(values.count) image record(s)")
                Spacer()
                Button("Pull") {
                    mutationDraft = RemoteDockerMutationDraft(kind: .imagePull)
                }
                Button("Prune", role: .destructive) {
                    mutationDraft = RemoteDockerMutationDraft(kind: .imagePrune)
                }
                .disabled(values.isEmpty)
            }
            if values.isEmpty {
                Text("No images returned by this sample.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(values, id: \.presentationIdentity) { image in
                    HStack {
                        Text("\(image.repository):\(image.tag)").font(.system(.body, design: .monospaced))
                        Spacer()
                        Text(image.size).foregroundStyle(.secondary)
                        Text(short(image.id)).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Menu("Actions") {
                            Button("Tag") {
                                mutationDraft = RemoteDockerMutationDraft(
                                    kind: .imageTag(image.identity)
                                )
                            }
                            Button("Remove", role: .destructive) {
                                mutationDraft = RemoteDockerMutationDraft(
                                    kind: .imageRemove(image.identity)
                                )
                            }
                        }
                        .disabled(isRunning)
                    }
                    .textSelection(.enabled)
                }
            }
        }
    }

    private func containers(_ snapshot: RemoteDockerSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(
                title: "Containers",
                subtitle: "Running and stopped containers with sampled stats"
            )
            if snapshot.containers.isEmpty {
                Text("No containers returned by this sample.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(snapshot.containers, id: \.id) { container in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(container.name).fontWeight(.medium)
                            Text(container.state.uppercased())
                                .font(.caption2.monospaced())
                                .foregroundStyle(container.state == "running" ? Theme.accent : .secondary)
                            Spacer()
                            detailButtons(container)
                            containerActions(container)
                        }
                        Text("\(container.image) · \(short(container.id)) · \(container.status)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        if let stats = snapshot.stats.first(where: {
                            $0.containerID == container.id || $0.name == container.name
                        }) {
                            Text(
                                "CPU \(percent(stats.cpuPercent)) · Memory \(stats.memoryUsage) (\(percent(stats.memoryPercent))) · PIDs \(stats.pids.map(String.init) ?? "—")"
                            )
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 5)
                }
            }
        }
    }

    private func compose(_ snapshot: RemoteDockerSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(
                title: "Compose",
                subtitle: "Projects, services, containers, and resolved config summary"
            )
            switch snapshot.composeAvailability {
            case .unavailable(let failure):
                Label(failure.displayMessage, systemImage: "questionmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .available:
                if snapshot.composeProjects.isEmpty {
                    Text("Compose is available; no projects were returned.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(snapshot.composeProjects, id: \.name) { project in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(project.name).fontWeight(.medium)
                            Text(project.status).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Spacer()
                            Button("Config") {
                                Task {
                                    await model.readRemoteDocker(
                                        .composeConfig(project.identity),
                                        hostID: host.id
                                    )
                                }
                            }
                            composeActions(project)
                            .disabled(isRunning)
                        }
                        let services = snapshot.composeServices.filter {
                            $0.projectName == project.name
                        }
                        let containers = snapshot.composeContainers.filter {
                            $0.composeProject == project.name
                        }
                        let serviceNames = services.map(\.name).sorted()
                        let containerNames = containers.map(\.name).sorted()
                        Text(
                            "Services: \(display(serviceNames)) · Containers: \(services.flatMap(\.containerIDs).count)"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(
                            "Compose containers: \(display(containerNames))"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(project.configFiles.joined(separator: ", "))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 5)
                }
            }
        }
    }

    private func detailButtons(_ container: RemoteDockerContainer) -> some View {
        HStack(spacing: 6) {
            Button("Logs") {
                Task {
                    await model.readRemoteDocker(
                        .containerLogs(container.identity, tail: 500),
                        hostID: host.id
                    )
                }
            }
            Button("Ports") {
                Task {
                    await model.readRemoteDocker(
                        .containerPorts(container.identity),
                        hostID: host.id
                    )
                }
            }
            Button("Inspect") {
                Task {
                    await model.readRemoteDocker(
                        .containerInspect(container.identity),
                        hostID: host.id
                    )
                }
            }
        }
        .controlSize(.small)
        .disabled(isRunning)
    }

    private func containerActions(
        _ container: RemoteDockerContainer
    ) -> some View {
        Menu("Actions") {
            if container.state == "running" {
                Button("Stop") { draft(.containerStop(container.identity)) }
                Button("Restart") { draft(.containerRestart(container.identity)) }
                Button("Exec") { draft(.containerExec(container.identity)) }
                Button("Kill", role: .destructive) {
                    draft(.containerKill(container.identity))
                }
            } else {
                Button("Start") { draft(.containerStart(container.identity)) }
            }
            Divider()
            Button("Remove", role: .destructive) {
                draft(.containerRemove(container.identity))
            }
        }
        .controlSize(.small)
        .disabled(isRunning)
    }

    private func composeActions(
        _ project: RemoteDockerComposeProject
    ) -> some View {
        Menu("Actions") {
            Button("Pull") { draft(.composePull(project.identity)) }
            Button("Up") { draft(.composeUp(project.identity)) }
            Button("Start") { draft(.composeStart(project.identity)) }
            Button("Stop") { draft(.composeStop(project.identity)) }
            Button("Restart") { draft(.composeRestart(project.identity)) }
            Button("Logs") { draft(.composeLogs(project.identity)) }
            Divider()
            Button("Down", role: .destructive) {
                draft(.composeDown(project.identity))
            }
        }
    }

    private func draft(_ kind: RemoteDockerMutationDraft.Kind) {
        mutationDraft = RemoteDockerMutationDraft(kind: kind)
    }

    @ViewBuilder
    private func detail(_ detail: RemoteDockerPresentation.Detail) -> some View {
        switch detail {
        case .idle:
            EmptyView()
        case .running(let operation):
            Label("Reading \(operation.label)…", systemImage: "arrow.triangle.2.circlepath")
                .font(.caption)
        case .failed(let failure):
            DockerDetailBox(title: "Detail read failed", subtitle: failure.displayMessage) {
                EmptyView()
            }
        case .succeeded(let result):
            DockerDetailBox(
                title: result.payload.title,
                subtitle: "Host \(host.name) · sampled \(result.sampledAt.formatted(date: .abbreviated, time: .standard)) · capability v\(result.capabilityVersion.schemaVersion)"
            ) {
                DockerDetailPayloadView(payload: result.payload)
            }
        }
    }

    private var statusTitle: String {
        switch freshness.state {
        case .neverRefreshed: "Not sampled"
        case .fresh: "Current sample"
        case .stale: "Stale sample"
        case .lastKnown: "Last-Known sample"
        case .unavailable: "Docker read unavailable"
        }
    }

    private var statusIcon: String {
        switch freshness.state {
        case .fresh: "checkmark.circle"
        case .stale: "clock.badge.exclamationmark"
        case .lastKnown, .unavailable: "exclamationmark.triangle"
        case .neverRefreshed: "circle.dashed"
        }
    }

    private var statusColor: Color {
        switch freshness.state {
        case .fresh: Theme.accent
        case .stale: Theme.warning
        case .lastKnown, .unavailable: Theme.danger
        case .neverRefreshed: .secondary
        }
    }

    private func version(_ value: RemoteDockerSemanticVersion?) -> String {
        value?.displayValue ?? "Missing"
    }

    private func composeValue(
        _ availability: RemoteDockerSnapshot.ComposeAvailability
    ) -> String {
        switch availability {
        case .available(let version): version.displayValue
        case .unavailable: "Unavailable"
        }
    }

    private func short(_ value: String) -> String {
        String(value.prefix(20))
    }

    private func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0) } ?? "—"
    }

    private func display(_ values: [String]) -> String {
        values.isEmpty ? "None" : values.joined(separator: ", ")
    }
}
