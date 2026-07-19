import CapsuleCore
import SwiftUI

struct LocalRuntimeActionView: View {
    let model: AppModel
    @Bindable private var state: LocalRuntimeFeatureState
    @Bindable private var streamingState: StreamingPresentationFeatureState
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale

    init(model: AppModel) {
        self.model = model
        self._state = Bindable(model.localRuntimeState)
        self._streamingState = Bindable(model.streamingState)
    }
    @State private var targetIdentity = ""
    @State private var registrySecret = ""

    var body: some View {
        switch state.resourceAction {
        case .idle:
            EmptyView()
        case .preparing:
            CapsuleModal {
                CapsuleSectionHeader(
                    title: copy("runtime.action.preparing.title"),
                    detail: copy("runtime.action.preparing.detail")
                )
            } bodyContent: {
                ProgressView(copy("runtime.action.preparing.progress"))
            } footer: {
                Button(copy("common.cancel")) {
                    Task { await model.cancelLocalRuntimeResources() }
                }
                .buttonStyle(.capsuleDanger)
            }
            .frame(width: 620, height: 260)
            .accessibilityIdentifier("local-runtime-action-preparing")
        case .reviewing(let plan):
            overlay { review(plan) }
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
        return CapsuleModal {
            CapsuleSectionHeader(
                title: copy("runtime.action.review.title"),
                detail: copy(
                    presentation.impact.risk == .elevated
                        ? "runtime.action.review.elevated"
                        : "runtime.action.review.standard"
                )
            )
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                HStack(spacing: CapsuleSpacing.sm) {
                    StatusPill(
                        text: copy(
                            presentation.impact.risk == .elevated
                                ? "runtime.risk.elevated"
                                : "runtime.risk.standard"
                        ),
                        kind: presentation.impact.risk == .elevated ? .danger : .info
                    )
                    StatusPill(
                        text: copy(
                            presentation.impact.irreversible
                                ? "runtime.impact.irreversible"
                                : "runtime.impact.reversible"
                        ),
                        kind: presentation.impact.irreversible ? .danger : .neutral
                    )
                }
                RuntimeFactList(facts: [
                    (copy("runtime.fact.operation"), presentation.operation),
                    (copy("runtime.fact.executable"), presentation.preview.executableURL.path),
                    (copy("runtime.fact.arguments"), presentation.preview.arguments.joined(separator: " ⏎ ")),
                    (copy("runtime.fact.affectedCount"), "\(presentation.impact.affectedCount)"),
                    (copy("runtime.fact.running"), yesNo(presentation.impact.running)),
                    (copy("runtime.fact.inUse"), yesNo(presentation.impact.inUse)),
                    (copy("runtime.fact.force"), yesNo(presentation.impact.force)),
                    (copy("runtime.fact.dataLoss"), yesNo(presentation.impact.dataLossRisk))
                ])
                impactObjects(copy("runtime.fact.targets"), presentation.impact.targets)
                impactObjects(copy("runtime.fact.dependencies"), presentation.impact.dependencies)
                Text(presentation.impact.recoveryGuidance)
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
                if let requiredTargetIdentity = presentation.requiredTargetIdentity {
                    CapsuleField(
                        label: copy("runtime.fact.targets"),
                        hint: requiredTargetIdentity,
                        error: targetIdentity.isEmpty || targetIdentity == requiredTargetIdentity
                            ? nil
                            : copy("runtime.failure.confirmationMismatch")
                    ) {
                        TextField(requiredTargetIdentity, text: $targetIdentity)
                            .font(CapsuleTypography.mono)
                            .accessibilityIdentifier("local-runtime-action-target-proof")
                    }
                }
                if presentation.requiresRegistrySecret {
                    CapsuleField(
                        label: copy("runtime.field.registrySecret"),
                        hint: copy("runtime.field.registrySecret.hint"),
                        error: nil
                    ) {
                        SecureField(copy("runtime.field.registrySecret"), text: $registrySecret)
                            .accessibilityIdentifier("local-runtime-registry-secret")
                    }
                }
            }
        } footer: {
            HStack {
                Button(copy("common.cancel")) {
                    resetConfirmation()
                    model.dismissLocalRuntimeResourceAction()
                }
                .buttonStyle(.capsuleSecondary)
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button(copy("runtime.action.execute")) {
                    execute(plan, presentation: presentation)
                }
                .buttonStyle(
                    presentation.impact.risk == .elevated
                        ? .capsuleDanger
                        : .capsulePrimary
                )
                .disabled(
                    !presentation.targetIdentityMatches(targetIdentity)
                        || (presentation.requiresRegistrySecret && registrySecret.isEmpty)
                )
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("local-runtime-action-execute")
            }
        }
        .frame(
            minWidth: 560,
            idealWidth: 720,
            maxWidth: 720,
            minHeight: 420,
            idealHeight: 680,
            maxHeight: 680
        )
        .accessibilityIdentifier("local-runtime-action-review")
    }

    private func executing(_ plan: AppModel.LocalRuntimeActionPlanState) -> some View {
        CapsuleModal {
            CapsuleSectionHeader(
                title: copy("runtime.action.executing.title"),
                detail: PlanPresentation(plan).operation
            )
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                ProgressView(copy("runtime.action.executing.progress"))
                if let progress = streamingState.localRuntimeActionProgress {
                    SurfacePanel(padding: CapsuleSpacing.sm) {
                        Text(progress.output.isEmpty ? copy("runtime.logs.waiting") : progress.output)
                            .font(CapsuleTypography.mono)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !progress.truncatedStreams.isEmpty {
                        Label(copy("runtime.logs.truncated"), systemImage: "scissors")
                            .foregroundStyle(theme.palette.warning.color)
                    }
                }
                Text(copy("runtime.action.cancelBoundary"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        } footer: {
            Button(copy("runtime.action.cancelCleanup")) {
                Task { await model.cancelLocalRuntimeResources() }
            }
            .buttonStyle(.capsuleDanger)
            .accessibilityIdentifier("local-runtime-action-cancel")
        }
        .frame(width: 680, height: 460)
        .accessibilityIdentifier("local-runtime-action-executing")
    }

    private func finished(
        plan: AppModel.LocalRuntimeActionPlanState,
        outcome: AppModel.LocalRuntimeActionOutcomeState
    ) -> some View {
        let verification = verification(outcome)
        return CapsuleModal {
            CapsuleSectionHeader(
                title: localizedTitle(verification),
                detail: PlanPresentation(plan).operation
            )
        } bodyContent: {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                StatusPill(
                    text: localizedTitle(verification),
                    kind: verification.statusKind
                )
                Text(localizedMessage(verification))
                    .font(CapsuleTypography.body)
                Text(copy("runtime.action.result.boundary"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        } footer: {
            HStack {
                Button(copy("common.close")) {
                    resetConfirmation()
                    model.dismissLocalRuntimeResourceAction()
                }
                .buttonStyle(.capsuleSecondary)
                Spacer()
                Button(copy("runtime.action.refreshTruth")) {
                    resetConfirmation()
                    model.dismissLocalRuntimeResourceAction()
                    Task { await model.refreshLocalRuntime() }
                }
                .buttonStyle(.capsulePrimary)
            }
        }
        .frame(width: 660, height: 390)
        .accessibilityIdentifier("local-runtime-action-result")
    }

    private func failed(
        plan: AppModel.LocalRuntimeActionPlanState?,
        failure: LocalRuntimeActionFailure
    ) -> some View {
        CapsuleModal {
            CapsuleSectionHeader(
                title: copy("runtime.action.failed.title"),
                detail: plan.map { PlanPresentation($0).operation }
            )
        } bodyContent: {
            FailurePanel(
                category: copy("runtime.failure.title"),
                summary: failure.localizedMessage(locale: locale),
                evidence: nil,
                recovery: copy("runtime.failure.recovery"),
                retry: nil
            )
        } footer: {
            Button(copy("common.close")) {
                resetConfirmation()
                model.dismissLocalRuntimeResourceAction()
            }
            .buttonStyle(.capsuleSecondary)
        }
        .frame(width: 660, height: 390)
        .accessibilityIdentifier("local-runtime-action-result")
    }

    private func overlay<Content: View>(
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        CapsuleModalScrim(
            opacity: 0.76,
            identifier: "local-runtime-action-overlay"
        ) {
            content()
        }
    }

    private func execute(
        _ plan: AppModel.LocalRuntimeActionPlanState,
        presentation: PlanPresentation
    ) {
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
            elevatedConfirmed: presentation.impact.risk == .elevated,
            registrySecret: secret
        )
    }

    private func impactObjects(
        _ title: String,
        _ values: [LocalRuntimeActionImpactObject]
    ) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            Text(title).font(CapsuleTypography.label)
            if values.isEmpty {
                Text(copy("common.none"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            } else {
                ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                    Text("\(value.kind.rawValue) · \(value.id) · \(value.state)")
                        .font(CapsuleTypography.mono)
                        .textSelection(.enabled)
                }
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

    private func localizedTitle(_ value: LocalRuntimeActionVerification) -> String {
        copy(value.titleCopyKey)
    }

    private func localizedMessage(_ value: LocalRuntimeActionVerification) -> String {
        switch value {
        case .notDispatched(let failure):
            return failure.localizedMessage(locale: locale)
        case .verified:
            return copy("runtime.action.result.verified.detail")
        case .executedUnconfirmed(_, let failure):
            return CapsuleCopy.formatted(
                "runtime.action.result.executedUnconfirmed.detail",
                locale: locale,
                failure.localizedMessage(locale: locale)
            )
        case .partialApplication(_, let failure):
            return CapsuleCopy.formatted(
                "runtime.action.result.partial.detail",
                locale: locale,
                failure.localizedMessage(locale: locale)
            )
        case .outcomeUnknown(_, let failure):
            return CapsuleCopy.formatted(
                "runtime.action.result.outcomeUnknown.detail",
                locale: locale,
                failure.localizedMessage(locale: locale)
            )
        }
    }

    private func yesNo(_ value: Bool) -> String {
        copy(value ? "runtime.value.yes" : "runtime.value.no")
    }

    private func resetConfirmation() {
        targetIdentity = ""
        registrySecret = ""
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private struct PlanPresentation {
    let operation: String
    let impact: LocalRuntimeActionImpact
    let preview: LocalRuntimeActionCommandPreview
    let requiresRegistrySecret: Bool

    var requiredTargetIdentity: String? {
        ConfirmationPresentationPolicy.targetIdentity(for: impact)
    }

    func targetIdentityMatches(_ value: String) -> Bool {
        ConfirmationPresentationPolicy.targetIdentityMatches(
            required: ConfirmationPresentationPolicy.requiresTargetIdentity(
                irreversible: impact.irreversible,
                dataLossRisk: impact.dataLossRisk
            ),
            expected: requiredTargetIdentity,
            actual: value
        )
    }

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

private extension LocalRuntimeActionVerification {
    var titleCopyKey: String {
        switch self {
        case .notDispatched: "runtime.action.result.notDispatched"
        case .verified: "runtime.action.result.verified"
        case .executedUnconfirmed: "runtime.action.result.executedUnconfirmed"
        case .partialApplication: "runtime.action.result.partial"
        case .outcomeUnknown: "runtime.action.result.outcomeUnknown"
        }
    }

    var statusKind: CapsuleStatusKind {
        switch self {
        case .verified: .healthy
        case .notDispatched: .danger
        case .executedUnconfirmed, .partialApplication, .outcomeUnknown: .warning
        }
    }
}
