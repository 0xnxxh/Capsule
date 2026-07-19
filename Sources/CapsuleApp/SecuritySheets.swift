import CapsuleCore
import SwiftUI
import UniformTypeIdentifiers

struct VaultSheet: View {
    let model: AppModel
    @Bindable private var securityState: SecurityPromptFeatureState
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var masterPassword = ""
    @State private var confirmation = ""
    @State private var newPassword = ""
    @State private var backupMasterPassword = ""
    @State private var showingChangePassword = false
    @State private var vaultDocument = BackupFileDocument()
    @State private var showingVaultExporter = false
    @State private var showingVaultImporter = false
    @State private var pendingVaultRestore: Data?
    @State private var validationMessage: String?

    init(model: AppModel) {
        self.model = model
        self._securityState = Bindable(model.securityState)
    }

    var body: some View {
        CapsuleModal {
            CapsuleSectionHeader(
                title: copy("vault.title"),
                detail: copy("vault.detail")
            )
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                statePanel
                accessPanel
                backupPanel
            }
        } footer: {
            footer
        }
        .capsuleSheet(width: 620, minHeight: 480, idealHeight: 680)
        .accessibilityIdentifier("vault.sheet")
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
            allowsMultipleSelection: false,
            onCompletion: importVault
        )
        .accessibilityHidden(pendingVaultRestore != nil)
        .overlay {
            if pendingVaultRestore != nil {
                restoreReview
            }
        }
        .capsuleErrorOverlay(message: $securityState.alertMessage)
    }

    private var statePanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(title: copy("vault.state.title"))
                HStack {
                    Text(copy("vault.state.label"))
                        .font(CapsuleTypography.label)
                        .foregroundStyle(theme.palette.secondaryText.color)
                    Spacer()
                    StatusPill(text: stateLabel, kind: stateKind)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(copy("vault.storage"))
                        .font(CapsuleTypography.label)
                        .foregroundStyle(theme.palette.secondaryText.color)
                    Spacer()
                    Text(model.paths.vaultURL.path)
                        .font(CapsuleTypography.mono)
                        .foregroundStyle(theme.palette.primaryText.color)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(model.paths.vaultURL.path)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var accessPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("vault.access.title"),
                    detail: copy("vault.access.detail")
                )
                if let validationMessage {
                    Label(validationMessage, systemImage: "exclamationmark.circle")
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.danger.color)
                }
                switch securityState.vaultState {
                case .missing:
                    secureField("vault.create.password", text: $masterPassword, id: "vault.create.password")
                    secureField("vault.create.confirm", text: $confirmation, id: "vault.create.confirm")
                    Text(copy("vault.create.warning"))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.warning.color)
                case .locked:
                    secureField("vault.unlock.password", text: $masterPassword, id: "vault.unlock.password")
                case .unlocked:
                    Label(copy("vault.unlocked.detail"), systemImage: "lock.open")
                        .font(CapsuleTypography.body)
                        .foregroundStyle(theme.palette.accent.color)
                    if showingChangePassword {
                        secureField("vault.change.password", text: $newPassword, id: "vault.change.password")
                    }
                }
            }
        }
    }

    private var backupPanel: some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                CapsuleSectionHeader(
                    title: copy("vault.backup.title"),
                    detail: copy("vault.backup.detail")
                )
                secureField(
                    "vault.backup.password",
                    text: $backupMasterPassword,
                    id: "vault.backup.password"
                )
                HStack(spacing: CapsuleSpacing.sm) {
                    if securityState.vaultState != .missing {
                        Button(copy("vault.backup.export"), action: exportVault)
                            .buttonStyle(.capsuleSecondary)
                    }
                    Button(copy("vault.backup.restore")) {
                        showingVaultImporter = true
                    }
                    .buttonStyle(.capsuleSecondary)
                    .disabled(backupMasterPassword.isEmpty)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: CapsuleSpacing.sm) {
            Button(copy("common.close")) { dismiss() }
                .buttonStyle(.capsuleSecondary)
                .keyboardShortcut(.cancelAction)
            Spacer()
            switch securityState.vaultState {
            case .missing:
                Button(copy("vault.create.action"), action: createVault)
                    .buttonStyle(.capsulePrimary)
                    .keyboardShortcut(.defaultAction)
            case .locked:
                Button(copy("vault.unlock.action"), action: unlockVault)
                    .buttonStyle(.capsulePrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(masterPassword.isEmpty)
            case .unlocked:
                Button(
                    copy(showingChangePassword ? "vault.change.cancel" : "vault.change.action")
                ) {
                    showingChangePassword.toggle()
                    newPassword = ""
                }
                .buttonStyle(.capsuleSecondary)
                if showingChangePassword {
                    Button(copy("vault.change.apply"), action: changePassword)
                        .buttonStyle(.capsulePrimary)
                        .disabled(newPassword.isEmpty)
                }
                Button(copy("vault.lock.action"), action: lockVault)
                    .buttonStyle(.capsuleDanger)
            }
        }
    }

    private var restoreReview: some View {
        CapsuleModalScrim(
            opacity: 0.58,
            identifier: "vault.restore.review"
        ) {
            CapsuleMessageModal(
                symbol: "lock.rotation",
                title: copy("vault.restore.title"),
                detail: copy("vault.restore.detail"),
                confirmTitle: copy("vault.restore.action"),
                confirmRole: .danger,
                cancelTitle: copy("common.cancel"),
                confirm: restoreVault,
                cancel: { pendingVaultRestore = nil }
            )
        }
    }

    private func secureField(
        _ key: String,
        text: Binding<String>,
        id: String
    ) -> some View {
        CapsuleField(label: copy(key), hint: nil, error: nil) {
            SecureField("", text: text)
                .accessibilityIdentifier(id)
        }
    }

    private func createVault() {
        guard !masterPassword.isEmpty, masterPassword == confirmation else {
            validationMessage = copy("vault.create.mismatch")
            return
        }
        validationMessage = nil
        let submitted = OneTimeSecretInput.take(&masterPassword)
        confirmation = ""
        Task {
            await model.createVault(masterPassword: submitted)
            if securityState.vaultState == .unlocked { dismiss() }
        }
    }

    private func unlockVault() {
        let submitted = OneTimeSecretInput.take(&masterPassword)
        Task {
            await model.unlockVault(masterPassword: submitted)
            if securityState.vaultState == .unlocked { dismiss() }
        }
    }

    private func changePassword() {
        let submitted = OneTimeSecretInput.take(&newPassword)
        Task {
            await model.changeMasterPassword(submitted)
            showingChangePassword = false
        }
    }

    private func lockVault() {
        Task {
            await model.lockVault()
            dismiss()
        }
    }

    private func exportVault() {
        Task {
            guard let data = await model.exportEncryptedVaultBackup() else { return }
            vaultDocument = BackupFileDocument(data: data)
            showingVaultExporter = true
        }
    }

    private func importVault(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            pendingVaultRestore = try Data(contentsOf: url)
        } catch {
            model.show(error)
        }
    }

    private func restoreVault() {
        guard let data = pendingVaultRestore else { return }
        pendingVaultRestore = nil
        let submitted = OneTimeSecretInput.take(&backupMasterPassword)
        Task {
            let restored = await model.restoreEncryptedVaultBackup(
                data,
                masterPassword: submitted
            )
            if restored { dismiss() }
        }
    }

    private var stateLabel: String {
        switch securityState.vaultState {
        case .missing: copy("vault.missing")
        case .locked: copy("vault.locked")
        case .unlocked: copy("vault.unlocked")
        }
    }

    private var stateKind: CapsuleStatusKind {
        switch securityState.vaultState {
        case .missing: .warning
        case .locked: .neutral
        case .unlocked: .healthy
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

struct KnownHostSheet: View {
    let model: AppModel
    @Bindable private var securityState: SecurityPromptFeatureState
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let trust: AppModel.PendingTrust

    init(model: AppModel, trust: AppModel.PendingTrust) {
        self.model = model
        self.trust = trust
        self._securityState = Bindable(model.securityState)
    }

    var body: some View {
        CapsuleModal {
            HStack(alignment: .top, spacing: CapsuleSpacing.md) {
                Image(systemName: isChanged ? "exclamationmark.shield" : "checkmark.shield")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(isChanged ? theme.palette.danger.color : theme.palette.accent.color)
                CapsuleSectionHeader(
                    title: copy(isChanged ? "trust.changed.title" : "trust.verify.title"),
                    detail: copy(isChanged ? "trust.changed.detail" : "trust.verify.detail")
                )
            }
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                if let previous = trust.previous {
                    fingerprint(
                        title: copy("trust.previous"),
                        value: previous.fingerprint
                    )
                }
                fingerprint(
                    title: copy("trust.presented"),
                    value: trust.presented.fingerprint
                )
                SurfacePanel {
                    HStack {
                        Text(copy("trust.algorithm"))
                            .font(CapsuleTypography.label)
                            .foregroundStyle(theme.palette.secondaryText.color)
                        Spacer()
                        Text(trust.presented.algorithm)
                            .font(CapsuleTypography.mono)
                            .foregroundStyle(theme.palette.primaryText.color)
                    }
                }
            }
        } footer: {
            HStack {
                Button(copy("trust.reject")) {
                    Task { await model.rejectPendingTrust() }
                }
                .buttonStyle(.capsuleSecondary)
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button(copy(isChanged ? "trust.replace" : "trust.accept")) {
                    Task { await model.acceptPendingTrust() }
                }
                .buttonStyle(isChanged ? .capsuleDanger : .capsulePrimary)
                .keyboardShortcut(.defaultAction)
            }
        }
        .capsuleSheet(
            width: 620,
            minHeight: isChanged ? 460 : 420,
            idealHeight: isChanged ? 560 : 500
        )
        .interactiveDismissDisabled()
        .accessibilityIdentifier("trust.sheet")
        .capsuleErrorOverlay(message: $securityState.alertMessage)
    }

    private var isChanged: Bool { trust.previous != nil }

    private func fingerprint(title: String, value: String) -> some View {
        SurfacePanel {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                Text(title)
                    .font(CapsuleTypography.label)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Text(value)
                    .font(CapsuleTypography.mono)
                    .foregroundStyle(theme.palette.primaryText.color)
                    .textSelection(.enabled)
            }
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

struct PassphraseSheet: View {
    let model: AppModel
    @Bindable private var securityState: SecurityPromptFeatureState
    @Bindable private var terminalState: TerminalFeatureState
    @Environment(\.locale) private var locale
    @State private var passphrase = ""

    init(model: AppModel) {
        self.model = model
        self._securityState = Bindable(model.securityState)
        self._terminalState = Bindable(model.terminalState)
    }

    var body: some View {
        CapsuleModal {
            CapsuleSectionHeader(
                title: copy("passphrase.title"),
                detail: copy("passphrase.detail")
            )
        } bodyContent: {
            CapsuleField(
                label: copy("passphrase.field"),
                hint: copy("passphrase.hint"),
                error: nil
            ) {
                SecureField("", text: $passphrase)
                    .accessibilityIdentifier("passphrase.field")
            }
        } footer: {
            HStack {
                Button(copy("common.cancel"), action: cancel)
                    .buttonStyle(.capsuleSecondary)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(copy("passphrase.connect"), action: connect)
                    .buttonStyle(.capsulePrimary)
                    .keyboardShortcut(.defaultAction)
                    .disabled(passphrase.isEmpty)
            }
        }
        .capsuleSheet(width: 500, minHeight: 280, idealHeight: 360)
        .interactiveDismissDisabled()
        .accessibilityIdentifier("passphrase.sheet")
        .capsuleErrorOverlay(message: $securityState.alertMessage)
    }

    private func cancel() {
        if case .terminal(let request) = securityState.pendingPassphrase,
           terminalState.presentation?.request.id == request.id {
            terminalState.presentation = nil
            terminalState.securityPrompt = nil
        }
        switch securityState.pendingPassphrase {
        case .remoteDockerMutationPreparation(let intent):
            model.dismissRemoteDockerMutation(hostID: intent.host.id)
        case .remoteDockerMutationExecution(let execution):
            model.dismissRemoteDockerMutation(hostID: execution.plan.request.hostID)
        default:
            break
        }
        securityState.pendingPassphrase = nil
    }

    private func connect() {
        let submittedPassphrase = OneTimeSecretInput.take(&passphrase)
        switch securityState.pendingPassphrase {
        case .remoteCommand(let request):
            securityState.pendingPassphrase = nil
            Task {
                await model.executeRemoteCommand(
                    request,
                    unsavedPassphrase: submittedPassphrase
                )
            }
        case .refresh(let hostID):
            securityState.pendingPassphrase = nil
            Task {
                await model.refresh(
                    hostID: hostID,
                    unsavedPassphrase: submittedPassphrase
                )
            }
        case .terminal(let request):
            securityState.pendingPassphrase = nil
            terminalState.securityPrompt = nil
            Task {
                await model.startTerminal(
                    request: request,
                    unsavedPassphrase: submittedPassphrase
                )
            }
        case .remoteDockerRefresh(let request):
            securityState.pendingPassphrase = nil
            Task {
                await model.refreshRemoteDocker(
                    request: request,
                    unsavedPassphrase: submittedPassphrase
                )
            }
        case .remoteDockerRead(let request):
            securityState.pendingPassphrase = nil
            Task {
                await model.readRemoteDocker(
                    request: request,
                    unsavedPassphrase: submittedPassphrase
                )
            }
        case .remoteDockerMutationPreparation(let intent):
            securityState.pendingPassphrase = nil
            Task {
                await model.prepareRemoteDockerMutation(
                    intent: intent,
                    unsavedPassphrase: submittedPassphrase
                )
            }
        case .remoteDockerMutationExecution(let execution):
            securityState.pendingPassphrase = nil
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

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}
