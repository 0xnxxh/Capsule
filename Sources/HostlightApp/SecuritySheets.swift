import HostlightCore
import SwiftUI

struct VaultSheet: View {
    @ObservedObject var model: AppModel
    @State private var masterPassword = ""
    @State private var confirmation = ""
    @State private var newPassword = ""
    @State private var showingChangePassword = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Encrypted Credential Vault").font(.title3.weight(.semibold))
                    Text("Hostlight does not use Apple Keychain. The master password cannot be recovered.")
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
                    ? "Hostlight has not connected to this Host before. Compare the fingerprint with a trusted source."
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
                Button("Cancel", role: .cancel) { model.pendingPassphraseHostID = nil }
                Spacer()
                Button("Connect") {
                    guard let hostID = model.pendingPassphraseHostID else { return }
                    model.pendingPassphraseHostID = nil
                    Task { await model.refresh(hostID: hostID, unsavedPassphrase: passphrase) }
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
