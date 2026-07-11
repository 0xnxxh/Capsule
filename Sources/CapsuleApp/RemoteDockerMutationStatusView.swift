import CapsuleCore
import SwiftUI

struct RemoteDockerMutationStatusView: View {
    @ObservedObject var model: AppModel
    let host: CapsuleCore.Host
    let mutation: RemoteDockerPresentation.Mutation

    var body: some View {
        switch mutation {
        case .idle:
            EmptyView()
        case .preparing:
            statusBox(
                title: "Calculating current impact",
                message: "Capsule is re-reading this Host before creating an immutable preview.",
                icon: "arrow.triangle.2.circlepath"
            )
        case .reviewing(let plan):
            RemoteDockerMutationReviewView(
                model: model,
                host: host,
                plan: plan
            )
        case .executing:
            statusBox(
                title: "Executing and verifying",
                message: "Cancellation does not roll back remote work. Capsule will attempt a safe truth refresh.",
                icon: "arrow.triangle.2.circlepath"
            )
        case .finished(let plan, let outcome):
            RemoteDockerMutationResultView(
                model: model,
                host: host,
                plan: plan,
                outcome: outcome
            )
        case .failed(let failure):
            VStack(alignment: .leading, spacing: 8) {
                Label("Mutation blocked", systemImage: "exclamationmark.triangle")
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.danger)
                Text(failure.displayMessage)
                Button("Dismiss") {
                    model.dismissRemoteDockerMutation(hostID: host.id)
                }
            }
            .dockerMutationBox(color: Theme.danger)
        }
    }

    private func statusBox(
        title: String,
        message: String,
        icon: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).fontWeight(.semibold)
            Text(message).font(.caption).foregroundStyle(.secondary)
        }
        .dockerMutationBox(color: Theme.accent)
    }
}

private struct RemoteDockerMutationReviewView: View {
    @ObservedObject var model: AppModel
    let host: CapsuleCore.Host
    let plan: RemoteDockerMutationPlan
    @State private var elevatedConfirmed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Impact Preview", systemImage: "checklist")
                    .font(.headline)
                Spacer()
                Text(plan.request.action.displayLabel)
                    .font(.caption.monospaced())
            }
            hostBinding
            metrics
            objects(title: "Targets", values: plan.impact.targets)
            objects(title: "Dependencies", values: plan.impact.dependencies)
            composeImpact
            flags
            Text("Recovery: \(plan.impact.recoveryGuidance)")
                .font(.caption)
            if plan.impact.risk == .elevated {
                Toggle(
                    "I understand the irreversible and data-loss warnings above.",
                    isOn: $elevatedConfirmed
                )
                .toggleStyle(.checkbox)
            }
            HStack {
                Button("Cancel", role: .cancel) {
                    model.dismissRemoteDockerMutation(hostID: host.id)
                }
                Spacer()
                Button("Confirm and Execute", role: executeRole) {
                    Task {
                        await model.executeRemoteDockerMutation(
                            plan: plan,
                            elevatedConfirmed: elevatedConfirmed
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(plan.impact.risk == .elevated ? Theme.danger : Theme.accent)
                .disabled(plan.impact.risk == .elevated && !elevatedConfirmed)
            }
        }
        .dockerMutationBox(
            color: plan.impact.risk == .elevated ? Theme.danger : Theme.accent
        )
    }

    private var hostBinding: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Host \(host.name) · \(host.username)@\(host.hostname):\(host.port) · \(host.environment.rawValue)")
            Text("Host ID \(plan.request.hostID.uuidString)")
            Text("Baseline \(plan.request.baselineSampledAt.formatted(date: .abbreviated, time: .standard)) · capability schema v\(plan.request.capabilityVersion.schemaVersion)")
        }
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
    }

    private var metrics: some View {
        HStack(spacing: 18) {
            LabeledContent("Affected", value: String(plan.impact.affectedCount))
            LabeledContent("Risk", value: plan.impact.risk.rawValue)
            LabeledContent("In use", value: yesNo(plan.impact.inUse))
            LabeledContent("Reclaimable", value: reclaimableValue)
        }
        .font(.caption)
    }

    private func objects(
        title: String,
        values: [RemoteDockerMutationImpactObject]
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold))
            if values.isEmpty {
                Text("None").foregroundStyle(.secondary)
            } else {
                ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                    Text("\(value.kind.rawValue) · \(value.name) · \(value.id) · \(value.state)")
                        .textSelection(.enabled)
                }
            }
        }
        .font(.caption.monospaced())
    }

    @ViewBuilder
    private var composeImpact: some View {
        if !plan.impact.projects.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                impactLine("Projects", plan.impact.projects)
                impactLine("Services", plan.impact.services)
                impactLine("Containers", plan.impact.containers)
                impactLine("Networks", plan.impact.networks)
                impactLine("Volumes", plan.impact.volumes)
            }
            .font(.caption.monospaced())
        }
    }

    private var flags: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Force: \(yesNo(plan.impact.force)) · Remove volumes: \(yesNo(plan.impact.removeVolumes)) · Remove orphans: \(yesNo(plan.impact.removeOrphans))")
            Text("Force recreate: \(yesNo(plan.impact.forceRecreate)) · Irreversible: \(yesNo(plan.impact.irreversible)) · Data loss risk: \(yesNo(plan.impact.dataLossRisk))")
        }
        .font(.caption.monospaced())
        .foregroundStyle(
            plan.impact.irreversible || plan.impact.dataLossRisk
                ? Theme.danger : .secondary
        )
    }

    private func impactLine(_ title: String, _ values: [String]) -> some View {
        Text("\(title): \(values.isEmpty ? "None" : values.joined(separator: ", "))")
    }

    private func yesNo(_ value: Bool) -> String { value ? "Yes" : "No" }

    private var reclaimableValue: String {
        guard let bytes = plan.impact.reclaimableBytes else {
            return "Unknown before execution"
        }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private var executeRole: ButtonRole? {
        plan.impact.risk == .elevated ? .destructive : nil
    }
}

private struct RemoteDockerMutationResultView: View {
    @ObservedObject var model: AppModel
    let host: CapsuleCore.Host
    let plan: RemoteDockerMutationPlan
    let outcome: RemoteDockerMutationOutcome

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(resultTitle, systemImage: resultIcon)
                .font(.headline)
                .foregroundStyle(resultColor)
            Text(resultMessage)
            Text("Host \(host.name) · \(host.username)@\(host.hostname):\(host.port) · \(host.environment.rawValue)")
                .font(.caption.monospaced())
                .textSelection(.enabled)
            if let result = outcome.remoteResult {
                Text("Remote exit \(result.exitStatus) · \(String(format: "%.1f", result.durationMilliseconds)) ms")
                    .font(.caption.monospaced())
                output("Standard output", result.standardOutput)
                output("Standard error", result.standardError)
            }
            if let snapshot = verifiedSnapshot {
                Text("CLI truth sampled \(snapshot.sampledAt.formatted(date: .abbreviated, time: .standard)).")
                    .font(.caption.monospaced())
            }
            Text("Cancellation never implies rollback. Unknown results require the displayed refreshed truth or another manual refresh.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("Dismiss") {
                    model.dismissRemoteDockerMutation(hostID: host.id)
                }
                Spacer()
                Button("Refresh Docker") {
                    model.dismissRemoteDockerMutation(hostID: host.id)
                    Task { await model.refreshRemoteDocker(hostID: host.id) }
                }
            }
        }
        .dockerMutationBox(color: resultColor)
    }

    private var resultTitle: String {
        switch outcome.verification {
        case .notDispatched: "Not dispatched"
        case .verified: "Mutation verified"
        case .executedUnconfirmed: "Mutation executed; truth unconfirmed"
        case .outcomeUnknown: "Remote outcome unknown"
        }
    }

    private var resultMessage: String {
        switch outcome.verification {
        case .notDispatched(let failure): failure.displayMessage
        case .verified: "Post-action CLI truth confirms the expected state."
        case .executedUnconfirmed(let failure):
            "The remote command returned, but current truth is not confirmed. \(failure.displayMessage)"
        case .outcomeUnknown(let refresh, let failure):
            refresh == nil
                ? "Dispatch may have occurred and refresh failed. \(failure.displayMessage)"
                : "Dispatch may have occurred; the safe refresh is shown as current truth. \(failure.displayMessage)"
        }
    }

    private var verifiedSnapshot: RemoteDockerSnapshot? {
        switch outcome.verification {
        case .verified(let snapshot): snapshot
        case .outcomeUnknown(let snapshot, _): snapshot
        default: nil
        }
    }

    private var resultColor: Color {
        switch outcome.verification {
        case .verified: Theme.accent
        case .notDispatched: Theme.warning
        case .executedUnconfirmed, .outcomeUnknown: Theme.danger
        }
    }

    private var resultIcon: String {
        switch outcome.verification {
        case .verified: "checkmark.circle"
        case .notDispatched: "nosign"
        case .executedUnconfirmed: "questionmark.circle"
        case .outcomeUnknown: "exclamationmark.triangle"
        }
    }

    private func output(_ title: String, _ value: String) -> some View {
        Group {
            if !value.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    ScrollView([.horizontal, .vertical]) {
                        Text(value)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 140)
                }
            }
        }
    }
}

private extension RemoteDockerMutationAction {
    var displayLabel: String {
        switch self {
        case .containerStart: "Container start"
        case .containerStop: "Container stop"
        case .containerRestart: "Container restart"
        case .containerKill: "Container kill"
        case .containerRemove: "Container remove"
        case .containerExec: "Container exec (non-interactive)"
        case .imagePull: "Image pull"
        case .imageTag: "Image tag"
        case .imageRemove: "Image remove"
        case .imagePrune: "Image prune"
        case .composePull: "Compose pull"
        case .composeUp: "Compose up"
        case .composeDown: "Compose down"
        case .composeStart: "Compose start"
        case .composeStop: "Compose stop"
        case .composeRestart: "Compose restart"
        case .composeLogs: "Compose logs"
        }
    }
}

private extension View {
    func dockerMutationBox(color: Color) -> some View {
        padding(12)
            .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(color.opacity(0.35)))
    }
}
