import CapsuleCore
import SwiftUI

struct RemoteDockerMutationDraft: Identifiable {
    enum Kind {
        case containerStart(RemoteDockerContainerIdentity)
        case containerStop(RemoteDockerContainerIdentity)
        case containerRestart(RemoteDockerContainerIdentity)
        case containerKill(RemoteDockerContainerIdentity)
        case containerRemove(RemoteDockerContainerIdentity)
        case containerExec(RemoteDockerContainerIdentity)
        case imagePull
        case imageTag(RemoteDockerImageIdentity)
        case imageRemove(RemoteDockerImageIdentity)
        case imagePrune
        case composePull(RemoteDockerComposeProjectIdentity)
        case composeUp(RemoteDockerComposeProjectIdentity)
        case composeDown(RemoteDockerComposeProjectIdentity)
        case composeStart(RemoteDockerComposeProjectIdentity)
        case composeStop(RemoteDockerComposeProjectIdentity)
        case composeRestart(RemoteDockerComposeProjectIdentity)
        case composeLogs(RemoteDockerComposeProjectIdentity)
    }

    let id = UUID()
    let kind: Kind

    var title: String {
        switch kind {
        case .containerStart: "Start Container"
        case .containerStop: "Stop Container"
        case .containerRestart: "Restart Container"
        case .containerKill: "Kill Container"
        case .containerRemove: "Remove Container"
        case .containerExec: "Exec in Container"
        case .imagePull: "Pull Image"
        case .imageTag: "Tag Image"
        case .imageRemove: "Remove Image"
        case .imagePrune: "Prune Images"
        case .composePull: "Compose Pull"
        case .composeUp: "Compose Up"
        case .composeDown: "Compose Down"
        case .composeStart: "Compose Start"
        case .composeStop: "Compose Stop"
        case .composeRestart: "Compose Restart"
        case .composeLogs: "Compose Logs"
        }
    }
}

struct RemoteDockerMutationForm: View {
    let host: CapsuleCore.Host
    let draft: RemoteDockerMutationDraft
    let submit: (RemoteDockerMutationAction) -> Void
    let cancel: () -> Void

    @State private var reference = ""
    @State private var executable = ""
    @State private var arguments = ""
    @State private var services = ""
    @State private var signal = "SIGKILL"
    @State private var timeout = ""
    @State private var tail = "500"
    @State private var force = false
    @State private var removeVolumes = false
    @State private var pruneChildren = true
    @State private var allUnused = false
    @State private var removeOrphans = false
    @State private var forceRecreate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(draft.title).font(.title3.weight(.semibold))
            HostIdentityLabel(host: host)
            Form { fields }
                .formStyle(.grouped)
            Spacer(minLength: 0)
            HStack {
                Button("Cancel", role: .cancel, action: cancel)
                Spacer()
                Button("Calculate Impact") {
                    guard let action else { return }
                    submit(action)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(action == nil)
            }
        }
        .padding(22)
        .frame(width: 620, height: formHeight)
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private var fields: some View {
        switch draft.kind {
        case .containerStart:
            note("Capsule will re-read the Host and bind the current container identity before preview.")
        case .containerStop, .containerRestart, .composeStop, .composeRestart:
            TextField("Timeout seconds (optional, 0–600)", text: $timeout)
            servicesFieldIfCompose
        case .containerKill:
            TextField("Signal", text: $signal)
            note("Kill is irreversible for the current process. Impact review is elevated.")
        case .containerRemove:
            Toggle("Force removal", isOn: $force)
            Toggle("Remove anonymous volumes", isOn: $removeVolumes)
        case .containerExec:
            TextField("Executable", text: $executable)
            Text("Arguments — one non-empty argv value per line")
            TextEditor(text: $arguments).frame(minHeight: 90)
            note("Non-interactive only. No shell parsing and no PTY is allocated.")
        case .imagePull:
            TextField("Image reference", text: $reference)
        case .imageTag:
            TextField("Target image reference", text: $reference)
        case .imageRemove:
            Toggle("Force removal", isOn: $force)
            Toggle("Prune untagged parent layers", isOn: $pruneChildren)
        case .imagePrune:
            Toggle("Include all unused images", isOn: $allUnused)
            note("The impact preview lists images not referenced by sampled containers.")
        case .composePull, .composeStart:
            servicesField
        case .composeUp:
            servicesField
            Toggle("Force recreate containers", isOn: $forceRecreate)
            Toggle("Remove orphan containers", isOn: $removeOrphans)
        case .composeDown:
            Toggle("Remove project volumes", isOn: $removeVolumes)
            Toggle("Remove orphan containers", isOn: $removeOrphans)
        case .composeLogs:
            servicesField
            TextField("Tail lines (1–10000)", text: $tail)
            note("This is a bounded, non-following logs request.")
        }
    }

    @ViewBuilder
    private var servicesFieldIfCompose: some View {
        switch draft.kind {
        case .composeStop, .composeRestart:
            servicesField
        default:
            EmptyView()
        }
    }

    private var servicesField: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Services (optional, comma or newline separated)")
            TextEditor(text: $services).frame(minHeight: 70)
        }
    }

    private func note(_ value: String) -> some View {
        Text(value).font(.caption).foregroundStyle(.secondary)
    }

    private var action: RemoteDockerMutationAction? {
        let actionTimeout = timeout.isEmpty ? nil : Int(timeout)
        if !timeout.isEmpty,
           actionTimeout.map({ !(0...600).contains($0) }) ?? true { return nil }
        switch draft.kind {
        case .containerStart(let value): return .containerStart(value)
        case .containerStop(let value):
            return .containerStop(value, timeoutSeconds: actionTimeout)
        case .containerRestart(let value):
            return .containerRestart(value, timeoutSeconds: actionTimeout)
        case .containerKill(let value):
            return signal.isEmpty ? nil : .containerKill(value, signal: signal)
        case .containerRemove(let value):
            return .containerRemove(
                value,
                force: force,
                removeVolumes: removeVolumes
            )
        case .containerExec(let value):
            return executable.isEmpty ? nil : .containerExec(
                value,
                executable: executable,
                arguments: list(arguments, separators: ["\n"])
            )
        case .imagePull:
            return reference.isEmpty ? nil : .imagePull(reference: reference)
        case .imageTag(let value):
            return reference.isEmpty ? nil : .imageTag(value, target: reference)
        case .imageRemove(let value):
            return .imageRemove(
                value,
                force: force,
                pruneChildren: pruneChildren
            )
        case .imagePrune:
            return .imagePrune(allUnused: allUnused)
        case .composePull(let value):
            return .composePull(value, services: serviceList)
        case .composeUp(let value):
            return .composeUp(
                value,
                services: serviceList,
                forceRecreate: forceRecreate,
                removeOrphans: removeOrphans
            )
        case .composeDown(let value):
            return .composeDown(
                value,
                removeVolumes: removeVolumes,
                removeOrphans: removeOrphans
            )
        case .composeStart(let value):
            return .composeStart(value, services: serviceList)
        case .composeStop(let value):
            return .composeStop(
                value,
                services: serviceList,
                timeoutSeconds: actionTimeout
            )
        case .composeRestart(let value):
            return .composeRestart(
                value,
                services: serviceList,
                timeoutSeconds: actionTimeout
            )
        case .composeLogs(let value):
            guard let count = Int(tail), (1...10_000).contains(count) else {
                return nil
            }
            return .composeLogs(value, services: serviceList, tail: count)
        }
    }

    private var serviceList: [String] {
        list(services, separators: [",", "\n"])
    }

    private func list(_ value: String, separators: [Character]) -> [String] {
        value.split(whereSeparator: { separators.contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var formHeight: CGFloat {
        switch draft.kind {
        case .containerExec: 470
        default: 390
        }
    }
}

private struct HostIdentityLabel: View {
    let host: CapsuleCore.Host

    var body: some View {
        Label(
            "\(host.name) · \(host.username)@\(host.hostname):\(host.port) · \(host.environment.rawValue)",
            systemImage: "server.rack"
        )
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
    }
}
