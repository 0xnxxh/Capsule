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

        var titleKey: String {
            switch self {
            case .containerStart: "docker.mutation.title.containerStart"
            case .containerStop: "docker.mutation.title.containerStop"
            case .containerRestart: "docker.mutation.title.containerRestart"
            case .containerKill: "docker.mutation.title.containerKill"
            case .containerRemove: "docker.mutation.title.containerRemove"
            case .containerExec: "docker.mutation.title.containerExec"
            case .imagePull: "docker.mutation.title.imagePull"
            case .imageTag: "docker.mutation.title.imageTag"
            case .imageRemove: "docker.mutation.title.imageRemove"
            case .imagePrune: "docker.mutation.title.imagePrune"
            case .composePull: "docker.mutation.title.composePull"
            case .composeUp: "docker.mutation.title.composeUp"
            case .composeDown: "docker.mutation.title.composeDown"
            case .composeStart: "docker.mutation.title.composeStart"
            case .composeStop: "docker.mutation.title.composeStop"
            case .composeRestart: "docker.mutation.title.composeRestart"
            case .composeLogs: "docker.mutation.title.composeLogs"
            }
        }
    }

    let id = UUID()
    let kind: Kind
}

struct RemoteDockerMutationForm: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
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
        CapsuleModal {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                Text(copy(draft.kind.titleKey))
                    .font(CapsuleTypography.pageTitle)
                    .foregroundStyle(theme.palette.primaryText.color)
                HostIdentityLabel(host: host)
                Text(copy("docker.mutation.form.detail"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                fields
                SurfacePanel(padding: CapsuleSpacing.sm) {
                    Label(
                        copy("docker.mutation.form.boundary"),
                        systemImage: "shield.lefthalf.filled"
                    )
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
                }
            }
        } footer: {
            HStack(spacing: CapsuleSpacing.sm) {
                Button(copy("common.cancel"), action: cancel)
                    .buttonStyle(.capsuleSecondary)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(copy("docker.mutation.form.impact")) {
                    guard let action else { return }
                    submit(action)
                }
                .buttonStyle(.capsulePrimary)
                .keyboardShortcut(.defaultAction)
                .disabled(action == nil)
            }
        }
        .capsuleSheet(
            width: 620,
            minHeight: formHeight,
            idealHeight: formHeight + 140
        )
        .interactiveDismissDisabled()
        .accessibilityIdentifier("docker.mutation.form")
    }

    @ViewBuilder
    private var fields: some View {
        switch draft.kind {
        case .containerStart:
            note("docker.mutation.note.rebind")
        case .containerStop, .containerRestart, .composeStop, .composeRestart:
            timeoutField
            servicesFieldIfCompose
        case .containerKill:
            textField(
                "docker.mutation.field.signal",
                hint: "docker.mutation.hint.signal",
                text: $signal
            )
            note("docker.mutation.note.kill")
        case .containerRemove:
            toggle("docker.mutation.toggle.force", isOn: $force)
            toggle(
                "docker.mutation.toggle.removeVolumes",
                isOn: $removeVolumes
            )
        case .containerExec:
            textField(
                "docker.mutation.field.executable",
                hint: "docker.mutation.hint.executable",
                text: $executable
            )
            editorField(
                "docker.mutation.field.arguments",
                hint: "docker.mutation.hint.arguments",
                text: $arguments,
                height: 96
            )
            note("docker.mutation.note.exec")
        case .imagePull:
            textField(
                "docker.mutation.field.imageReference",
                hint: "docker.mutation.hint.imageReference",
                text: $reference
            )
        case .imageTag:
            textField(
                "docker.mutation.field.targetReference",
                hint: "docker.mutation.hint.targetReference",
                text: $reference
            )
        case .imageRemove:
            toggle("docker.mutation.toggle.force", isOn: $force)
            toggle(
                "docker.mutation.toggle.pruneChildren",
                isOn: $pruneChildren
            )
        case .imagePrune:
            toggle(
                "docker.mutation.toggle.allUnused",
                isOn: $allUnused
            )
            note("docker.mutation.note.prune")
        case .composePull, .composeStart:
            servicesField
        case .composeUp:
            servicesField
            toggle(
                "docker.mutation.toggle.forceRecreate",
                isOn: $forceRecreate
            )
            toggle(
                "docker.mutation.toggle.removeOrphans",
                isOn: $removeOrphans
            )
        case .composeDown:
            toggle(
                "docker.mutation.toggle.removeProjectVolumes",
                isOn: $removeVolumes
            )
            toggle(
                "docker.mutation.toggle.removeOrphans",
                isOn: $removeOrphans
            )
        case .composeLogs:
            servicesField
            textField(
                "docker.mutation.field.tail",
                hint: "docker.mutation.hint.tail",
                text: $tail
            )
            note("docker.mutation.note.logs")
        }
    }

    private var timeoutField: some View {
        textField(
            "docker.mutation.field.timeout",
            hint: "docker.mutation.hint.timeout",
            text: $timeout
        )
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
        editorField(
            "docker.mutation.field.services",
            hint: "docker.mutation.hint.services",
            text: $services,
            height: 72
        )
    }

    private func textField(
        _ labelKey: String,
        hint hintKey: String,
        text: Binding<String>
    ) -> some View {
        CapsuleField(
            label: copy(labelKey),
            hint: copy(hintKey),
            error: nil
        ) {
            TextField(copy(labelKey), text: text)
                .font(CapsuleTypography.mono)
        }
    }

    private func editorField(
        _ labelKey: String,
        hint hintKey: String,
        text: Binding<String>,
        height: CGFloat
    ) -> some View {
        CapsuleField(
            label: copy(labelKey),
            hint: copy(hintKey),
            error: nil
        ) {
            TextEditor(text: text)
                .font(CapsuleTypography.mono)
                .scrollContentBackground(.hidden)
                .frame(height: height)
        }
    }

    private func toggle(
        _ key: String,
        isOn: Binding<Bool>
    ) -> some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            CapsuleToggle(
                isOn: isOn,
                label: copy(key),
                detail: copy("docker.mutation.toggle.detail")
            )
        }
    }

    private func note(_ key: String) -> some View {
        Label(copy(key), systemImage: "info.circle")
            .font(CapsuleTypography.caption)
            .foregroundStyle(theme.palette.secondaryText.color)
    }

    private var action: RemoteDockerMutationAction? {
        let actionTimeout = timeout.isEmpty ? nil : Int(timeout)
        if !timeout.isEmpty,
           actionTimeout.map({ !(0...600).contains($0) }) ?? true {
            return nil
        }
        switch draft.kind {
        case .containerStart(let value):
            return .containerStart(value)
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
        case .containerExec: 600
        default: 470
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct HostIdentityLabel: View {
    @Environment(\.capsuleTheme) private var theme
    let host: CapsuleCore.Host

    var body: some View {
        Label(
            "\(host.name) · \(host.username)@\(host.hostname):\(host.port) · \(host.environment.rawValue)",
            systemImage: "server.rack"
        )
        .font(CapsuleTypography.metadata.monospaced())
        .foregroundStyle(theme.palette.secondaryText.color)
        .textSelection(.enabled)
    }
}
