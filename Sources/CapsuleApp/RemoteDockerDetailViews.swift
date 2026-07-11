import CapsuleCore
import SwiftUI

struct DockerMetric: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DockerDetailBox<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
            content
        }
        .padding(12)
        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 6))
    }
}

struct DockerDetailPayloadView: View {
    let payload: RemoteDockerReadPayload

    var body: some View {
        switch payload {
        case .logs(let logs):
            output("Standard output", logs.standardOutput)
            output("Standard error", logs.standardError)
        case .inspect(let inspect):
            LabeledContent("Container", value: inspect.name)
            LabeledContent("ID", value: inspect.id)
            LabeledContent("Image", value: inspect.image)
            LabeledContent("State", value: inspect.state)
            LabeledContent("Network", value: inspect.networkMode)
            LabeledContent("Mounts", value: String(inspect.mounts.count))
        case .ports(let ports):
            if ports.isEmpty {
                Text("No published or exposed ports were returned.")
            } else {
                ForEach(Array(ports.enumerated()), id: \.offset) { _, port in
                    Text(
                        "\(port.hostIP ?? "—"):\(port.hostPort.map(String.init) ?? "—") → \(port.containerPort)/\(port.protocolName)"
                    )
                    .font(.system(.body, design: .monospaced))
                }
            }
        case .composeConfig(let config):
            LabeledContent("Project", value: config.projectName)
            LabeledContent("Services", value: display(config.services))
            LabeledContent("Networks", value: display(config.networks))
            LabeledContent("Volumes", value: display(config.volumes))
        default:
            Text("This typed result is part of the current refresh snapshot.")
                .foregroundStyle(.secondary)
        }
    }

    private func output(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ScrollView([.horizontal, .vertical]) {
                Text(value.isEmpty ? "Empty" : value)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 180)
        }
    }

    private func display(_ values: [String]) -> String {
        values.isEmpty ? "None" : values.joined(separator: ", ")
    }
}

extension RemoteDockerReadOperation {
    var label: String {
        switch self {
        case .containerLogs: "container logs"
        case .containerInspect: "container inspect"
        case .containerPorts: "container ports"
        case .composeConfig: "Compose config"
        default: "Docker state"
        }
    }
}

extension RemoteDockerReadPayload {
    var title: String {
        switch self {
        case .logs: "Container Logs"
        case .inspect: "Container Inspect"
        case .ports: "Container Ports"
        case .composeConfig: "Compose Config Summary"
        default: "Docker Read Result"
        }
    }
}
