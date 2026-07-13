import CapsuleCore
import SwiftUI

struct LocalRuntimeUpdateOverlay: View {
    @ObservedObject var model: AppModel
    @Environment(\.capsuleTheme) private var theme
    @Environment(\.locale) private var locale
    @State private var previewConfirmed = false
    @State private var interruptionConfirmed = false
    @State private var administratorAcknowledged = false

    var body: some View {
        switch model.localRuntimeUpdate {
        case .idle:
            EmptyView()
        case .preparing:
            overlay {
                modal(
                    title: copy("runtime.update.preparing.title"),
                    detail: copy("runtime.update.preparing.detail")
                ) {
                    ProgressView(copy("runtime.update.preparing.progress"))
                } footer: {
                    Button(copy("common.cancel")) {
                        Task { await model.cancelLocalRuntimeOperation() }
                    }
                    .buttonStyle(.capsuleDanger)
                }
            }
        case .reviewing(let plan):
            overlay { review(plan) }
        case .executing:
            overlay {
                modal(
                    title: copy("runtime.update.executing.title"),
                    detail: copy("runtime.update.executing.detail")
                ) {
                    ProgressView(copy("runtime.update.executing.progress"))
                } footer: {
                    Button(copy("common.cancel")) {
                        Task { await model.cancelLocalRuntimeOperation() }
                    }
                    .buttonStyle(.capsuleDanger)
                }
            }
        case .finished(let plan, let outcome):
            overlay { outcomeView(plan: plan, outcome: outcome) }
        case .failed(let plan, let failure):
            overlay { failureView(plan: plan, failure: failure) }
        }
    }

    private func review(_ plan: RuntimeUpdatePlan) -> some View {
        modal(
            title: copy("runtime.update.review.title"),
            detail: copy("runtime.update.review.detail")
        ) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                StatusPill(text: copy("runtime.risk.elevated"), kind: .warning)
                facts([
                    (copy("runtime.fact.operation"), plan.request.operation.rawValue.capitalized),
                    (copy("runtime.update.current"), currentVersion(plan)),
                    (copy("runtime.update.target"), plan.releaseSource.version.description),
                    (copy("runtime.update.source"), "apple/container #\(plan.releaseSource.id)"),
                    (copy("runtime.update.asset"), plan.releaseSource.asset.name),
                    ("SHA-256", plan.releaseSource.asset.sha256),
                    (copy("runtime.update.runningCount"), "\(plan.impact.runningContainerCount)"),
                    (copy("runtime.update.expires"), plan.expiresAt.formatted(date: .abbreviated, time: .standard))
                ])
                CapsuleToggle(
                    isOn: $previewConfirmed,
                    label: copy("runtime.update.confirm.preview"),
                    detail: copy("runtime.update.confirm.preview.detail")
                )
                CapsuleToggle(
                    isOn: $interruptionConfirmed,
                    label: copy("runtime.update.confirm.interruption"),
                    detail: copy("runtime.update.confirm.interruption.detail")
                )
                CapsuleToggle(
                    isOn: $administratorAcknowledged,
                    label: copy("runtime.update.confirm.admin"),
                    detail: copy("runtime.update.confirm.admin.detail")
                )
            }
        } footer: {
            HStack {
                Button(copy("common.cancel")) {
                    reset()
                    model.dismissLocalRuntimeUpdate()
                }
                .buttonStyle(.capsuleSecondary)
                Spacer()
                Button(copy("runtime.update.execute")) {
                    model.startLocalRuntimeExecution(
                        plan: plan,
                        previewConfirmed: previewConfirmed,
                        interruptionConfirmed: interruptionConfirmed,
                        administratorAuthorizationAcknowledged: administratorAcknowledged
                    )
                }
                .buttonStyle(.capsuleDanger)
                .disabled(!allAcknowledged)
            }
        }
        .accessibilityIdentifier("local-runtime-update-review")
    }

    private func outcomeView(
        plan: RuntimeUpdatePlan,
        outcome: RuntimeUpdateOutcome
    ) -> some View {
        modal(
            title: copy(outcome.verification.titleCopyKey),
            detail: plan.releaseSource.version.description
        ) {
            VStack(alignment: .leading, spacing: CapsuleSpacing.sm) {
                StatusPill(
                    text: copy(outcome.verification.titleCopyKey),
                    kind: outcome.verification.statusKind
                )
                Text(outcomeMessage(outcome.verification))
                Text(copy("runtime.update.result.boundary"))
                    .font(CapsuleTypography.caption)
                    .foregroundStyle(theme.palette.secondaryText.color)
            }
        } footer: {
            HStack {
                Button(copy("common.close")) { model.dismissLocalRuntimeUpdate() }
                    .buttonStyle(.capsuleSecondary)
                Spacer()
                Button(copy("runtime.action.refreshTruth")) {
                    model.dismissLocalRuntimeUpdate()
                    Task { await model.refreshLocalRuntime() }
                }
                .buttonStyle(.capsulePrimary)
            }
        }
        .accessibilityIdentifier("local-runtime-update-result")
    }

    private func failureView(
        plan: RuntimeUpdatePlan?,
        failure: AppModel.LocalRuntimeUpdateFailure
    ) -> some View {
        modal(
            title: copy("runtime.update.failed.title"),
            detail: plan?.releaseSource.version.description
        ) {
            FailurePanel(
                category: copy("runtime.failure.title"),
                summary: failureMessage(failure),
                evidence: nil,
                recovery: copy("runtime.update.failed.recovery"),
                retry: nil
            )
        } footer: {
            HStack {
                Button(copy("common.close")) { model.dismissLocalRuntimeUpdate() }
                    .buttonStyle(.capsuleSecondary)
                Spacer()
                Button(copy("runtime.update.prepareAgain")) {
                    reset()
                    model.startLocalRuntimePreparation()
                }
                .buttonStyle(.capsulePrimary)
            }
        }
        .accessibilityIdentifier("local-runtime-update-result")
    }

    private func modal<Content: View, Footer: View>(
        title: String,
        detail: String?,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) -> some View {
        CapsuleModal {
            CapsuleSectionHeader(title: title, detail: detail)
        } bodyContent: {
            content()
        } footer: {
            footer()
        }
        .frame(width: 720, height: 620)
    }

    private func overlay<Content: View>(
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        CapsuleModalScrim(
            opacity: 0.76,
            identifier: "local-runtime-update-overlay"
        ) {
            content()
        }
    }

    private func facts(_ facts: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: CapsuleSpacing.xs) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                RuntimeFactRow(title: fact.0, value: fact.1)
            }
        }
    }

    private func currentVersion(_ plan: RuntimeUpdatePlan) -> String {
        switch plan.request.environment.discovery.versionState {
        case .installed(let info): info.version.description
        case .notInstalled: copy("runtime.value.notInstalled")
        default: copy("common.unknown")
        }
    }

    private func outcomeMessage(_ verification: RuntimeUpdateVerification) -> String {
        switch verification {
        case .notDispatched(let failure): failure.localRuntimeMessage
        case .verified: copy("runtime.update.result.verified.detail")
        case .executedUnconfirmed(_, let failure):
            CapsuleCopy.formatted(
                "runtime.update.result.unconfirmed.detail",
                locale: locale,
                failure.localRuntimeMessage
            )
        case .partialUpdate:
            copy("runtime.update.result.partial.detail")
        case .outcomeUnknown(let failure):
            CapsuleCopy.formatted(
                "runtime.update.result.unknown.detail",
                locale: locale,
                failure.localRuntimeMessage
            )
        }
    }

    private func failureMessage(_ failure: AppModel.LocalRuntimeUpdateFailure) -> String {
        switch failure {
        case .runtime(let value): value.localRuntimeMessage
        case .auditPersistence: copy("runtime.failure.auditPersistence")
        case .unexpected: copy("runtime.update.failure.unexpected")
        }
    }

    private var allAcknowledged: Bool {
        previewConfirmed && interruptionConfirmed && administratorAcknowledged
    }

    private func reset() {
        previewConfirmed = false
        interruptionConfirmed = false
        administratorAcknowledged = false
    }

    private func copy(_ key: String) -> String {
        CapsuleCopy.localized(key, locale: locale)
    }
}

private extension RuntimeUpdateVerification {
    var titleCopyKey: String {
        switch self {
        case .notDispatched: "runtime.action.result.notDispatched"
        case .verified: "runtime.update.result.verified"
        case .executedUnconfirmed: "runtime.update.result.unconfirmed"
        case .partialUpdate: "runtime.update.result.partial"
        case .outcomeUnknown: "runtime.update.result.unknown"
        }
    }

    var statusKind: CapsuleStatusKind {
        switch self {
        case .verified: .healthy
        case .notDispatched: .danger
        case .executedUnconfirmed, .partialUpdate, .outcomeUnknown: .warning
        }
    }
}
