import CapsuleCore
import SwiftUI

struct RemoteDockerMutationStatusView: View {
    @Bindable var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host
    let mutation: RemoteDockerPresentation.Mutation

    var body: some View {
        if case .idle = mutation {
            EmptyView()
        } else if mutation.showsOverlay {
            CapsuleModalScrim(identifier: "docker.mutation.overlay") {
                overlayContent
                    .frame(minWidth: 520, idealWidth: 680, maxWidth: 760)
                    .frame(maxHeight: 680)
            }
        } else {
            VStack {
                overlayContent
                    .frame(minWidth: 420, idealWidth: 620, maxWidth: 700)
                Spacer()
            }
            .padding(CapsuleSpacing.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var overlayContent: some View {
        switch mutation {
        case .idle:
            EmptyView()
        case .preparing:
            progressModal(
                title: copy("docker.mutation.preparing.title"),
                detail: copy("docker.mutation.preparing.detail")
            )
        case .reviewing(let plan):
            RemoteDockerMutationReviewView(
                model: model,
                host: host,
                plan: plan
            )
        case .executing:
            progressModal(
                title: copy("docker.mutation.executing.title"),
                detail: copy("docker.mutation.executing.detail")
            )
        case .finished(let plan, let outcome):
            RemoteDockerMutationResultView(
                model: model,
                host: host,
                plan: plan,
                outcome: outcome
            )
        case .failed(let failure):
            CapsuleMessageModal(
                symbol: "exclamationmark.triangle",
                title: copy("docker.mutation.failed.title"),
                detail: failure.localizedMessage(locale: locale),
                confirmTitle: copy("common.close"),
                confirmRole: .secondary,
                cancelTitle: nil,
                confirm: {
                    model.dismissRemoteDockerMutation(hostID: host.id)
                },
                cancel: {
                    model.dismissRemoteDockerMutation(hostID: host.id)
                }
            )
        }
    }

    private func progressModal(title: String, detail: String) -> some View {
        CapsuleModal {
            HStack(spacing: CapsuleSpacing.md) {
                ProgressView().controlSize(.small)
                Text(title)
                    .font(CapsuleTypography.pageTitle)
                    .foregroundStyle(theme.palette.primaryText.color)
                Spacer()
            }
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.md) {
                Text(detail)
                    .font(CapsuleTypography.body)
                    .foregroundStyle(theme.palette.secondaryText.color)
                HostMutationBinding(host: host)
            }
        } footer: {
            HStack {
                Text(copy("docker.mutation.cancel.warning"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Spacer()
                Button(copy("common.cancel")) {
                    Task { await model.cancelRemoteDocker() }
                }
                .buttonStyle(.capsuleDanger)
            }
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct RemoteDockerMutationReviewView: View {
    @Bindable var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host
    let plan: RemoteDockerMutationPlan
    @State private var targetIdentity = ""

    var body: some View {
        CapsuleModal {
            HStack(alignment: .top, spacing: CapsuleSpacing.md) {
                Image(systemName: "checklist")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(reviewColor)
                VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                    Text(copy("docker.mutation.review.title"))
                        .font(CapsuleTypography.pageTitle)
                    Text(copy(plan.request.action.copyKey))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
                Spacer()
                StatusPill(
                    text: copy(
                        plan.impact.risk == .elevated
                            ? "docker.mutation.risk.elevated"
                            : "docker.mutation.risk.standard"
                    ),
                    kind: plan.impact.risk == .elevated ? .danger : .info
                )
            }
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                HostMutationBinding(host: host, plan: plan)
                impactMetrics
                impactObjects(
                    title: copy("docker.mutation.review.targets"),
                    values: plan.impact.targets
                )
                impactObjects(
                    title: copy("docker.mutation.review.dependencies"),
                    values: plan.impact.dependencies
                )
                composeImpact
                impactFlags
                SurfacePanel(padding: CapsuleSpacing.sm) {
                    VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
                        Text(copy("docker.mutation.review.recovery"))
                            .font(CapsuleTypography.label)
                        Text(plan.impact.recoveryGuidance)
                            .font(CapsuleTypography.caption)
                            .foregroundStyle(theme.palette.secondaryText.color)
                            .textSelection(.enabled)
                    }
                }
                if let requiredTargetIdentity {
                    CapsuleField(
                        label: copy("docker.mutation.review.targets"),
                        hint: requiredTargetIdentity,
                        error: targetIdentity.isEmpty || canExecute
                            ? nil
                            : copy("docker.mutation.review.confirm")
                    ) {
                        TextField(requiredTargetIdentity, text: $targetIdentity)
                            .font(CapsuleTypography.mono)
                            .accessibilityIdentifier("docker.mutation.review.target-proof")
                    }
                }
            }
        } footer: {
            HStack(spacing: CapsuleSpacing.sm) {
                Button(copy("common.cancel")) {
                    model.dismissRemoteDockerMutation(hostID: host.id)
                }
                .buttonStyle(.capsuleSecondary)
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button(copy("docker.mutation.review.execute")) {
                    CapsulePerformanceDiagnostics.interaction(
                        .remoteDockerExecution
                    )
                    Task {
                        await model.executeRemoteDockerMutation(
                            plan: plan,
                            elevatedConfirmed: plan.impact.risk == .elevated
                        )
                    }
                }
                .buttonStyle(
                    CapsuleButtonStyle(
                        role: plan.impact.risk == .elevated
                            ? .danger
                            : .primary
                    )
                )
                .keyboardShortcut(.defaultAction)
                .disabled(!canExecute)
            }
        }
        .accessibilityIdentifier("docker.mutation.review")
    }

    private var impactMetrics: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 130), spacing: CapsuleSpacing.sm)],
            spacing: CapsuleSpacing.sm
        ) {
            MutationMetric(
                title: copy("docker.mutation.review.affected"),
                value: String(plan.impact.affectedCount)
            )
            MutationMetric(
                title: copy("docker.mutation.review.inUse"),
                value: yesNo(plan.impact.inUse)
            )
            MutationMetric(
                title: copy("docker.mutation.review.reclaimable"),
                value: reclaimableValue
            )
            MutationMetric(
                title: copy("docker.mutation.review.sampled"),
                value: plan.impact.sampledAt.formatted(
                    date: .abbreviated,
                    time: .shortened
                )
            )
        }
    }

    private func impactObjects(
        title: String,
        values: [RemoteDockerMutationImpactObject]
    ) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            Text(title).font(CapsuleTypography.label)
            if values.isEmpty {
                Text(copy("common.none"))
                    .foregroundStyle(theme.palette.secondaryText.color)
            } else {
                ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                    HStack(alignment: .firstTextBaseline) {
                        Text(value.kind.rawValue)
                            .foregroundStyle(theme.palette.secondaryText.color)
                        Text(value.name)
                        Spacer()
                        Text(value.state)
                            .foregroundStyle(theme.palette.secondaryText.color)
                    }
                    .font(CapsuleTypography.mono)
                    .textSelection(.enabled)
                }
            }
        }
    }

    @ViewBuilder
    private var composeImpact: some View {
        if !plan.impact.projects.isEmpty {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                impactLine("docker.mutation.review.projects", plan.impact.projects)
                impactLine("docker.mutation.review.services", plan.impact.services)
                impactLine("docker.mutation.review.containers", plan.impact.containers)
                impactLine("docker.mutation.review.networks", plan.impact.networks)
                impactLine("docker.mutation.review.volumes", plan.impact.volumes)
            }
            .font(CapsuleTypography.mono)
        }
    }

    private var impactFlags: some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                flag("docker.mutation.flag.force", plan.impact.force)
                flag("docker.mutation.flag.removeVolumes", plan.impact.removeVolumes)
                flag("docker.mutation.flag.removeOrphans", plan.impact.removeOrphans)
                flag("docker.mutation.flag.forceRecreate", plan.impact.forceRecreate)
                flag("docker.mutation.flag.irreversible", plan.impact.irreversible)
                flag("docker.mutation.flag.dataLoss", plan.impact.dataLossRisk)
            }
            .font(CapsuleTypography.caption)
        }
    }

    private func impactLine(_ key: String, _ values: [String]) -> some View {
        Text("\(copy(key)): \(values.isEmpty ? copy("common.none") : values.joined(separator: ", "))")
    }

    private func flag(_ key: String, _ value: Bool) -> some View {
        HStack {
            Text(copy(key))
            Spacer()
            Text(yesNo(value))
                .foregroundStyle(
                    value ? theme.palette.danger.color : theme.palette.secondaryText.color
                )
        }
    }

    private var canExecute: Bool {
        ConfirmationPresentationPolicy.targetIdentityMatches(
            required: ConfirmationPresentationPolicy.requiresTargetIdentity(
                irreversible: plan.impact.irreversible,
                dataLossRisk: plan.impact.dataLossRisk
            ),
            expected: requiredTargetIdentity,
            actual: targetIdentity
        )
    }

    private var requiredTargetIdentity: String? {
        ConfirmationPresentationPolicy.targetIdentity(for: plan.impact)
    }

    private var reviewColor: Color {
        plan.impact.risk == .elevated
            ? theme.palette.danger.color
            : theme.palette.accent.color
    }

    private func yesNo(_ value: Bool) -> String {
        copy(value ? "common.yes" : "common.no")
    }

    private var reclaimableValue: String {
        guard let bytes = plan.impact.reclaimableBytes else {
            return copy("common.unknown")
        }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct RemoteDockerMutationResultView: View {
    @Bindable var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host
    let plan: RemoteDockerMutationPlan
    let outcome: RemoteDockerMutationOutcome

    var body: some View {
        CapsuleModal {
            HStack(alignment: .top, spacing: CapsuleSpacing.md) {
                Image(systemName: resultIcon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(resultColor)
                VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                    Text(copy(resultTitleKey))
                        .font(CapsuleTypography.pageTitle)
                    Text(copy(plan.request.action.copyKey))
                        .font(CapsuleTypography.caption)
                        .foregroundStyle(theme.palette.secondaryText.color)
                }
                Spacer()
                StatusPill(text: copy(resultTitleKey), kind: resultKind)
            }
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.lg) {
                Text(resultMessage)
                    .font(CapsuleTypography.body)
                    .foregroundStyle(theme.palette.primaryText.color)
                HostMutationBinding(host: host)
                if let result = outcome.remoteResult {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 130), spacing: CapsuleSpacing.sm)],
                        spacing: CapsuleSpacing.sm
                    ) {
                        MutationMetric(
                            title: copy("docker.mutation.result.exit"),
                            value: String(result.exitStatus)
                        )
                        MutationMetric(
                            title: copy("docker.mutation.result.duration"),
                            value: String(format: "%.1f ms", result.durationMilliseconds)
                        )
                    }
                    output(copy("docker.detail.stdout"), result.standardOutput)
                    output(copy("docker.detail.stderr"), result.standardError)
                }
                if let snapshot = verifiedSnapshot {
                    Text(
                        CapsuleCopy.formatted(
                            "docker.mutation.result.sampled",
                            locale: locale,
                            snapshot.sampledAt.formatted(
                                date: .abbreviated,
                                time: .standard
                            )
                        )
                    )
                    .font(CapsuleTypography.mono)
                }
                if outcome.auditPersistenceFailed {
                    Label(
                        copy("docker.mutation.result.auditWarning"),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.warning.color)
                }
                Text(copy("docker.mutation.result.cancelBoundary"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        } footer: {
            HStack(spacing: CapsuleSpacing.sm) {
                Button(copy("common.close")) {
                    model.dismissRemoteDockerMutation(hostID: host.id)
                }
                .buttonStyle(.capsuleSecondary)
                Spacer()
                Button(copy("docker.refresh")) {
                    model.dismissRemoteDockerMutation(hostID: host.id)
                    Task { await model.refreshRemoteDocker(hostID: host.id) }
                }
                .buttonStyle(.capsulePrimary)
            }
        }
        .accessibilityIdentifier("docker.mutation.result")
    }

    private var resultTitleKey: String {
        switch outcome.verification {
        case .notDispatched: "docker.mutation.result.notDispatched"
        case .verified: "docker.mutation.result.verified"
        case .executedUnconfirmed: "docker.mutation.result.executedUnconfirmed"
        case .outcomeUnknown: "docker.mutation.result.outcomeUnknown"
        }
    }

    private var resultMessage: String {
        switch outcome.verification {
        case .notDispatched(let failure):
            failure.localizedMessage(locale: locale)
        case .verified:
            copy("docker.mutation.result.verified.detail")
        case .executedUnconfirmed(let failure):
            CapsuleCopy.formatted(
                "docker.mutation.result.executedUnconfirmed.detail",
                locale: locale,
                failure.localizedMessage(locale: locale)
            )
        case .outcomeUnknown(let refresh, let failure):
            CapsuleCopy.formatted(
                refresh == nil
                    ? "docker.mutation.result.outcomeUnknown.noRefresh"
                    : "docker.mutation.result.outcomeUnknown.refreshed",
                locale: locale,
                failure.localizedMessage(locale: locale)
            )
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
        case .verified: theme.palette.accent.color
        case .notDispatched: theme.palette.warning.color
        case .executedUnconfirmed, .outcomeUnknown: theme.palette.danger.color
        }
    }

    private var resultKind: CapsuleStatusKind {
        switch outcome.verification {
        case .verified: .healthy
        case .notDispatched: .warning
        case .executedUnconfirmed, .outcomeUnknown: .danger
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

    @ViewBuilder
    private func output(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(title)
                    .font(CapsuleTypography.metadata)
                    .foregroundStyle(theme.palette.secondaryText.color)
                ScrollView([.horizontal, .vertical]) {
                    Text(value)
                        .font(CapsuleTypography.mono)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
            }
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct HostMutationBinding: View {
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    let host: CapsuleCore.Host
    let plan: RemoteDockerMutationPlan?

    init(host: CapsuleCore.Host, plan: RemoteDockerMutationPlan? = nil) {
        self.host = host
        self.plan = plan
    }

    var body: some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text("\(host.name) · \(host.username)@\(host.hostname):\(host.port) · \(host.environment.rawValue)")
                if let plan {
                    Text("\(copy("docker.mutation.review.hostID")) \(plan.request.hostID.uuidString)")
                    Text(
                        CapsuleCopy.formatted(
                            "docker.mutation.review.baseline",
                            locale: locale,
                            plan.request.baselineSampledAt.formatted(
                                date: .abbreviated,
                                time: .standard
                            ),
                            plan.request.capabilityVersion.schemaVersion
                        )
                    )
                }
            }
            .font(CapsuleTypography.mono)
            .foregroundStyle(theme.palette.secondaryText.color)
            .textSelection(.enabled)
        }
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct MutationMetric: View {
    @Environment(\.capsuleTheme) private var theme
    let title: String
    let value: String

    var body: some View {
        SurfacePanel(padding: CapsuleSpacing.sm) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.xxs) {
                Text(title)
                    .font(CapsuleTypography.metadata)
                    .foregroundStyle(theme.palette.secondaryText.color)
                Text(value)
                    .font(CapsuleTypography.mono)
                    .foregroundStyle(theme.palette.primaryText.color)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension RemoteDockerMutationAction {
    var copyKey: String {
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
