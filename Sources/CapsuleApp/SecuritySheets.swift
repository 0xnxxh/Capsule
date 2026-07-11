import CapsuleCore
import SwiftUI
import UniformTypeIdentifiers

struct VaultSheet: View {
    @ObservedObject var model: AppModel
    @State private var masterPassword = ""
    @State private var confirmation = ""
    @State private var newPassword = ""
    @State private var backupMasterPassword = ""
    @State private var showingChangePassword = false
    @State private var vaultDocument = BackupFileDocument()
    @State private var showingVaultExporter = false
    @State private var showingVaultImporter = false
    @State private var pendingVaultRestore: Data?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Encrypted Credential Vault").font(.title3.weight(.semibold))
                    Text("Capsule does not use Apple Keychain. The master password cannot be recovered.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(20)
            Divider()
            VStack(alignment: .leading, spacing: 16) {
                LabeledContent("State", value: stateLabel)
                LabeledContent("Storage", value: model.paths.vaultURL.path)
                    .lineLimit(1)
                HStack {
                    if model.vaultState != .missing {
                        Button("Export Encrypted Vault") {
                            Task {
                                guard let data = await model.exportEncryptedVaultBackup() else { return }
                                vaultDocument = BackupFileDocument(data: data)
                                showingVaultExporter = true
                            }
                        }
                    }
                    Button("Restore Encrypted Vault") {
                        showingVaultImporter = true
                    }
                    .disabled(backupMasterPassword.isEmpty)
                }
                SecureField("Backup master password", text: $backupMasterPassword)
                Text("Encrypted Vault backup is separate from metadata export and still requires its original master password.")
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
                switch model.vaultState {
                case .missing:
                    SecureField("Create master password", text: $masterPassword)
                    SecureField("Confirm master password", text: $confirmation)
                    Text("Losing this password makes saved credentials unrecoverable.")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                case .locked:
                    SecureField("Master password", text: $masterPassword)
                case .unlocked:
                    Label("Credentials are available to this running app process only.", systemImage: "lock.open")
                        .foregroundStyle(Theme.accent)
                    if showingChangePassword {
                        SecureField("New master password", text: $newPassword)
                    }
                }
                Spacer()
            }
            .padding(20)
            Divider()
            HStack {
                Button("Close") { dismiss() }
                Spacer()
                switch model.vaultState {
                case .missing:
                    Button("Create Vault") {
                        guard masterPassword == confirmation, !masterPassword.isEmpty else {
                            model.alertMessage = "Master passwords do not match."
                            return
                        }
                        Task {
                            await model.createVault(masterPassword: masterPassword)
                            if model.vaultState == .unlocked { dismiss() }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                case .locked:
                    Button("Unlock") {
                        Task {
                            await model.unlockVault(masterPassword: masterPassword)
                            if model.vaultState == .unlocked { dismiss() }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                case .unlocked:
                    Button(showingChangePassword ? "Cancel Change" : "Change Master Password") {
                        showingChangePassword.toggle()
                        newPassword = ""
                    }
                    if showingChangePassword {
                        Button("Apply") {
                            Task {
                                await model.changeMasterPassword(newPassword)
                                showingChangePassword = false
                                newPassword = ""
                            }
                        }
                        .disabled(newPassword.isEmpty)
                    }
                    Button("Lock Now") {
                        Task {
                            await model.lockVault()
                            dismiss()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
        }
        .frame(width: 560, height: 400)
        .fileExporter(
            isPresented: $showingVaultExporter,
            document: vaultDocument,
            contentType: .data,
            defaultFilename: "capsule-encrypted-vault"
        ) { result in
            if case .failure(let error) = result { model.show(error) }
        }
        .fileImporter(
            isPresented: $showingVaultImporter,
            allowedContentTypes: [.data, .json],
            allowsMultipleSelection: false
        ) { result in
            do {
                guard let url = try result.get().first else { return }
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                pendingVaultRestore = try Data(contentsOf: url)
            } catch {
                model.show(error)
            }
        }
        .confirmationDialog(
            "Replace Encrypted Vault?",
            isPresented: Binding(
                get: { pendingVaultRestore != nil },
                set: { if !$0 { pendingVaultRestore = nil } }
            )
        ) {
            Button("Restore Vault", role: .destructive) {
                guard let data = pendingVaultRestore else { return }
                pendingVaultRestore = nil
                Task {
                    let restored = await model.restoreEncryptedVaultBackup(
                        data,
                        masterPassword: backupMasterPassword
                    )
                    if restored { dismiss() }
                }
            }
            Button("Cancel", role: .cancel) { pendingVaultRestore = nil }
        } message: {
            Text("Capsule validates the encrypted envelope, master password, and all credentials referenced by current metadata before replacing the Vault. A successful restore returns the Vault to locked state.")
        }
    }

    private var stateLabel: String {
        switch model.vaultState {
        case .missing: "Not created"
        case .locked: "Locked"
        case .unlocked: "Unlocked"
        }
    }
}

struct KnownHostSheet: View {
    @ObservedObject var model: AppModel
    let trust: AppModel.PendingTrust

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label(
                trust.previous == nil ? "Verify SSH Host Key" : "SSH Host Key Changed",
                systemImage: trust.previous == nil ? "checkmark.shield" : "exclamationmark.shield"
            )
            .font(.title3.weight(.semibold))
            .foregroundStyle(trust.previous == nil ? Theme.primaryText : Theme.danger)
            Text(
                trust.previous == nil
                    ? "Capsule has not connected to this Host before. Compare the fingerprint with a trusted source."
                    : "The presented key does not match the previously accepted key. The connection is blocked by default."
            )
            .foregroundStyle(.secondary)
            if let previous = trust.previous {
                fingerprint(title: "Previously accepted", value: previous.fingerprint)
            }
            fingerprint(title: "Presented", value: trust.presented.fingerprint)
            LabeledContent("Algorithm", value: trust.presented.algorithm)
            Spacer()
            HStack {
                Button("Reject", role: .cancel) { Task { await model.rejectPendingTrust() } }
                Spacer()
                Button(trust.previous == nil ? "Accept and Connect" : "Replace Key and Connect") {
                    Task { await model.acceptPendingTrust() }
                }
                .buttonStyle(.borderedProminent)
                .tint(trust.previous == nil ? Theme.accent : Theme.danger)
            }
        }
        .padding(22)
        .frame(width: 580, height: 390)
        .interactiveDismissDisabled()
    }

    private func fingerprint(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.elevated, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

struct PassphraseSheet: View {
    @ObservedObject var model: AppModel
    @State private var passphrase = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Private-Key Passphrase").font(.title3.weight(.semibold))
            Text("This passphrase is used only for the current connection and is not saved.")
                .foregroundStyle(.secondary)
            SecureField("Passphrase", text: $passphrase)
            Spacer()
            HStack {
                Button("Cancel", role: .cancel) {
                    if case .terminal(let request) = model.pendingPassphrase,
                       model.terminalPresentation?.request.id == request.id {
                        model.terminalPresentation = nil
                        model.terminalSecurityPrompt = nil
                    }
                    switch model.pendingPassphrase {
                    case .remoteDockerMutationPreparation(let intent):
                        model.dismissRemoteDockerMutation(
                            hostID: intent.host.id
                        )
                    case .remoteDockerMutationExecution(let execution):
                        model.dismissRemoteDockerMutation(
                            hostID: execution.plan.request.hostID
                        )
                    default:
                        break
                    }
                    model.pendingPassphrase = nil
                }
                Spacer()
                Button("Connect") {
                    let submittedPassphrase = OneTimeSecretInput.take(&passphrase)
                    switch model.pendingPassphrase {
                    case .remoteCommand(let request):
                        model.pendingPassphrase = nil
                        Task {
                            await model.executeRemoteCommand(
                                request,
                                unsavedPassphrase: submittedPassphrase
                            )
                        }
                    case .refresh(let hostID):
                        model.pendingPassphrase = nil
                        Task {
                            await model.refresh(
                                hostID: hostID,
                                unsavedPassphrase: submittedPassphrase
                            )
                        }
                    case .terminal(let request):
                        model.pendingPassphrase = nil
                        model.terminalSecurityPrompt = nil
                        Task {
                            await model.startTerminal(
                                request: request,
                                unsavedPassphrase: submittedPassphrase
                            )
                        }
                    case .remoteDockerRefresh(let request):
                        model.pendingPassphrase = nil
                        Task {
                            await model.refreshRemoteDocker(
                                request: request,
                                unsavedPassphrase: submittedPassphrase
                            )
                        }
                    case .remoteDockerRead(let request):
                        model.pendingPassphrase = nil
                        Task {
                            await model.readRemoteDocker(
                                request: request,
                                unsavedPassphrase: submittedPassphrase
                            )
                        }
                    case .remoteDockerMutationPreparation(let intent):
                        model.pendingPassphrase = nil
                        Task {
                            await model.prepareRemoteDockerMutation(
                                intent: intent,
                                unsavedPassphrase: submittedPassphrase
                            )
                        }
                    case .remoteDockerMutationExecution(let execution):
                        model.pendingPassphrase = nil
                        Task {
                            await model.executeRemoteDockerMutation(
                                execution: execution,
                                unsavedPassphrase: submittedPassphrase
                            )
                        }
                    case nil:
                        return
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(passphrase.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 480, height: 230)
        .interactiveDismissDisabled()
    }
}
