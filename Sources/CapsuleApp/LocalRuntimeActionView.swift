import CapsuleCore
import SwiftUI

struct LocalRuntimeActionView: View {
    @ObservedObject var model: AppModel
    @State private var previewConfirmed = false
    @State private var elevatedConfirmed = false
    @State private var registrySecret = ""

    var body: some View {
        switch model.localRuntimeResourceAction {
        case .idle:
            EmptyView()
        case .preparing:
            ProgressView("Re-reading truth and calculating exact impact…")
                .runtimeCard()
                .accessibilityIdentifier("local-runtime-action-preparing")
        case .reviewing(let plan):
            review(plan)
        case .executing(let plan):
            executing(plan)
        case .finished(let plan, let outcome):
            finished(plan: plan, outcome: outcome)
        case .failed(let plan, let failure):
            failed(plan: plan, failure: failure)
        }
    }

    private func review(_ plan: AppModel.LocalRuntimeActionPlanState) -> some View {
        let presentation = PlanPresentation(plan)
        return VStack(alignment: .leading, spacing: 10) {
            Label("Review Exact Local Runtime Plan", systemImage: "checklist.checked")
                .font(.headline)
            runtimeFact("Operation", presentation.operation)
            runtimeFact("Executable", presentation.preview.executableURL.path)
            runtimeFact("Arguments", presentation.preview.arguments.joined(separator: " ⏎ "))
            runtimeFact("Affected count", "\(presentation.impact.affectedCount)")
            runtimeFact("Running", presentation.impact.running ? "Yes" : "No")
            runtimeFact("In use", presentation.impact.inUse ? "Yes" : "No")
            runtimeFact("Force", presentation.impact.force ? "Yes" : "No")
            runtimeFact("Irreversible", presentation.impact.irreversible ? "Yes" : "No")
            runtimeFact("Data loss risk", presentation.impact.dataLossRisk ? "Yes" : "No")
            if !presentation.impact.targets.isEmpty {
                impactObjects("Targets", presentation.impact.targets)
            }
            if !presentation.impact.dependencies.isEmpty {
                impactObjects("Dependencies", presentation.impact.dependencies)
            }
            Text(presentation.impact.recoveryGuidance)
                .font(.caption).foregroundStyle(.secondary)
            Toggle("I reviewed the exact executable, argv, resource IDs, state, dependencies, and affected count.", isOn: $previewConfirmed)
            if presentation.impact.risk == .elevated {
                Toggle("I accept force, interruption, data-loss, or irreversible impact. Cancellation does not imply rollback.", isOn: $elevatedConfirmed)
            }
            if presentation.requiresRegistrySecret {
                SecureField("One-time registry secret", text: $registrySecret)
                    .accessibilityIdentifier("local-runtime-registry-secret")
                Text("The value is copied once, cleared before async execution, and sent only through stdin.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Dismiss") {
                    resetConfirmation()
                    model.dismissLocalRuntimeResourceAction()
                }
                Spacer()
                Button("Execute Bound Plan") {
                    let secret: OneShotRegistrySecret?
                    if presentation.requiresRegistrySecret {
                        let submitted = OneTimeSecretInput.take(&registrySecret)
                        do {
                            secret = try OneShotRegistrySecret(submitted)
                        } catch {
                            model.show(error)
                            return
                        }
                    } else {
                        secret = nil
                    }
                    model.startLocalRuntimeActionExecution(
                        plan,
                        elevatedConfirmed: elevatedConfirmed,
                        registrySecret: secret
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(presentation.impact.risk == .elevated ? Theme.warning : Theme.accent)
                .disabled(
                    !previewConfirmed
                        || (presentation.impact.risk == .elevated && !elevatedConfirmed)
                        || (presentation.requiresRegistrySecret && registrySecret.isEmpty)
                )
                .accessibilityIdentifier("local-runtime-action-execute")
            }
        }
        .runtimeCard(color: presentation.impact.risk == .elevated ? Theme.warning : Theme.accent)
        .accessibilityIdentifier("local-runtime-action-review")
    }

    private func executing(_ plan: AppModel.LocalRuntimeActionPlanState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ProgressView("Executing \(PlanPresentation(plan).operation)…")
            if let progress = model.localRuntimeActionProgress {
                ScrollView {
                    Text(progress.output.isEmpty ? "Waiting for bounded output…" : progress.output)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 80, maxHeight: 220)
                if !progress.truncatedStreams.isEmpty {
                    Label("Output truncated", systemImage: "scissors")
                        .foregroundStyle(Theme.warning)
                }
            }
            Button("Cancel and Await Cleanup") {
                Task { await model.cancelLocalRuntimeResources() }
            }
            .accessibilityIdentifier("local-runtime-action-cancel")
            Text("Cancellation does not claim rollback. Fresh CLI truth is required before another action.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .runtimeCard(color: Theme.warning)
        .accessibilityIdentifier("local-runtime-action-executing")
    }

    private func finished(
        plan: AppModel.LocalRuntimeActionPlanState,
        outcome: AppModel.LocalRuntimeActionOutcomeState
    ) -> some View {
        let verification = verification(outcome)
        return VStack(alignment: .leading, spacing: 9) {
            Label(verification.localRuntimeTitle, systemImage: verificationIcon(verification))
                .font(.headline)
            Text(verification.localRuntimeMessage)
            runtimeFact("Operation", PlanPresentation(plan).operation)
            Text("No result class implies rollback. Partial or unknown outcomes must be resolved from fresh CLI truth.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Dismiss") {
                    resetConfirmation()
                    model.dismissLocalRuntimeResourceAction()
                }
                Spacer()
                Button("Refresh CLI Truth") {
                    resetConfirmation()
                    model.dismissLocalRuntimeResourceAction()
                    Task { await model.refreshLocalRuntime() }
                }
            }
        }
        .runtimeCard()
        .accessibilityIdentifier("local-runtime-action-outcome-\(verification.localRuntimeTitle)")
    }

    private func failed(
        plan: AppModel.LocalRuntimeActionPlanState?,
        failure: LocalRuntimeActionFailure
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Local runtime action blocked", systemImage: "exclamationmark.shield")
                .font(.headline).foregroundStyle(Theme.warning)
            Text(failure.localRuntimeMessage)
            if let plan { runtimeFact("Operation", PlanPresentation(plan).operation) }
            Text("No success or rollback is claimed.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Dismiss") {
                resetConfirmation()
                model.dismissLocalRuntimeResourceAction()
            }
        }
        .runtimeCard(color: Theme.warning)
        .accessibilityIdentifier("local-runtime-action-failed")
    }

    private func impactObjects(
        _ title: String,
        _ values: [LocalRuntimeActionImpactObject]
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold))
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                Text("\(value.kind.rawValue) · \(value.id) · \(value.state)")
                    .font(.caption.monospaced()).textSelection(.enabled)
            }
        }
    }

    private func verification(
        _ outcome: AppModel.LocalRuntimeActionOutcomeState
    ) -> LocalRuntimeActionVerification {
        switch outcome {
        case .container(let value): value.verification
        case .image(let value): value.verification
        case .system(let value): value.verification
        case .resource(let value): value.verification
        case .registry(let value): value.verification
        }
    }

    private func verificationIcon(_ value: LocalRuntimeActionVerification) -> String {
        switch value {
        case .verified: "checkmark.seal"
        case .notDispatched: "xmark.circle"
        case .partialApplication: "circle.lefthalf.filled"
        case .executedUnconfirmed, .outcomeUnknown: "questionmark.diamond"
        }
    }

    private func resetConfirmation() {
        previewConfirmed = false
        elevatedConfirmed = false
        registrySecret = ""
    }
}

private struct PlanPresentation {
    let operation: String
    let impact: LocalRuntimeActionImpact
    let preview: LocalRuntimeActionCommandPreview
    let requiresRegistrySecret: Bool

    init(_ plan: AppModel.LocalRuntimeActionPlanState) {
        switch plan {
        case .container(let value):
            operation = value.request.action.auditLabel
            impact = value.impact
            preview = value.preview
            requiresRegistrySecret = false
        case .image(let value):
            operation = String(describing: value.request.action).components(separatedBy: "(")[0]
            impact = value.impact
            preview = value.preview
            requiresRegistrySecret = false
        case .system(let value):
            operation = String(describing: value.request.action).components(separatedBy: "(")[0]
            impact = value.impact
            preview = value.preview
            requiresRegistrySecret = false
        case .resource(let value):
            operation = value.request.action.capability.rawValue
            impact = value.impact
            preview = value.preview
            requiresRegistrySecret = false
        case .registry(let value):
            operation = value.request.action.capability.rawValue
            impact = value.impact
            preview = value.preview
            if case .login = value.request.action {
                requiresRegistrySecret = true
            } else {
                requiresRegistrySecret = false
            }
        }
    }
}
