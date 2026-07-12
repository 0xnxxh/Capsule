import Foundation

public struct LocalRuntimeImageActionIntent: Equatable, Sendable {
    public let id: UUID
    public let expectedBinding: AppleContainerRuntimeBinding
    public let action: LocalRuntimeImageAction
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        expectedBinding: AppleContainerRuntimeBinding,
        action: LocalRuntimeImageAction,
        timeoutSeconds: Double
    ) throws {
        guard expectedBinding.service.state == .running,
              expectedBinding.surface.supports(action.capability),
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        self.id = id
        self.expectedBinding = expectedBinding
        self.action = action
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct LocalRuntimeImageActionPlan: Equatable, Sendable {
    public let id: UUID
    public let request: LocalRuntimeImageActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview
    public let buildReadiness: LocalRuntimeImageBuildReadiness?
    public let preparedAt: Date
    public let expiresAt: Date
}

public struct LocalRuntimeImageActionConfirmation: Equatable, Sendable {
    public let planID: UUID
    public let request: LocalRuntimeImageActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview
    public let buildReadiness: LocalRuntimeImageBuildReadiness?
    public let previewConfirmed: Bool
    public let elevatedConfirmed: Bool

    public init(
        plan: LocalRuntimeImageActionPlan,
        previewConfirmed: Bool,
        elevatedConfirmed: Bool
    ) {
        planID = plan.id
        request = plan.request
        impact = plan.impact
        preview = plan.preview
        buildReadiness = plan.buildReadiness
        self.previewConfirmed = previewConfirmed
        self.elevatedConfirmed = elevatedConfirmed
    }

    static func validate(
        plan: LocalRuntimeImageActionPlan,
        confirmation: Self,
        now: Date
    ) throws {
        guard now <= plan.expiresAt else {
            throw LocalRuntimeActionFailure.planExpired
        }
        guard confirmation.planID == plan.id,
              confirmation.request == plan.request,
              confirmation.impact == plan.impact,
              confirmation.preview == plan.preview,
              confirmation.buildReadiness == plan.buildReadiness else {
            throw LocalRuntimeActionFailure.confirmationMismatch
        }
        guard confirmation.previewConfirmed,
              plan.impact.risk != .elevated
                || confirmation.elevatedConfirmed else {
            throw LocalRuntimeActionFailure.confirmationRequired
        }
    }
}

public struct LocalRuntimeImageActionOutcome: Equatable, Sendable {
    public let planID: UUID
    public let requestID: UUID
    public let processResult: LocalRuntimeActionProcessSummary?
    public let verification: LocalRuntimeActionVerification
    public let auditPersistenceFailed: Bool
}
