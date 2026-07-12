import Foundation

public extension LocalRuntimeHistoryEntry {
    static func container(
        plan: LocalRuntimeActionPlan,
        outcome: LocalRuntimeActionOutcome,
        occurredAt: Date = Date()
    ) throws -> Self {
        try requireMatching(
            planID: plan.id,
            requestID: plan.request.id,
            outcomePlanID: outcome.planID,
            outcomeRequestID: outcome.requestID
        )
        let projection: (LocalRuntimeHistoryAction, String) = switch plan.request.action {
        case .containerRun(let options): (.containerRun, options.id.rawValue)
        case .containerStart(let identity): (.containerStart, identity.id.rawValue)
        case .containerStop(let identity, _): (.containerStop, identity.id.rawValue)
        case .containerKill(let identity): (.containerKill, identity.id.rawValue)
        case .containerDelete(let identity, _): (.containerDelete, identity.id.rawValue)
        }
        return try make(
            action: projection.0,
            targetKind: .container,
            targetValue: projection.1,
            verification: outcome.verification,
            occurredAt: occurredAt
        )
    }

    static func image(
        plan: LocalRuntimeImageActionPlan,
        outcome: LocalRuntimeImageActionOutcome,
        occurredAt: Date = Date()
    ) throws -> Self {
        try requireMatching(
            planID: plan.id,
            requestID: plan.request.id,
            outcomePlanID: outcome.planID,
            outcomeRequestID: outcome.requestID
        )
        let projection: (LocalRuntimeHistoryAction, String) = switch plan.request.action {
        case .pull(let reference, _, _): (.imagePull, reference.rawValue)
        case .build(_, let tag, _, _): (.imageBuild, tag.rawValue)
        case .tag(_, let target): (.imageTag, target.rawValue)
        case .push(let identity, _): (.imagePush, identity.reference.rawValue)
        case .delete(let identity, _): (.imageDelete, identity.reference.rawValue)
        case .prune: (.imagePrune, "unused-images")
        }
        return try make(
            action: projection.0,
            targetKind: .image,
            targetValue: projection.1,
            verification: outcome.verification,
            occurredAt: occurredAt
        )
    }

    static func system(
        plan: LocalRuntimeSystemActionPlan,
        outcome: LocalRuntimeSystemActionOutcome,
        occurredAt: Date = Date()
    ) throws -> Self {
        try requireMatching(
            planID: plan.id,
            requestID: plan.request.id,
            outcomePlanID: outcome.planID,
            outcomeRequestID: outcome.requestID
        )
        let action: LocalRuntimeHistoryAction = switch plan.request.action {
        case .start: .systemStart
        case .stop: .systemStop
        }
        return try make(
            action: action,
            targetKind: .service,
            targetValue: "apple-container-service",
            verification: outcome.verification,
            occurredAt: occurredAt
        )
    }

    static func resource(
        plan: LocalResourceActionPlan,
        outcome: LocalResourceActionOutcome,
        occurredAt: Date = Date()
    ) throws -> Self {
        try requireMatching(
            planID: plan.id,
            requestID: plan.request.id,
            outcomePlanID: outcome.planID,
            outcomeRequestID: outcome.requestID
        )
        let projection: (LocalRuntimeHistoryAction, LocalRuntimeHistoryTargetKind, String)
        projection = switch plan.request.action {
        case .volumeCreate(let options): (.volumeCreate, .volume, options.id.rawValue)
        case .volumeDelete(let identity): (.volumeDelete, .volume, identity.id.rawValue)
        case .volumePrune:
            (.volumePrune, .volume, "unused-volumes:\(plan.impact.affectedCount)")
        case .networkCreate(let options): (.networkCreate, .network, options.id.rawValue)
        case .networkDelete(let identity): (.networkDelete, .network, identity.id.rawValue)
        case .networkPrune:
            (.networkPrune, .network, "unused-networks:\(plan.impact.affectedCount)")
        }
        return try make(
            action: projection.0,
            targetKind: projection.1,
            targetValue: projection.2,
            verification: outcome.verification,
            occurredAt: occurredAt
        )
    }

    static func registry(
        plan: LocalRegistryActionPlan,
        outcome: LocalRegistryActionOutcome,
        occurredAt: Date = Date()
    ) throws -> Self {
        try requireMatching(
            planID: plan.id,
            requestID: plan.request.id,
            outcomePlanID: outcome.planID,
            outcomeRequestID: outcome.requestID
        )
        let projection: (LocalRuntimeHistoryAction, String) = switch plan.request.action {
        case .login(let options): (.registryLogin, options.endpoint.rawValue)
        case .logout(let identity): (.registryLogout, identity.endpoint.rawValue)
        }
        return try make(
            action: projection.0,
            targetKind: .registry,
            targetValue: projection.1,
            verification: outcome.verification,
            occurredAt: occurredAt
        )
    }

    private static func make(
        action: LocalRuntimeHistoryAction,
        targetKind: LocalRuntimeHistoryTargetKind,
        targetValue: String,
        verification: LocalRuntimeActionVerification,
        occurredAt: Date
    ) throws -> Self {
        try Self(
            action: action,
            target: .init(kind: targetKind, value: targetValue),
            occurredAt: occurredAt,
            outcome: verification.historyOutcome
        )
    }

    private static func requireMatching(
        planID: UUID,
        requestID: UUID,
        outcomePlanID: UUID,
        outcomeRequestID: UUID
    ) throws {
        guard outcomePlanID == planID, outcomeRequestID == requestID else {
            throw LocalRuntimeActionFailure.requestMismatch
        }
    }
}

private extension LocalRuntimeActionVerification {
    var historyOutcome: LocalRuntimeHistoryOutcome {
        switch self {
        case .notDispatched: .notDispatched
        case .verified: .verified
        case .executedUnconfirmed: .executedUnconfirmed
        case .partialApplication: .partialApplication
        case .outcomeUnknown: .outcomeUnknown
        }
    }
}
