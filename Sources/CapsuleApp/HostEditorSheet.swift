import CapsuleCore
import SwiftUI

struct HostEditorSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    let isNew: Bool
    @State private var draft: HostDraft

    init(model: AppModel, initialDraft: HostDraft, isNew: Bool) {
        self.model = model
        self.isNew = isNew
        _draft = State(initialValue: initialDraft)
    }

    var body: some View {
        CapsuleModal {
            CapsuleSectionHeader(
                title: copy(isNew ? "host.editor.add.title" : "host.editor.edit.title"),
                detail: copy(isNew ? "host.editor.add.detail" : "host.editor.edit.detail")
            )
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                hostPanel
                credentialPanel
            }
        } footer: {
            HStack {
                Button(copy("common.cancel")) { dismiss() }
                    .buttonStyle(.capsuleSecondary)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(copy(isNew ? "host.editor.add.action" : "common.save")) {
                    submit()
                }
                .buttonStyle(.capsulePrimary)
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 620, height: 480)
        .accessibilityIdentifier("host.editor")
        .capsuleErrorOverlay(message: $model.alertMessage)
    }

    private var hostPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(title: copy("host.editor.host.title"))
                field("host.editor.name", text: $draft.name, id: "host.editor.name")
                field("host.editor.hostname", text: $draft.hostname, id: "host.editor.hostname")
                CapsuleField(label: copy("host.editor.port"), hint: nil, error: nil) {
                    TextField("22", value: $draft.port, format: .number)
                        .accessibilityIdentifier("host.editor.port")
                }
                field("host.editor.username", text: $draft.username, id: "host.editor.username")
                VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                    Text(copy("host.editor.environment"))
                        .font(CapsuleTypography.label)
                        .foregroundStyle(theme.palette.primaryText.color)
                    CapsuleSelect(
                        label: copy("host.editor.environment"),
                        selection: $draft.environment,
                        options: HostEnvironment.allCases,
                        optionLabel: environmentLabel
                    )
                    .accessibilityIdentifier("host.editor.environment")
                }
                field("host.editor.group", text: $draft.group, id: "host.editor.group")
                field("host.editor.tags", text: $draft.tags, id: "host.editor.tags")
                field("host.editor.defaultPath", text: $draft.defaultRemotePath, id: "host.editor.default-path")
            }
        }
    }

    private var credentialPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("host.editor.credential.title"),
                    detail: isNew ? copy("host.editor.credential.detail") : nil
                )
                if !isNew {
                    HStack {
                        Text(copy("host.editor.credential.current"))
                            .font(CapsuleTypography.label)
                            .foregroundStyle(theme.palette.secondaryText.color)
                        Spacer()
                        Text(draft.credential.displayName)
                            .font(CapsuleTypography.body)
                            .foregroundStyle(theme.palette.primaryText.color)
                    }
                    CapsuleToggle(
                        isOn: $draft.replaceCredential,
                        label: copy("host.editor.credential.replace"),
                        detail: copy("host.editor.credential.replace.detail")
                    )
                    .accessibilityIdentifier("host.editor.replace-credential")
                }
                if isNew || draft.replaceCredential {
                    credentialFields
                }
            }
        }
    }

    private var credentialFields: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
            field(
                "host.editor.credential.displayName",
                text: $draft.credential.displayName,
                id: "host.editor.credential.name"
            )
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                Text(copy("host.editor.credential.authentication"))
                    .font(CapsuleTypography.label)
                    .foregroundStyle(theme.palette.primaryText.color)
                CapsuleSelect(
                    label: copy("host.editor.credential.authentication"),
                    selection: $draft.credential.kind,
                    options: CredentialKind.allCases,
                    optionLabel: credentialKindLabel
                )
                .accessibilityIdentifier("host.editor.credential.kind")
            }
            switch draft.credential.kind {
            case .password:
                CapsuleField(
                    label: copy("host.editor.credential.password"),
                    hint: nil,
                    error: nil
                ) {
                    SecureField("", text: $draft.credential.password)
                        .accessibilityIdentifier("host.editor.credential.password")
                }
            case .privateKey, .privateKeyWithPassphrase:
                privateKeyFields
            }
        }
    }

    private var privateKeyFields: some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                Text(copy("host.editor.credential.privateKey"))
                    .font(CapsuleTypography.label)
                    .foregroundStyle(theme.palette.primaryText.color)
                TextEditor(text: $draft.credential.privateKey)
                    .font(CapsuleTypography.mono)
                    .scrollContentBackground(.hidden)
                    .padding(CapsuleSpacing.sm)
                    .frame(minHeight: 130)
                    .background(
                        theme.palette.raisedBackground.color,
                        in: RoundedRectangle(cornerRadius: CapsuleRadius.control)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: CapsuleRadius.control)
                            .stroke(theme.palette.defaultBorder.color)
                    }
                    .accessibilityIdentifier("host.editor.credential.private-key")
                Text(copy("host.editor.credential.privateKey.hint"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
            if draft.credential.kind == .privateKeyWithPassphrase {
                CapsuleField(
                    label: copy("host.editor.credential.passphrase"),
                    hint: nil,
                    error: nil
                ) {
                    SecureField("", text: $draft.credential.passphrase)
                        .accessibilityIdentifier("host.editor.credential.passphrase")
                }
                CapsuleToggle(
                    isOn: $draft.credential.savePassphrase,
                    label: copy("host.editor.credential.savePassphrase"),
                    detail: copy("host.editor.credential.savePassphrase.detail")
                )
                .accessibilityIdentifier("host.editor.credential.save-passphrase")
            }
        }
    }

    private func field(
        _ key: String,
        text: Binding<String>,
        id: String
    ) -> some View {
        CapsuleField(label: copy(key), hint: nil, error: nil) {
            TextField("", text: text)
                .accessibilityIdentifier(id)
        }
    }

    private func environmentLabel(_ value: HostEnvironment) -> String {
        copy("host.environment.\(value.rawValue)")
    }

    private func credentialKindLabel(_ value: CredentialKind) -> String {
        switch value {
        case .password: copy("host.credential.password")
        case .privateKey: copy("host.credential.privateKey")
        case .privateKeyWithPassphrase:
            copy("host.credential.privateKeyWithPassphrase")
        }
    }

    private func submit() {
        Task {
            let succeeded = isNew
                ? await model.addHost(draft)
                : await model.updateHost(draft)
            if succeeded { dismiss() }
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
