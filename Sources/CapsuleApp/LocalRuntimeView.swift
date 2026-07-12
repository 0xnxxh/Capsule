import CapsuleCore
import SwiftUI

struct LocalRuntimeView: View {
    @ObservedObject var model: AppModel
    let section: LocalRuntimeSection
    @State private var previewConfirmed = false
    @State private var interruptionConfirmed = false
    @State private var administratorAcknowledged = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                fixtureWarning
                sectionContent
            }
            .padding(22)
            .frame(maxWidth: 920, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.canvas)
        .task {
            if model.localRuntimeDependencies.runsUISmoke {
                await model.runLocalRuntimeUISmoke()
            } else {
                await model.refreshLocalRuntime()
            }
        }
        .accessibilityIdentifier("local-runtime-view")
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .dashboard:
            discoveryCard
            LocalRuntimeDashboardHistoryView(
                model: model,
                sections: [.dashboard]
            )
        case .containers:
            LocalRuntimeResourcesView(model: model, section: .containers)
        case .images:
            LocalRuntimeResourcesView(model: model, section: .images)
        case .volumes:
            LocalRuntimeManagedResourcesView(model: model, section: .volumes)
        case .networks:
            LocalRuntimeManagedResourcesView(model: model, section: .networks)
        case .registries:
            LocalRuntimeManagedResourcesView(model: model, section: .registries)
        case .system:
            LocalRuntimeCoreView(model: model, section: .system)
            updateCard
        case .history:
            LocalRuntimeDashboardHistoryView(model: model, sections: [.history])
        case .diagnostics:
            LocalRuntimeDashboardHistoryView(
                model: model,
                sections: [.diagnostics]
            )
        }
        LocalRuntimeActionView(model: model)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Local Runtime").font(.title2.weight(.semibold))
                Text("Apple container discovery and signed version management")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Refresh", systemImage: "arrow.clockwise") {
                Task { await model.refreshLocalRuntime() }
            }
            .disabled(model.localRuntimeOperationTask != nil)
        }
    }

    @ViewBuilder
    private var fixtureWarning: some View {
        if model.localRuntimeDependencies.isFixture {
            Label(
                "Controlled fixture truth — no developer Apple container is targeted.",
                systemImage: "testtube.2"
            )
            .foregroundStyle(Theme.warning)
            .runtimeCard(color: Theme.warning)
        }
    }

    private var discoveryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Discovery", systemImage: "magnifyingglass")
                .font(.headline)
            switch model.localRuntimeDiscovery {
            case .idle:
                Text("Discovery has not run.").foregroundStyle(.secondary)
            case .loading:
                ProgressView("Reading local CLI, service, and capabilities…")
            case .loaded(let snapshot):
                fact("Host", snapshot.hostSupport.displayValue)
                fact("Platform", platform(snapshot))
                fact("Binary", snapshot.binaryState.displayValue)
                fact("CLI version", snapshot.versionState.displayValue)
                fact("Service", snapshot.serviceState.state.rawValue)
                fact("Capabilities", capabilities(snapshot))
                fact("Running containers", snapshot.runningResources.displayValue)
                fact("Sampled", snapshot.sampledAt.formatted(date: .abbreviated, time: .standard))
                if !snapshot.issues.isEmpty {
                    fact("Unknown fields", snapshot.issues.map(String.init(describing:)).joined(separator: ", "))
                }
            }
        }
        .runtimeCard()
    }

    @ViewBuilder
    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Version Management", systemImage: "arrow.triangle.2.circlepath")
                .font(.headline)
            switch model.localRuntimeUpdate {
            case .idle:
                Text("Capsule checks Apple official release metadata only when you request a plan.")
                    .foregroundStyle(.secondary)
                Button("Check for Signed Update") {
                    resetAcknowledgements()
                    model.startLocalRuntimePreparation()
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
            case .preparing:
                ProgressView("Binding current runtime and Apple metadata…")
            case .reviewing(let plan):
                planReview(plan)
            case .executing:
                ProgressView("Verifying package and opening System Installer…")
                Button("Cancel") {
                    Task { await model.cancelLocalRuntimeOperation() }
                }
            case .finished(let plan, let outcome):
                outcomeView(plan: plan, outcome: outcome)
            case .failed(let plan, let failure):
                failureView(plan: plan, failure: failure)
            }
        }
        .runtimeCard()
    }

    private func planReview(_ plan: RuntimeUpdatePlan) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            fact("Operation", plan.request.operation.rawValue.capitalized)
            fact("Current", currentVersion(plan))
            fact("Target", plan.releaseSource.version.description)
            fact("Official source", "apple/container release \(plan.releaseSource.id)")
            fact("Signed asset", plan.releaseSource.asset.name)
            fact("SHA-256", plan.releaseSource.asset.sha256)
            fact("Permission", "System Installer administrator authorization")
            fact("Service interruption", plan.impact.serviceInterruptionRequired ? "Required" : "Not currently required")
            fact("Affected running containers", "\(plan.impact.runningContainerCount)")
            fact("Expires", plan.expiresAt.formatted(date: .abbreviated, time: .standard))
            Text("Verification: revalidate before and after download, then compare CLI version, package receipt, service state, and CLI smoke truth after Installer handoff.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle("I reviewed the exact version, source, digest, and verification plan.", isOn: $previewConfirmed)
            Toggle("I understand the service must be stopped and running containers may be interrupted.", isOn: $interruptionConfirmed)
            Toggle("I understand System Installer will request administrator authorization.", isOn: $administratorAcknowledged)
            HStack {
                Button("Cancel") { model.dismissLocalRuntimeUpdate() }
                Spacer()
                Button("Verify and Open Installer") {
                    model.startLocalRuntimeExecution(
                        plan: plan,
                        previewConfirmed: previewConfirmed,
                        interruptionConfirmed: interruptionConfirmed,
                        administratorAuthorizationAcknowledged: administratorAcknowledged
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(!allAcknowledged)
            }
        }
    }

    private func outcomeView(
        plan: RuntimeUpdatePlan,
        outcome: RuntimeUpdateOutcome
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(outcomeTitle(outcome.verification), systemImage: outcomeIcon(outcome.verification))
                .font(.headline)
            Text(outcomeMessage(outcome.verification))
            fact("Installer presented", outcome.handoff == nil ? "No" : "Yes")
            fact("Target", plan.releaseSource.version.description)
            Text("Cancellation and uncertainty never imply rollback. Re-run discovery before another plan.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if model.localRuntimeAuditPersistenceFailed {
                Text("Warning: the outcome was observed but its audit record could not be persisted.")
                    .foregroundStyle(Theme.warning)
            }
            HStack {
                Button("Dismiss") { model.dismissLocalRuntimeUpdate() }
                Spacer()
                Button("Refresh Discovery") {
                    model.dismissLocalRuntimeUpdate()
                    Task { await model.refreshLocalRuntime() }
                }
            }
        }
    }

    private func failureView(
        plan: RuntimeUpdatePlan?,
        failure: AppModel.LocalRuntimeUpdateFailure
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Update blocked", systemImage: "exclamationmark.shield")
                .font(.headline)
                .foregroundStyle(Theme.warning)
            Text(failureMessage(failure))
            if plan != nil {
                Text("No successful update is claimed. Review fresh discovery and prepare a new plan if state changed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Dismiss") { model.dismissLocalRuntimeUpdate() }
                Spacer()
                Button("Prepare Again") {
                    resetAcknowledgements()
                    model.startLocalRuntimePreparation()
                }
            }
        }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary).frame(width: 180, alignment: .leading)
            Text(value).textSelection(.enabled)
        }
        .font(.system(size: 12, design: .monospaced))
    }

    private func platform(_ snapshot: LocalRuntimeDiscoverySnapshot) -> String {
        let version = snapshot.platform.operatingSystemVersion
        return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion) · \(snapshot.platform.architecture) · \(snapshot.platform.buildVersion)"
    }

    private func capabilities(_ snapshot: LocalRuntimeDiscoverySnapshot) -> String {
        snapshot.capabilities.values.isEmpty
            ? "None confirmed"
            : snapshot.capabilities.values.map(\.rawValue).sorted().joined(separator: ", ")
    }

    private func currentVersion(_ plan: RuntimeUpdatePlan) -> String {
        switch plan.request.environment.discovery.versionState {
        case .installed(let info): info.version.description
        case .notInstalled: "Not installed"
        default: "Unknown"
        }
    }

    private var allAcknowledged: Bool {
        previewConfirmed && interruptionConfirmed && administratorAcknowledged
    }

    private func resetAcknowledgements() {
        previewConfirmed = false
        interruptionConfirmed = false
        administratorAcknowledged = false
    }

    private func outcomeTitle(_ verification: RuntimeUpdateVerification) -> String {
        switch verification {
        case .notDispatched: "Not dispatched"
        case .verified: "Update verified"
        case .executedUnconfirmed: "Installer opened; truth unconfirmed"
        case .partialUpdate: "Partial update observed"
        case .outcomeUnknown: "Update outcome unknown"
        }
    }

    private func outcomeIcon(_ verification: RuntimeUpdateVerification) -> String {
        switch verification {
        case .verified: "checkmark.seal"
        case .notDispatched: "xmark.circle"
        case .partialUpdate: "circle.lefthalf.filled"
        case .executedUnconfirmed, .outcomeUnknown: "questionmark.diamond"
        }
    }

    private func outcomeMessage(_ verification: RuntimeUpdateVerification) -> String {
        switch verification {
        case .notDispatched(let failure): failure.localRuntimeMessage
        case .verified: "CLI, package receipt, service, and smoke truth match the target."
        case .executedUnconfirmed(_, let failure):
            "Installer accepted the package, but verification is incomplete. \(failure.localRuntimeMessage)"
        case .partialUpdate:
            "CLI and package receipt disagree. Do not retry until current truth is understood."
        case .outcomeUnknown(let failure):
            "Installer may have run, but post-update truth is unavailable. \(failure.localRuntimeMessage)"
        }
    }

    private func failureMessage(_ failure: AppModel.LocalRuntimeUpdateFailure) -> String {
        switch failure {
        case .runtime(let value): value.localRuntimeMessage
        case .auditPersistence: "Required audit evidence could not be persisted, so execution was blocked."
        case .unexpected: "An unexpected local runtime error occurred. No success is claimed."
        }
    }
}

extension View {
    func runtimeCard(color: Color = Theme.elevated) -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(color.opacity(0.55), lineWidth: 1)
            )
    }
}
