import Foundation

public enum RuntimeUpdateAudit {
    public static func prepared(_ plan: RuntimeUpdatePlan) -> AuditRecord {
        AuditRecord(
            kind: .runtimeUpdatePrepared,
            occurredAt: plan.preparedAt,
            outcome: .success,
            summary: "Runtime update plan prepared",
            details: planDetails(plan)
        )
    }

    public static func confirmed(_ plan: RuntimeUpdatePlan, at date: Date) -> AuditRecord {
        AuditRecord(
            kind: .runtimeUpdateConfirmed,
            occurredAt: date,
            outcome: .success,
            summary: "Runtime update plan confirmed",
            details: planDetails(plan)
        )
    }

    public static func blocked(
        _ plan: RuntimeUpdatePlan,
        failure: RuntimeUpdateFailure,
        at date: Date
    ) -> AuditRecord {
        AuditRecord(
            kind: .runtimeUpdateBlocked,
            occurredAt: date,
            outcome: .blocked,
            summary: "Runtime update blocked",
            details: planDetails(plan).merging(["failure": failure.auditCode]) { _, new in new }
        )
    }

    public static func outcome(_ outcome: RuntimeUpdateOutcome, at date: Date) -> AuditRecord {
        let projection = outcome.verification.auditProjection
        return AuditRecord(
            kind: projection.kind,
            occurredAt: date,
            outcome: projection.outcome,
            summary: projection.summary,
            details: [
                "planID": outcome.planID.uuidString,
                "installerPresented": String(outcome.handoff != nil),
                "result": projection.result
            ]
        )
    }

    private static func planDetails(_ plan: RuntimeUpdatePlan) -> [String: String] {
        [
            "planID": plan.id.uuidString,
            "requestID": plan.request.id.uuidString,
            "operation": plan.request.operation.rawValue,
            "targetVersion": plan.request.release.version.description,
            "releaseID": String(plan.request.release.id),
            "assetID": String(plan.request.release.asset.id),
            "serviceInterruptionRequired": String(plan.impact.serviceInterruptionRequired),
            "runningContainerCount": String(plan.impact.runningContainerCount)
        ]
    }
}

private extension RuntimeUpdateVerification {
    var auditProjection: (
        kind: AuditKind,
        outcome: AuditOutcome,
        summary: String,
        result: String
    ) {
        switch self {
        case .notDispatched(.cancelled):
            (.runtimeUpdateCancelled, .cancelled, "Runtime update cancelled", "notDispatched")
        case .notDispatched:
            (.runtimeUpdateBlocked, .blocked, "Runtime update not dispatched", "notDispatched")
        case .verified:
            (.runtimeUpdateVerified, .success, "Runtime update verified", "verified")
        case .executedUnconfirmed:
            (.runtimeUpdateOutcomeUnknown, .failure, "Runtime update unconfirmed", "executedUnconfirmed")
        case .partialUpdate:
            (.runtimeUpdatePartial, .failure, "Runtime update partially observed", "partialUpdate")
        case .outcomeUnknown:
            (.runtimeUpdateOutcomeUnknown, .failure, "Runtime update outcome unknown", "outcomeUnknown")
        }
    }
}

private extension RuntimeUpdateFailure {
    var auditCode: String { String(describing: self) }
}
