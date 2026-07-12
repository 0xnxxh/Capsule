import Foundation

enum LocalRuntimeActionAudit {
    static func prepared(_ plan: LocalRuntimeActionPlan) -> AuditRecord {
        planning(
            kind: .localRuntimeMutationPrepared,
            plan: plan,
            outcome: .success,
            failure: nil
        )
    }

    static func confirmed(_ plan: LocalRuntimeActionPlan) -> AuditRecord {
        planning(
            kind: .localRuntimeMutationConfirmed,
            plan: plan,
            outcome: .success,
            failure: nil
        )
    }

    static func blocked(
        _ plan: LocalRuntimeActionPlan,
        failure: LocalRuntimeActionFailure
    ) -> AuditRecord {
        planning(
            kind: .localRuntimeMutationBlocked,
            plan: plan,
            outcome: .blocked,
            failure: failure
        )
    }

    static func started(_ plan: LocalRuntimeActionPlan) -> AuditRecord {
        execution(
            kind: .localRuntimeMutationStarted,
            plan: plan,
            outcome: .success,
            verification: nil,
            result: nil
        )
    }

    static func terminal(
        _ outcome: LocalRuntimeActionOutcome,
        plan: LocalRuntimeActionPlan
    ) -> AuditRecord {
        let success: Bool
        if case .verified = outcome.verification {
            success = true
        } else {
            success = false
        }
        return execution(
            kind: success
                ? .localRuntimeMutationSucceeded
                : .localRuntimeMutationFailed,
            plan: plan,
            outcome: success ? .success : outcome.verification.auditOutcome,
            verification: outcome.verification,
            result: outcome.processResult
        )
    }

    private static func planning(
        kind: AuditKind,
        plan: LocalRuntimeActionPlan,
        outcome: AuditOutcome,
        failure: LocalRuntimeActionFailure?
    ) -> AuditRecord {
        var details = baseDetails(plan)
        details["affectedCount"] = String(plan.impact.affectedCount)
        details["force"] = String(plan.impact.force)
        details["dataLossRisk"] = String(plan.impact.dataLossRisk)
        details["risk"] = plan.impact.risk.rawValue
        details["targetIDs"] = plan.impact.targets.map(\.id).joined(separator: ",")
        if let failure { details["failureCode"] = failure.auditCode }
        return AuditRecord(
            kind: kind,
            outcome: outcome,
            summary: "Local runtime mutation \(outcome.rawValue)",
            details: details
        )
    }

    private static func execution(
        kind: AuditKind,
        plan: LocalRuntimeActionPlan,
        outcome: AuditOutcome,
        verification: LocalRuntimeActionVerification?,
        result: LocalProcessResult?
    ) -> AuditRecord {
        var details = baseDetails(plan)
        if let verification {
            details["verification"] = verification.auditLabel
            if let failure = verification.failure {
                details["failureCode"] = failure.auditCode
            }
        }
        if let result {
            details["terminationReason"] = result.terminationReason.rawValue
            details["exitStatus"] = String(result.terminationStatus)
            details["durationMilliseconds"] = String(
                Int(result.durationMilliseconds.rounded())
            )
        }
        return AuditRecord(
            kind: kind,
            outcome: outcome,
            summary: "Local runtime mutation \(outcome.rawValue)",
            details: details
        )
    }

    private static func baseDetails(
        _ plan: LocalRuntimeActionPlan
    ) -> [String: String] {
        [
            "planID": plan.id.uuidString,
            "requestID": plan.request.id.uuidString,
            "action": plan.request.action.auditLabel,
            "baselineSampledAt": ISO8601DateFormatter().string(
                from: plan.request.baselineSampledAt
            ),
            "cliVersion": plan.request.binding.surface.version.version.description,
            "capabilitySchemaVersion": String(
                plan.request.binding.surface.schemaVersion
            )
        ]
    }
}

extension LocalRuntimeActionVerification {
    var auditLabel: String {
        switch self {
        case .notDispatched: "notDispatched"
        case .verified: "verified"
        case .executedUnconfirmed: "executedUnconfirmed"
        case .partialApplication: "partialApplication"
        case .outcomeUnknown: "outcomeUnknown"
        }
    }

    var auditOutcome: AuditOutcome {
        switch self {
        case .notDispatched(.localProcess(.cancelled)):
            .cancelled
        case .notDispatched:
            .blocked
        case .verified:
            .success
        case .executedUnconfirmed, .partialApplication, .outcomeUnknown:
            .failure
        }
    }

    var failure: LocalRuntimeActionFailure? {
        switch self {
        case .notDispatched(let failure),
             .executedUnconfirmed(_, let failure),
             .partialApplication(_, let failure),
             .outcomeUnknown(_, let failure): failure
        case .verified: nil
        }
    }
}

extension LocalRuntimeActionFailure {
    var auditCode: String {
        switch self {
        case .invalidRequest: "invalid_request"
        case .requestStale: "request_stale"
        case .unsupportedCapability: "unsupported_capability"
        case .serviceUnavailable: "service_unavailable"
        case .truthUnavailable: "truth_unavailable"
        case .impactUnavailable: "impact_unavailable"
        case .resourceInUse: "resource_in_use"
        case .protectedResource: "protected_resource"
        case .confirmationMismatch: "confirmation_mismatch"
        case .confirmationRequired: "confirmation_required"
        case .planExpired: "plan_expired"
        case .stateDrift: "state_drift"
        case .auditPersistenceFailed: "audit_persistence_failed"
        case .requestMismatch: "request_mismatch"
        case .postActionVerificationFailed: "post_action_verification_failed"
        case .commandFailed: "command_failed"
        case .registryNotAuthorized: "registry_not_authorized"
        case .unsafeBuildContext: "unsafe_build_context"
        case .buildReadinessUnavailable: "build_readiness_unavailable"
        case .fixtureNotAuthorized: "fixture_not_authorized"
        case .serviceStartReadinessUnavailable: "service_start_readiness_unavailable"
        case .localProcess(.cancelled): "cancelled"
        case .localProcess(.timedOut): "timed_out"
        case .localProcess: "local_process_failed"
        }
    }
}
