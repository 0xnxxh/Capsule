import Foundation

enum RemoteDockerAudit {
    static func prepared(_ plan: RemoteDockerMutationPlan) -> AuditRecord {
        planningRecord(
            kind: .remoteDockerMutationPrepared,
            plan: plan,
            outcome: .success,
            failure: nil
        )
    }

    static func confirmed(_ plan: RemoteDockerMutationPlan) -> AuditRecord {
        planningRecord(
            kind: .remoteDockerMutationConfirmed,
            plan: plan,
            outcome: .success,
            failure: nil
        )
    }

    static func blocked(
        _ plan: RemoteDockerMutationPlan,
        failure: RemoteDockerFailure
    ) -> AuditRecord {
        planningRecord(
            kind: .remoteDockerMutationBlocked,
            plan: plan,
            outcome: .blocked,
            failure: failure
        )
    }

    static func start(_ request: RemoteDockerMutationRequest) -> AuditRecord {
        mutationRecord(
            kind: .remoteDockerMutationStarted,
            request: request,
            outcome: .success,
            failure: nil,
            result: nil,
            verification: nil
        )
    }

    static func terminal(
        _ request: RemoteDockerMutationRequest,
        result: RemoteDockerMutationRemoteResult?,
        verification: RemoteDockerMutationVerification
    ) -> AuditRecord {
        let failure = verification.failure
        let cancelled = failure == .ssh(.operationCancelled)
        let succeeded: Bool
        if case .verified = verification {
            succeeded = true
        } else {
            succeeded = false
        }
        return mutationRecord(
            kind: succeeded
                ? .remoteDockerMutationSucceeded
                : .remoteDockerMutationFailed,
            request: request,
            outcome: succeeded ? .success : (cancelled ? .cancelled : .failure),
            failure: failure,
            result: result,
            verification: verification
        )
    }

    static func start(_ request: RemoteDockerRefreshRequest) -> AuditRecord {
        record(
            kind: .remoteDockerReadStarted,
            request: request,
            outcome: .success,
            failure: nil,
            capability: nil
        )
    }

    static func terminal(
        _ request: RemoteDockerRefreshRequest,
        state: RemoteDockerRuntimeState,
        terminalFailure: RemoteDockerFailure?
    ) -> AuditRecord {
        if let terminalFailure {
            return record(
                kind: .remoteDockerReadFailed,
                request: request,
                outcome: terminalFailure == .ssh(.operationCancelled)
                    ? .cancelled
                    : .failure,
                failure: terminalFailure,
                capability: nil
            )
        }
        guard case .success(let snapshot, _) = state else {
            return record(
                kind: .remoteDockerReadFailed,
                request: request,
                outcome: .failure,
                failure: .requestMismatch,
                capability: nil
            )
        }
        return record(
            kind: .remoteDockerReadSucceeded,
            request: request,
            outcome: .success,
            failure: nil,
            capability: snapshot.capabilityVersion
        )
    }

    static func start(_ request: RemoteDockerReadRequest) -> AuditRecord {
        record(
            kind: .remoteDockerReadStarted,
            request: request,
            outcome: .success,
            failure: nil
        )
    }

    static func terminal(
        _ request: RemoteDockerReadRequest,
        _ terminal: RemoteDockerReadTerminalOutcome
    ) -> AuditRecord {
        switch terminal {
        case .succeeded:
            record(
                kind: .remoteDockerReadSucceeded,
                request: request,
                outcome: .success,
                failure: nil
            )
        case .failed(let failure):
            record(
                kind: .remoteDockerReadFailed,
                request: request,
                outcome: failure == .ssh(.operationCancelled)
                    ? .cancelled
                    : .failure,
                failure: failure
            )
        }
    }

    private static func record(
        kind: AuditKind,
        request: RemoteDockerReadRequest,
        outcome: AuditOutcome,
        failure: RemoteDockerFailure?
    ) -> AuditRecord {
        var details = [
            "requestID": request.id.uuidString,
            "operation": request.operation.auditLabel,
            "sampledAt": ISO8601DateFormatter().string(from: request.sampledAt),
            "capabilitySchemaVersion": String(
                request.capabilityVersion.schemaVersion
            )
        ]
        if let failure { details["failureCode"] = failure.code }
        return AuditRecord(
            kind: kind,
            hostID: request.hostID,
            outcome: outcome,
            summary: "Remote Docker read \(outcome.rawValue)",
            details: details
        )
    }

    private static func record(
        kind: AuditKind,
        request: RemoteDockerRefreshRequest,
        outcome: AuditOutcome,
        failure: RemoteDockerFailure?,
        capability: RemoteDockerCapabilityVersion?
    ) -> AuditRecord {
        var details = [
            "requestID": request.id.uuidString,
            "timeoutSeconds": String(request.timeoutSeconds),
            "sampledAt": ISO8601DateFormatter().string(from: request.sampledAt)
        ]
        if let failure { details["failureCode"] = failure.code }
        if let capability {
            details["engineVersion"] = capability.engine?.displayValue
            details["composeVersion"] = capability.compose?.displayValue
        }
        return AuditRecord(
            kind: kind,
            hostID: request.host.id,
            outcome: outcome,
            summary: "Remote Docker read \(outcome.rawValue)",
            details: details.compactMapValues { $0 }
        )
    }

    private static func mutationRecord(
        kind: AuditKind,
        request: RemoteDockerMutationRequest,
        outcome: AuditOutcome,
        failure: RemoteDockerFailure?,
        result: RemoteDockerMutationRemoteResult?,
        verification: RemoteDockerMutationVerification?
    ) -> AuditRecord {
        var details = [
            "requestID": request.id.uuidString,
            "action": request.action.auditLabel,
            "baselineSampledAt": ISO8601DateFormatter().string(
                from: request.baselineSampledAt
            ),
            "capabilitySchemaVersion": String(
                request.capabilityVersion.schemaVersion
            )
        ]
        if let failure { details["failureCode"] = failure.code }
        if let result {
            details["exitStatus"] = String(result.exitStatus)
            details["durationMilliseconds"] = String(
                Int(result.durationMilliseconds.rounded())
            )
        }
        if let verification {
            details["verification"] = verification.auditLabel
        }
        return AuditRecord(
            kind: kind,
            hostID: request.hostID,
            outcome: outcome,
            summary: "Remote Docker mutation \(outcome.rawValue)",
            details: details
        )
    }

    private static func planningRecord(
        kind: AuditKind,
        plan: RemoteDockerMutationPlan,
        outcome: AuditOutcome,
        failure: RemoteDockerFailure?
    ) -> AuditRecord {
        let impact = plan.impact
        var details = [
            "planID": plan.id.uuidString,
            "requestID": plan.request.id.uuidString,
            "action": plan.request.action.auditLabel,
            "baselineSampledAt": ISO8601DateFormatter().string(
                from: plan.request.baselineSampledAt
            ),
            "capabilitySchemaVersion": String(
                plan.request.capabilityVersion.schemaVersion
            ),
            "risk": impact.risk.rawValue,
            "targetCount": String(impact.targets.count),
            "dependencyCount": String(impact.dependencies.count),
            "force": String(impact.force),
            "removeVolumes": String(impact.removeVolumes),
            "removeOrphans": String(impact.removeOrphans),
            "forceRecreate": String(impact.forceRecreate),
            "dataLossRisk": String(impact.dataLossRisk)
        ]
        if let failure { details["failureCode"] = failure.code }
        return AuditRecord(
            kind: kind,
            hostID: plan.request.hostID,
            outcome: outcome,
            summary: "Remote Docker mutation plan \(outcome.rawValue)",
            details: details
        )
    }
}

private extension RemoteDockerMutationAction {
    var auditLabel: String {
        switch self {
        case .containerStart: "container_start"
        case .containerStop: "container_stop"
        case .containerRestart: "container_restart"
        case .containerKill: "container_kill"
        case .containerRemove: "container_remove"
        case .containerExec: "container_exec"
        case .imagePull: "image_pull"
        case .imageTag: "image_tag"
        case .imageRemove: "image_remove"
        case .imagePrune: "image_prune"
        case .composePull: "compose_pull"
        case .composeUp: "compose_up"
        case .composeDown: "compose_down"
        case .composeStart: "compose_start"
        case .composeStop: "compose_stop"
        case .composeRestart: "compose_restart"
        case .composeLogs: "compose_logs"
        }
    }
}

private extension RemoteDockerMutationVerification {
    var auditLabel: String {
        switch self {
        case .notDispatched: "not_dispatched"
        case .verified: "verified"
        case .executedUnconfirmed: "executed_unconfirmed"
        case .outcomeUnknown: "outcome_unknown"
        }
    }

    var failure: RemoteDockerFailure? {
        switch self {
        case .notDispatched(let failure),
             .executedUnconfirmed(let failure):
            failure
        case .outcomeUnknown(_, let failure):
            failure
        case .verified:
            nil
        }
    }
}

private extension RemoteDockerReadOperation {
    var auditLabel: String {
        switch self {
        case .dockerClientVersion: "docker_client_version"
        case .dockerServerVersion: "docker_server_version"
        case .composeVersion: "compose_version"
        case .capabilityProbe: "capability_probe"
        case .listImages: "list_images"
        case .listContainers: "list_containers"
        case .listStats: "list_stats"
        case .listComposeProjects: "list_compose_projects"
        case .composeContainers: "compose_containers"
        case .containerLogs: "container_logs"
        case .containerInspect: "container_inspect"
        case .containerPorts: "container_ports"
        case .composeConfig: "compose_config"
        }
    }
}

extension RemoteDockerFailure {
    var code: String {
        switch self {
        case .invalidRequest: "invalid_request"
        case .hostMismatch: "host_mismatch"
        case .requestMismatch: "request_mismatch"
        case .requestStale: "request_stale"
        case .binaryMissing: "binary_missing"
        case .daemonUnavailable: "daemon_unavailable"
        case .permissionDenied: "permission_denied"
        case .composeUnavailable: "compose_unavailable"
        case .unsupportedVersion: "unsupported_version"
        case .unsupportedCapability(let capability):
            "unsupported_capability_\(capability.rawValue)"
        case .unsupportedOutput: "unsupported_output"
        case .postActionVerificationFailed:
            "post_action_verification_failed"
        case .impactUnavailable: "impact_unavailable"
        case .confirmationRequired: "confirmation_required"
        case .confirmationMismatch: "confirmation_mismatch"
        case .stateDrift: "state_drift"
        case .parserFailure(let parser): "parser_failure_\(parser.rawValue)"
        case .ssh(let error): error.remoteDockerCode
        }
    }
}

private extension CapsuleError {
    var remoteDockerCode: String {
        switch self {
        case .operationTimedOut: "operation_timed_out"
        case .operationCancelled: "operation_cancelled"
        case .authenticationFailed: "authentication_failed"
        case .trustRequired: "trust_required"
        case .hostKeyChanged: "host_key_changed"
        case .credentialPassphraseRequired: "credential_passphrase_required"
        case .vaultLocked: "vault_locked"
        default: "ssh_failure"
        }
    }
}

private extension RemoteDockerSemanticVersion {
    var displayValue: String {
        "\(major).\(minor).\(patch)" + (suffix.map { "-\($0)" } ?? "")
    }
}
