import Foundation

enum RemoteDockerAudit {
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
        case .unsupportedOutput: "unsupported_output"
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
