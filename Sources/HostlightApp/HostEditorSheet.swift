import HostlightCore
import SwiftUI

struct HostEditorSheet: View {
    @ObservedObject var model: AppModel
    let isNew: Bool
    @State private var draft: HostDraft
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, initialDraft: HostDraft, isNew: Bool) {
        self.model = model
        self.isNew = isNew
        _draft = State(initialValue: initialDraft)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(isNew ? "Add Host" : "Edit Host").font(.title3.weight(.semibold))
                    Text(isNew ? "Credentials are saved only in the encrypted Vault." : "Connection metadata only; credential replacement is a separate operation.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(20)
            Divider()
            Form {
                Section("Host") {
                    TextField("Name", text: $draft.name)
                    TextField("Hostname or IP", text: $draft.hostname)
                    TextField("Port", value: $draft.port, format: .number)
                    TextField("Username", text: $draft.username)
                    Picker("Environment", selection: $draft.environment) {
                        ForEach(HostEnvironment.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    TextField("Group", text: $draft.group)
                    TextField("Tags, comma separated", text: $draft.tags)
                    TextField("Default remote path", text: $draft.defaultRemotePath)
                }
                if isNew {
                    credentialSection
                } else {
                    Section("Credential") {
                        LabeledContent("Current", value: draft.credential.displayName)
                        Toggle("Replace credential", isOn: $draft.replaceCredential)
                    }
                    if draft.replaceCredential {
                        credentialSection
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Add Host" : "Save") {
                    Task {
                        let succeeded = isNew ? await model.addHost(draft) : await model.updateHost(draft)
                        if succeeded { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 560, height: isNew ? 690 : 540)
    }

    private var credentialSection: some View {
        Section("Credential") {
            TextField("Display name", text: $draft.credential.displayName)
            Picker("Authentication", selection: $draft.credential.kind) {
                Text("Password").tag(CredentialKind.password)
                Text("Private Key").tag(CredentialKind.privateKey)
                Text("Private Key + Passphrase").tag(CredentialKind.privateKeyWithPassphrase)
            }
            switch draft.credential.kind {
            case .password:
                SecureField("SSH password", text: $draft.credential.password)
            case .privateKey:
                TextEditor(text: $draft.credential.privateKey)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 120)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border))
                Text("OpenSSH Ed25519 private key only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .privateKeyWithPassphrase:
                TextEditor(text: $draft.credential.privateKey)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 120)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border))
                SecureField("Private-key passphrase", text: $draft.credential.passphrase)
                Toggle("Save passphrase in encrypted Vault", isOn: $draft.credential.savePassphrase)
                Text("When disabled, Hostlight asks for the passphrase before each connection after lock or restart.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
