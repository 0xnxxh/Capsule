import CapsuleCore
import SwiftUI

struct DockerMetric: View {
    @Environment(\.capsuleTheme) private var theme
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
            Text(title)
                .font(CapsuleTypography.metadata)
                .foregroundStyle(theme.palette.secondaryText.color)
            Text(value.isEmpty ? "—" : value)
                .font(CapsuleTypography.mono)
                .foregroundStyle(theme.palette.primaryText.color)
                .lineLimit(1)
                .textSelection(.enabled)
        }
        .frame(minWidth: 112, alignment: .leading)
    }
}

struct RemoteDockerResourceInspector: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host
    let snapshot: RemoteDockerSnapshot
    let selection: RemoteDockerResourceSelection?
    let detail: RemoteDockerPresentation.Detail
    let isRunning: Bool
    let close: () -> Void
    let mutate: (RemoteDockerMutationDraft.Kind) -> Void

    var body: some View {
        Group {
            switch selectedResource {
            case .container(let container, let stats):
                containerInspector(container, stats: stats)
            case .image(let image):
                imageInspector(image)
            case .compose(let project, let services, let containers):
                composeInspector(
                    project,
                    services: services,
                    containers: containers
                )
            case nil:
                ResourceInspector(
                    title: copy("docker.inspector.unavailable"),
                    identity: host.name
                ) {
                    CapsuleEmptyState(
                        symbol: "questionmark.square.dashed",
                        title: copy("docker.inspector.unavailable"),
                        detail: copy("docker.inspector.unavailable.detail"),
                        actionTitle: nil,
                        action: nil
                    )
                } actions: {
                    Button(copy("common.close"), action: close)
                        .buttonStyle(.capsuleSecondary)
                }
            }
        }
        .background(theme.palette.panelBackground.color)
    }

    private func containerInspector(
        _ container: RemoteDockerContainer,
        stats: RemoteDockerStats?
    ) -> some View {
        ResourceInspector(
            title: container.name,
            identity: short(container.id)
        ) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                inspectorCloseRow(
                    status: resourceState(container.state),
                    kind: container.state == "running" ? .healthy : .warning
                )
                DockerFactList(facts: [
                    (copy("docker.table.image"), container.image),
                    (copy("docker.table.status"), container.status),
                    (copy("docker.table.created"), container.createdAt),
                    (copy("docker.table.ports"), container.ports.isEmpty ? "—" : container.ports),
                    (copy("docker.inspector.composeProject"), container.composeProject ?? copy("common.none")),
                    (copy("docker.inspector.composeService"), container.composeService ?? copy("common.none"))
                ])
                if let stats {
                    inspectorSection(copy("docker.inspector.liveUsage")) {
                        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                            usageRow("CPU", percent(stats.cpuPercent))
                            usageRow(
                                copy("docker.table.memory"),
                                "\(stats.memoryUsage) · \(percent(stats.memoryPercent))"
                            )
                            usageRow(copy("docker.inspector.networkIO"), stats.networkIO)
                            usageRow(copy("docker.inspector.blockIO"), stats.blockIO)
                            usageRow(
                                copy("docker.inspector.pids"),
                                stats.pids.map(String.init) ?? "—"
                            )
                        }
                    }
                }
                inspectorSection(copy("docker.inspector.typedReads")) {
                    HStack(spacing: CapsuleSpacing.xs) {
                        readButton(copy("docker.action.logs")) {
                            .containerLogs(container.identity, tail: 500)
                        }
                        readButton(copy("docker.action.ports")) {
                            .containerPorts(container.identity)
                        }
                        readButton(copy("docker.action.inspect")) {
                            .containerInspect(container.identity)
                        }
                    }
                }
                detailPanel
            }
        } actions: {
            VStack(spacing: CapsuleSpacing.xs) {
                if container.state == "running" {
                    HStack(spacing: CapsuleSpacing.xs) {
                        actionButton(
                            copy("docker.action.stop"),
                            role: .danger,
                            kind: .containerStop(container.identity)
                        )
                        actionButton(
                            copy("docker.action.restart"),
                            role: .secondary,
                            kind: .containerRestart(container.identity)
                        )
                    }
                    HStack(spacing: CapsuleSpacing.xs) {
                        actionButton(
                            copy("docker.action.exec"),
                            role: .primary,
                            kind: .containerExec(container.identity)
                        )
                        actionButton(
                            copy("docker.action.kill"),
                            role: .danger,
                            kind: .containerKill(container.identity)
                        )
                    }
                } else {
                    actionButton(
                        copy("docker.action.start"),
                        role: .primary,
                        kind: .containerStart(container.identity)
                    )
                }
                actionButton(
                    copy("docker.action.remove"),
                    role: .danger,
                    kind: .containerRemove(container.identity)
                )
            }
        }
    }

    private func imageInspector(_ image: RemoteDockerImage) -> some View {
        ResourceInspector(
            title: "\(image.repository):\(image.tag)",
            identity: short(image.id)
        ) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                inspectorCloseRow(
                    status: copy("docker.resource.sampled"),
                    kind: .info
                )
                DockerFactList(facts: [
                    (copy("docker.table.repository"), image.repository),
                    (copy("docker.table.tag"), image.tag),
                    (copy("docker.inspector.digest"), image.digest),
                    (copy("docker.table.size"), image.size),
                    (copy("docker.table.created"), image.createdAt),
                    (copy("docker.inspector.sampled"), image.sampledAt.formatted(date: .abbreviated, time: .standard))
                ])
                Text(copy("docker.inspector.imageBoundary"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        } actions: {
            HStack(spacing: CapsuleSpacing.xs) {
                actionButton(
                    copy("docker.action.tag"),
                    role: .secondary,
                    kind: .imageTag(image.identity)
                )
                actionButton(
                    copy("docker.action.remove"),
                    role: .danger,
                    kind: .imageRemove(image.identity)
                )
            }
        }
    }

    private func composeInspector(
        _ project: RemoteDockerComposeProject,
        services: [RemoteDockerComposeService],
        containers: [RemoteDockerContainer]
    ) -> some View {
        ResourceInspector(
            title: project.name,
            identity: project.configFiles.first ?? copy("common.none")
        ) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                inspectorCloseRow(
                    status: project.status,
                    kind: composeStatusKind(project.status)
                )
                DockerFactList(facts: [
                    (copy("docker.table.services"), display(services.map(\.name))),
                    (copy("docker.table.containers"), display(containers.map(\.name))),
                    (copy("docker.table.config"), display(project.configFiles)),
                    (copy("docker.inspector.sampled"), project.sampledAt.formatted(date: .abbreviated, time: .standard))
                ])
                inspectorSection(copy("docker.inspector.typedReads")) {
                    readButton(copy("docker.action.config")) {
                        .composeConfig(project.identity)
                    }
                }
                detailPanel
            }
        } actions: {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 94), spacing: CapsuleSpacing.xs)],
                spacing: CapsuleSpacing.xs
            ) {
                actionButton(copy("docker.action.pull"), role: .secondary, kind: .composePull(project.identity))
                actionButton(copy("docker.action.up"), role: .primary, kind: .composeUp(project.identity))
                actionButton(copy("docker.action.start"), role: .secondary, kind: .composeStart(project.identity))
                actionButton(copy("docker.action.stop"), role: .danger, kind: .composeStop(project.identity))
                actionButton(copy("docker.action.restart"), role: .secondary, kind: .composeRestart(project.identity))
                actionButton(copy("docker.action.logs"), role: .secondary, kind: .composeLogs(project.identity))
                actionButton(copy("docker.action.down"), role: .danger, kind: .composeDown(project.identity))
            }
        }
    }

    private func inspectorCloseRow(
        status: String,
        kind: CapsuleStatusKind
    ) -> some View {
        HStack {
            StatusPill(text: status, kind: kind)
            Spacer()
            CapsuleIconButton(
                symbol: "xmark",
                label: copy("docker.inspector.close"),
                help: copy("docker.inspector.close"),
                identifier: "docker.resource.inspector.close",
                action: close
            )
        }
    }

    private func usageRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(CapsuleTypography.caption)
                .foregroundStyle(theme.palette.secondaryText.color)
            Spacer()
            Text(value)
                .font(CapsuleTypography.mono)
                .foregroundStyle(theme.palette.primaryText.color)
                .textSelection(.enabled)
        }
    }

    private func inspectorSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            Text(title)
                .font(CapsuleTypography.label)
                .foregroundStyle(theme.palette.primaryText.color)
            content()
        }
    }

    private func readButton(
        _ label: String,
        operation: @escaping () -> RemoteDockerReadOperation
    ) -> some View {
        Button(label) {
            Task {
                await model.readRemoteDocker(operation(), hostID: host.id)
            }
        }
        .buttonStyle(.capsuleSecondary)
        .disabled(isRunning)
    }

    private func actionButton(
        _ label: String,
        role: CapsuleButtonRole,
        kind: RemoteDockerMutationDraft.Kind
    ) -> some View {
        Button(label) { mutate(kind) }
            .buttonStyle(CapsuleButtonStyle(role: role))
            .disabled(isRunning)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var detailPanel: some View {
        switch detail {
        case .idle:
            EmptyView()
        case .running(let operation):
            HStack(spacing: CapsuleSpacing.xs) {
                ProgressView().controlSize(.small)
                Text(
                    CapsuleCopy.formatted(
                        "docker.detail.running",
                        locale: locale,
                        copy(operation.copyKey)
                    )
                )
                .font(CapsuleTypography.caption)
            }
        case .failed(let failure):
            FailurePanel(
                category: copy("docker.detail.failed"),
                summary: failure.localizedMessage(locale: locale),
                evidence: failure.evidence,
                recovery: copy("docker.detail.recovery"),
                retry: nil
            )
        case .succeeded(let result):
            DockerDetailBox(
                title: copy(result.payload.copyKey),
                subtitle: CapsuleCopy.formatted(
                    "docker.detail.sample.format",
                    locale: locale,
                    result.sampledAt.formatted(date: .abbreviated, time: .standard),
                    result.capabilityVersion.schemaVersion
                )
            ) {
                DockerDetailPayloadView(payload: result.payload)
            }
        }
    }

    private var selectedResource: SelectedDockerResource? {
        guard let selection, selection.hostID == host.id else { return nil }
        switch selection {
        case .container(_, let id):
            guard let container = snapshot.containers.first(where: { $0.id == id }) else {
                return nil
            }
            let stats = snapshot.stats.first {
                $0.containerID == container.id || $0.name == container.name
            }
            return .container(container, stats)
        case .image(_, let identity):
            guard let image = snapshot.images.first(where: {
                $0.presentationIdentity == identity
            }) else { return nil }
            return .image(image)
        case .compose(_, let name):
            guard let project = snapshot.composeProjects.first(where: {
                $0.name == name
            }) else { return nil }
            return .compose(
                project,
                snapshot.composeServices.filter { $0.projectName == name },
                snapshot.composeContainers.filter { $0.composeProject == name }
            )
        }
    }

    private func short(_ value: String) -> String {
        String(value.prefix(20))
    }

    private func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0) } ?? "—"
    }

    private func display(_ values: [String]) -> String {
        values.isEmpty ? copy("common.none") : values.joined(separator: ", ")
    }

    private func resourceState(_ value: String) -> String {
        switch value.lowercased() {
        case "running": copy("docker.resource.running")
        case "restarting": copy("docker.resource.restarting")
        case "exited", "stopped": copy("docker.resource.stopped")
        default: value
        }
    }

    private func composeStatusKind(_ value: String) -> CapsuleStatusKind {
        let normalized = value.lowercased()
        if normalized.contains("running") && !normalized.contains("partial") {
            return .healthy
        }
        return normalized.contains("partial") ? .warning : .neutral
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private enum SelectedDockerResource {
    case container(RemoteDockerContainer, RemoteDockerStats?)
    case image(RemoteDockerImage)
    case compose(
        RemoteDockerComposeProject,
        [RemoteDockerComposeService],
        [RemoteDockerContainer]
    )
}

private struct DockerFactList: View {
    @Environment(\.capsuleTheme) private var theme
    let facts: [(String, String)]

    var body: some View {
        VStack(spacing: CapsuleSpacing.xs) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                    Text(fact.0)
                        .font(CapsuleTypography.metadata)
                        .foregroundStyle(theme.palette.secondaryText.color)
                    Text(fact.1)
                        .font(CapsuleTypography.mono)
                        .foregroundStyle(theme.palette.primaryText.color)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

private struct DockerDetailBox<Content: View>: View {
    @Environment(\.capsuleTheme) private var theme
    let title: String
    let subtitle: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                Text(title)
                    .font(CapsuleTypography.label)
                    .foregroundStyle(theme.palette.primaryText.color)
                Text(subtitle)
                    .font(CapsuleTypography.metadata)
                    .foregroundStyle(theme.palette.secondaryText.color)
                content()
            }
        }
    }
}

private struct DockerDetailPayloadView: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let payload: RemoteDockerReadPayload

    var body: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            switch payload {
            case .logs(let logs):
                output(copy("docker.detail.stdout"), logs.standardOutput)
                output(copy("docker.detail.stderr"), logs.standardError)
            case .inspect(let inspect):
                DockerFactList(facts: [
                    (copy("docker.table.name"), inspect.name),
                    (copy("docker.inspector.id"), inspect.id),
                    (copy("docker.table.image"), inspect.image),
                    (copy("docker.table.status"), inspect.state),
                    (copy("docker.detail.network"), inspect.networkMode),
                    (copy("docker.detail.mounts"), String(inspect.mounts.count))
                ])
            case .ports(let ports):
                if ports.isEmpty {
                    Text(copy("docker.detail.noPorts"))
                        .foregroundStyle(theme.palette.secondaryText.color)
                } else {
                    ForEach(Array(ports.enumerated()), id: \.offset) { _, port in
                        Text(
                            "\(port.hostIP ?? "—"):\(port.hostPort.map(String.init) ?? "—") → \(port.containerPort)/\(port.protocolName)"
                        )
                        .font(CapsuleTypography.mono)
                    }
                }
            case .composeConfig(let config):
                DockerFactList(facts: [
                    (copy("docker.table.project"), config.projectName),
                    (copy("docker.table.services"), display(config.services)),
                    (copy("docker.detail.networks"), display(config.networks)),
                    (copy("docker.detail.volumes"), display(config.volumes))
                ])
            default:
                Text(copy("docker.detail.snapshotResult"))
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        }
    }

    private func output(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
            Text(title)
                .font(CapsuleTypography.metadata)
                .foregroundStyle(theme.palette.secondaryText.color)
            ScrollView([.horizontal, .vertical]) {
                Text(value.isEmpty ? copy("docker.detail.empty") : value)
                    .font(CapsuleTypography.mono)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 160)
        }
    }

    private func display(_ values: [String]) -> String {
        values.isEmpty ? copy("common.none") : values.joined(separator: ", ")
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

extension RemoteDockerReadOperation {
    var copyKey: String {
        switch self {
        case .containerLogs: "docker.read.containerLogs"
        case .containerInspect: "docker.read.containerInspect"
        case .containerPorts: "docker.read.containerPorts"
        case .composeConfig: "docker.read.composeConfig"
        default: "docker.read.snapshot"
        }
    }
}

extension RemoteDockerReadPayload {
    var copyKey: String {
        switch self {
        case .logs: "docker.detail.logs"
        case .inspect: "docker.detail.inspect"
        case .ports: "docker.detail.ports"
        case .composeConfig: "docker.detail.composeConfig"
        default: "docker.detail.snapshot"
        }
    }
}
