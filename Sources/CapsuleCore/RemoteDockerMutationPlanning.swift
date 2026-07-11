import Foundation

extension RemoteDockerCoordinator {
    public func prepare(
        intent: RemoteDockerMutationIntent,
        sampledAt: Date = Date(),
        unsavedPassphrase: Data? = nil
    ) async throws -> RemoteDockerMutationPlan {
        guard activeRequestIDs.insert(intent.id).inserted else {
            throw RemoteDockerFailure.invalidRequest
        }
        activeCapabilities[intent.id] = .undetected
        defer { finish(intent.id) }

        let context = try await loadContext(
            host: intent.host,
            unsavedPassphrase: unsavedPassphrase
        )
        let snapshot = try await sampleTruth(
            id: intent.id,
            host: intent.host,
            sampledAt: sampledAt,
            timeoutSeconds: intent.timeoutSeconds,
            context: context,
            unsavedPassphrase: unsavedPassphrase
        )
        states[intent.host.id] = .success(
            snapshot,
            lastAttemptedAt: sampledAt
        )
        let request = try rebind(intent: intent, to: snapshot)
        let impact = try await impact(
            request: request,
            snapshot: snapshot,
            context: context,
            unsavedPassphrase: unsavedPassphrase
        )
        let plan = RemoteDockerMutationPlan(request: request, impact: impact)
        try await store.appendAudit(RemoteDockerAudit.prepared(plan))
        return plan
    }

    public func mutate(
        plan: RemoteDockerMutationPlan,
        confirmation: RemoteDockerMutationConfirmation,
        revalidationSampledAt: Date = Date(),
        verificationSampledAt: Date = Date(),
        unsavedPassphrase: Data? = nil
    ) async throws -> RemoteDockerMutationOutcome {
        do {
            try RemoteDockerMutationConfirmation.validate(
                plan: plan,
                confirmation: confirmation
            )
        } catch let failure as RemoteDockerFailure {
            try await store.appendAudit(
                RemoteDockerAudit.blocked(plan, failure: failure)
            )
            throw failure
        }
        guard activeRequestIDs.insert(plan.request.id).inserted else {
            throw RemoteDockerFailure.invalidRequest
        }
        activeCapabilities[plan.request.id] = plan.request.capabilityVersion
        defer { finish(plan.request.id) }

        let context = try await loadContext(
            host: plan.request.host,
            unsavedPassphrase: unsavedPassphrase
        )
        let snapshot = try await sampleTruth(
            id: plan.request.id,
            host: plan.request.host,
            sampledAt: revalidationSampledAt,
            timeoutSeconds: plan.request.timeoutSeconds,
            context: context,
            unsavedPassphrase: unsavedPassphrase
        )
        let candidateRequest: RemoteDockerMutationRequest
        do {
            candidateRequest = try rebind(
                intent: RemoteDockerMutationIntent(
                    id: plan.request.id,
                    host: plan.request.host,
                    action: plan.request.action,
                    timeoutSeconds: plan.request.timeoutSeconds
                ),
                to: snapshot
            )
        } catch {
            try await store.appendAudit(
                RemoteDockerAudit.blocked(plan, failure: .stateDrift)
            )
            throw RemoteDockerFailure.stateDrift
        }
        let candidateImpact: RemoteDockerMutationImpact
        do {
            candidateImpact = try await impact(
                request: candidateRequest,
                snapshot: snapshot,
                context: context,
                unsavedPassphrase: unsavedPassphrase
            )
        } catch {
            try await store.appendAudit(
                RemoteDockerAudit.blocked(plan, failure: .stateDrift)
            )
            throw RemoteDockerFailure.stateDrift
        }
        guard plan.request.host == candidateRequest.host,
              plan.request.capabilityVersion == candidateRequest.capabilityVersion,
              try RemoteDockerAdapter().render(plan.request).command
                == RemoteDockerAdapter().render(candidateRequest).command,
              plan.impact.matchesCurrent(candidateImpact) else {
            try await store.appendAudit(
                RemoteDockerAudit.blocked(plan, failure: .stateDrift)
            )
            throw RemoteDockerFailure.stateDrift
        }
        try await store.appendAudit(RemoteDockerAudit.confirmed(plan))
        return try await performMutation(
            request: plan.request,
            expectedImpact: plan.impact,
            verificationSampledAt: verificationSampledAt,
            unsavedPassphrase: unsavedPassphrase
        )
    }

    private func sampleTruth(
        id: UUID,
        host: Host,
        sampledAt: Date,
        timeoutSeconds: Int,
        context: (CredentialSecret, KnownHostRecord?),
        unsavedPassphrase: Data?
    ) async throws -> RemoteDockerSnapshot {
        try await sample(
            request: RemoteDockerRefreshRequest(
                id: id,
                host: host,
                sampledAt: sampledAt,
                timeoutSeconds: timeoutSeconds
            ),
            context: context,
            unsavedPassphrase: unsavedPassphrase
        )
    }

    private func impact(
        request: RemoteDockerMutationRequest,
        snapshot: RemoteDockerSnapshot,
        context: (CredentialSecret, KnownHostRecord?),
        unsavedPassphrase: Data?
    ) async throws -> RemoteDockerMutationImpact {
        var inspects: [RemoteDockerInspect] = []
        for identity in request.action.inspectTargets(in: snapshot) {
            let result = try await impactRead(
                .containerInspect(identity),
                request: request,
                context: context,
                unsavedPassphrase: unsavedPassphrase
            )
            guard case .inspect(let value) = result.payload else {
                throw RemoteDockerFailure.requestMismatch
            }
            inspects.append(value)
        }
        var configs: [RemoteDockerComposeConfigSummary] = []
        if let project = request.action.composeProject {
            let result = try await impactRead(
                .composeConfig(project),
                request: request,
                context: context,
                unsavedPassphrase: unsavedPassphrase
            )
            guard case .composeConfig(let value) = result.payload else {
                throw RemoteDockerFailure.requestMismatch
            }
            configs.append(value)
        }
        return try RemoteDockerMutationImpactCalculator.calculate(
            request: request,
            snapshot: snapshot,
            containerInspects: inspects,
            composeConfigs: configs
        )
    }

    private func impactRead(
        _ operation: RemoteDockerReadOperation,
        request: RemoteDockerMutationRequest,
        context: (CredentialSecret, KnownHostRecord?),
        unsavedPassphrase: Data?
    ) async throws -> RemoteDockerReadResult {
        let read = try RemoteDockerReadRequest(
            id: request.id,
            host: request.host,
            operation: operation,
            capabilityVersion: request.capabilityVersion,
            sampledAt: request.baselineSampledAt,
            timeoutSeconds: request.timeoutSeconds
        )
        let result = try await executor.execute(
            request: read,
            credential: context.0,
            unsavedPassphrase: unsavedPassphrase,
            knownHost: context.1
        )
        guard result.requestID == request.id,
              result.hostID == request.hostID,
              result.sampledAt == request.baselineSampledAt,
              result.capabilityVersion == request.capabilityVersion else {
            throw RemoteDockerFailure.requestMismatch
        }
        return result
    }

    private func rebind(
        intent: RemoteDockerMutationIntent,
        to snapshot: RemoteDockerSnapshot
    ) throws -> RemoteDockerMutationRequest {
        try RemoteDockerMutationRequest(
            id: intent.id,
            host: intent.host,
            action: try intent.action.rebinding(to: snapshot),
            capabilityVersion: snapshot.capabilityVersion,
            baselineSampledAt: snapshot.sampledAt,
            timeoutSeconds: intent.timeoutSeconds
        )
    }
}

private extension RemoteDockerMutationAction {
    func rebinding(
        to snapshot: RemoteDockerSnapshot
    ) throws -> RemoteDockerMutationAction {
        switch self {
        case .containerStart(let value):
            return .containerStart(try container(value, snapshot))
        case .containerStop(let value, let timeout):
            return .containerStop(try container(value, snapshot), timeoutSeconds: timeout)
        case .containerRestart(let value, let timeout):
            return .containerRestart(try container(value, snapshot), timeoutSeconds: timeout)
        case .containerKill(let value, let signal):
            return .containerKill(try container(value, snapshot), signal: signal)
        case .containerRemove(let value, let force, let volumes):
            return .containerRemove(try container(value, snapshot), force: force, removeVolumes: volumes)
        case .containerExec(let value, let executable, let arguments):
            return .containerExec(try container(value, snapshot), executable: executable, arguments: arguments)
        case .imagePull, .imagePrune:
            return self
        case .imageTag(let value, let target):
            return .imageTag(try image(value, snapshot), target: target)
        case .imageRemove(let value, let force, let pruneChildren):
            return .imageRemove(try image(value, snapshot), force: force, pruneChildren: pruneChildren)
        case .composePull(let value, let services):
            return .composePull(try project(value, snapshot), services: services)
        case .composeUp(let value, let services, let recreate, let orphans):
            return .composeUp(try project(value, snapshot), services: services, forceRecreate: recreate, removeOrphans: orphans)
        case .composeDown(let value, let volumes, let orphans):
            return .composeDown(try project(value, snapshot), removeVolumes: volumes, removeOrphans: orphans)
        case .composeStart(let value, let services):
            return .composeStart(try project(value, snapshot), services: services)
        case .composeStop(let value, let services, let timeout):
            return .composeStop(try project(value, snapshot), services: services, timeoutSeconds: timeout)
        case .composeRestart(let value, let services, let timeout):
            return .composeRestart(try project(value, snapshot), services: services, timeoutSeconds: timeout)
        case .composeLogs(let value, let services, let tail):
            return .composeLogs(try project(value, snapshot), services: services, tail: tail)
        }
    }

    var composeProject: RemoteDockerComposeProjectIdentity? {
        switch self {
        case .composePull(let value, _), .composeStart(let value, _),
             .composeStop(let value, _, _), .composeRestart(let value, _, _),
             .composeLogs(let value, _, _), .composeUp(let value, _, _, _),
             .composeDown(let value, _, _):
            value
        default:
            nil
        }
    }

    func inspectTargets(
        in snapshot: RemoteDockerSnapshot
    ) -> [RemoteDockerContainerIdentity] {
        switch self {
        case .containerRemove(let value, _, _):
            [value]
        case .imageRemove, .imagePrune:
            snapshot.containers.map(\.identity)
        default:
            []
        }
    }

    private func container(
        _ identity: RemoteDockerContainerIdentity,
        _ snapshot: RemoteDockerSnapshot
    ) throws -> RemoteDockerContainerIdentity {
        guard let value = snapshot.containers.first(where: {
            $0.id == identity.id
        }) else { throw RemoteDockerFailure.requestStale }
        return value.identity
    }

    private func image(
        _ identity: RemoteDockerImageIdentity,
        _ snapshot: RemoteDockerSnapshot
    ) throws -> RemoteDockerImageIdentity {
        guard let value = snapshot.images.first(where: {
            $0.id == identity.id
                && $0.identity.reference == identity.reference
        }) else { throw RemoteDockerFailure.requestStale }
        return value.identity
    }

    private func project(
        _ identity: RemoteDockerComposeProjectIdentity,
        _ snapshot: RemoteDockerSnapshot
    ) throws -> RemoteDockerComposeProjectIdentity {
        guard let value = snapshot.composeProjects.first(where: {
            $0.name == identity.name && $0.configFiles == identity.configFiles
        }) else { throw RemoteDockerFailure.requestStale }
        return value.identity
    }
}

private extension RemoteDockerMutationImpact {
    func matchesCurrent(_ other: Self) -> Bool {
        hostID == other.hostID
            && capabilityVersion == other.capabilityVersion
            && risk == other.risk
            && targets == other.targets
            && dependencies == other.dependencies
            && inUse == other.inUse
            && force == other.force
            && removeVolumes == other.removeVolumes
            && removeOrphans == other.removeOrphans
            && forceRecreate == other.forceRecreate
            && irreversible == other.irreversible
            && dataLossRisk == other.dataLossRisk
            && reclaimableBytes == other.reclaimableBytes
            && projects == other.projects
            && services == other.services
            && containers == other.containers
            && networks == other.networks
            && volumes == other.volumes
    }
}
