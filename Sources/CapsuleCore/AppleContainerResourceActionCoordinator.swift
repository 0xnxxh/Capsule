import Foundation

public actor AppleContainerResourceActionCoordinator {
    private let truth: any LocalRuntimeTruthReading
    private let executor: any LocalResourceActionExecuting
    private let auditStore: any LocalRuntimeAuditStoring
    private let adapter: AppleContainerResourceActionAdapter
    private var activeRequestIDs: Set<UUID> = []

    public init(
        truth: any LocalRuntimeTruthReading,
        executor: any LocalResourceActionExecuting = AppleContainerResourceActionService(),
        auditStore: any LocalRuntimeAuditStoring,
        adapter: AppleContainerResourceActionAdapter = AppleContainerResourceActionAdapter()
    ) {
        self.truth = truth
        self.executor = executor
        self.auditStore = auditStore
        self.adapter = adapter
    }

    public func prepare(
        intent: LocalResourceActionIntent,
        sampledAt: Date = Date()
    ) async throws -> LocalResourceActionPlan {
        try begin(intent.id)
        defer { activeRequestIDs.remove(intent.id) }
        let inventory = try await capture(
            sampledAt: sampledAt,
            timeoutSeconds: intent.timeoutSeconds
        )
        guard inventory.binding == intent.expectedBinding else {
            throw LocalRuntimeActionFailure.stateDrift
        }
        let action = try rebind(intent.action, inventory: inventory)
        let details = try await dependencyDetails(
            action: action,
            inventory: inventory,
            sampledAt: sampledAt,
            timeoutSeconds: intent.timeoutSeconds
        )
        let request = try makeRequest(
            id: intent.id,
            action: action,
            inventory: inventory,
            timeoutSeconds: intent.timeoutSeconds
        )
        let plan = LocalResourceActionPlan(
            request: request,
            impact: try impact(action, inventory: inventory, details: details, sampledAt: sampledAt),
            preview: try adapter.preview(request),
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
        try await appendRequiredAudit(resourceAudit(.prepared, plan: plan))
        return plan
    }

    public func execute(
        plan: LocalResourceActionPlan,
        confirmation: LocalResourceActionConfirmation,
        revalidationSampledAt: Date = Date(),
        verificationSampledAt: Date = Date()
    ) async throws -> LocalResourceActionOutcome {
        try await confirm(plan, confirmation: confirmation, now: revalidationSampledAt)
        try begin(plan.request.id)
        defer { activeRequestIDs.remove(plan.request.id) }
        do {
            try await revalidate(plan, sampledAt: revalidationSampledAt)
        } catch {
            try await appendRequiredAudit(
                resourceAudit(.blocked, plan: plan, failure: .stateDrift)
            )
            throw LocalRuntimeActionFailure.stateDrift
        }
        if plan.impact.inUse {
            try await appendRequiredAudit(
                resourceAudit(.blocked, plan: plan, failure: .resourceInUse)
            )
            throw LocalRuntimeActionFailure.resourceInUse
        }
        try await appendRequiredAudit(resourceAudit(.confirmed, plan: plan))
        try await appendRequiredAudit(resourceAudit(.started, plan: plan))
        let execution = await perform(plan, sampledAt: verificationSampledAt)
        let outcome = makeOutcome(
            plan: plan,
            result: execution.result,
            verification: execution.verification,
            auditPersistenceFailed: false
        )
        do {
            try await auditStore.appendAudit(resourceTerminalAudit(outcome, plan: plan))
            return outcome
        } catch {
            return makeOutcome(
                plan: plan,
                result: outcome.processResult,
                verification: outcome.verification,
                auditPersistenceFailed: true
            )
        }
    }

    public func cancelAll() async {
        await executor.cancelAll()
    }

    private func perform(
        _ plan: LocalResourceActionPlan,
        sampledAt: Date
    ) async -> (result: LocalProcessResult?, verification: LocalRuntimeActionVerification) {
        do {
            let result = try await executor.execute(plan.request)
            return (result, await verify(plan, result: result, sampledAt: sampledAt))
        } catch let failure as LocalRuntimeActionExecutionFailure {
            if failure.dispatchState == .notDispatched {
                return (nil, .notDispatched(failure.failure))
            }
            return (nil, await unknown(plan, failure: failure.failure, sampledAt: sampledAt))
        } catch {
            return (
                nil,
                await unknown(plan, failure: .localProcess(.ioFailure), sampledAt: sampledAt)
            )
        }
    }

    private func revalidate(
        _ plan: LocalResourceActionPlan,
        sampledAt: Date
    ) async throws {
        let inventory = try await capture(
            sampledAt: sampledAt,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        guard inventory.binding == plan.request.binding else {
            throw LocalRuntimeActionFailure.stateDrift
        }
        let action = try rebind(plan.request.action, inventory: inventory)
        let details = try await dependencyDetails(
            action: action,
            inventory: inventory,
            sampledAt: sampledAt,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        let request = try makeRequest(
            id: plan.request.id,
            action: action,
            inventory: inventory,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        let currentImpact = try impact(
            action,
            inventory: inventory,
            details: details,
            sampledAt: sampledAt
        )
        guard try adapter.preview(request) == plan.preview,
              plan.impact.matchesCurrent(currentImpact) else {
            throw LocalRuntimeActionFailure.stateDrift
        }
    }

    private func rebind(
        _ action: LocalResourceAction,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalResourceAction {
        switch action {
        case .volumeCreate(let options):
            guard try !inventory.volumes.requireAvailable().contains(where: {
                $0.id == options.id
            }) else { throw LocalRuntimeActionFailure.requestStale }
            return action
        case .networkCreate(let options):
            guard try !inventory.networks.requireAvailable().contains(where: {
                $0.id == options.id
            }) else { throw LocalRuntimeActionFailure.requestStale }
            return action
        case .volumeDelete(let identity):
            return .volumeDelete(try volume(identity.id, inventory: inventory))
        case .networkDelete(let identity):
            return .networkDelete(try network(identity.id, inventory: inventory))
        case .volumePrune:
            _ = try inventory.volumes.requireAvailable()
            return .volumePrune(.init(
                binding: inventory.binding,
                sampledAt: inventory.volumes.provenance?.sampledAt ?? inventory.attemptedAt
            ))
        case .networkPrune:
            _ = try inventory.networks.requireAvailable()
            return .networkPrune(.init(
                binding: inventory.binding,
                sampledAt: inventory.networks.provenance?.sampledAt ?? inventory.attemptedAt
            ))
        }
    }

    private func volume(
        _ id: LocalVolumeResourceID,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalVolumeIdentity {
        guard try inventory.volumes.requireAvailable().contains(where: { $0.id == id }),
              let sampledAt = inventory.volumes.provenance?.sampledAt else {
            throw LocalRuntimeActionFailure.requestStale
        }
        return try LocalVolumeIdentity(binding: inventory.binding, sampledAt: sampledAt, id: id)
    }

    private func network(
        _ id: LocalNetworkResourceID,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalNetworkIdentity {
        guard let value = try inventory.networks.requireAvailable().first(where: { $0.id == id }),
              let sampledAt = inventory.networks.provenance?.sampledAt else {
            throw LocalRuntimeActionFailure.requestStale
        }
        guard !value.isBuiltin else { throw LocalRuntimeActionFailure.protectedResource }
        return try LocalNetworkIdentity(binding: inventory.binding, sampledAt: sampledAt, id: id)
    }

    private func makeRequest(
        id: UUID,
        action: LocalResourceAction,
        inventory: LocalRuntimeResourceInventory,
        timeoutSeconds: Double
    ) throws -> LocalResourceActionRequest {
        let sampledAt: Date = switch action {
        case .volumeCreate, .volumeDelete, .volumePrune:
            inventory.volumes.provenance?.sampledAt ?? inventory.attemptedAt
        case .networkCreate, .networkDelete, .networkPrune:
            inventory.networks.provenance?.sampledAt ?? inventory.attemptedAt
        }
        return try LocalResourceActionRequest(
            id: id,
            executableURL: inventory.binding.binary.executableURL,
            binding: inventory.binding,
            action: action,
            baselineSampledAt: sampledAt,
            timeoutSeconds: timeoutSeconds
        )
    }

    private func dependencyDetails(
        action: LocalResourceAction,
        inventory: LocalRuntimeResourceInventory,
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> [LocalContainerDetail] {
        switch action {
        case .volumeCreate, .networkCreate: return []
        default: break
        }
        let containers = try inventory.containers.requireAvailable()
        guard let provenance = inventory.containers.provenance else {
            throw LocalRuntimeActionFailure.impactUnavailable
        }
        var details: [LocalContainerDetail] = []
        for container in containers {
            let identity = try LocalContainerIdentity(
                binding: inventory.binding,
                sampledAt: provenance.sampledAt,
                id: container.id
            )
            do {
                details.append(try await truth.inspectContainer(
                    identity,
                    sampledAt: sampledAt,
                    timeoutSeconds: timeoutSeconds
                ))
            } catch {
                throw LocalRuntimeActionFailure.impactUnavailable
            }
        }
        return details
    }

    private func impact(
        _ action: LocalResourceAction,
        inventory: LocalRuntimeResourceInventory,
        details: [LocalContainerDetail],
        sampledAt: Date
    ) throws -> LocalRuntimeActionImpact {
        let resolved = try impactObjects(action, inventory: inventory, details: details)
        return LocalRuntimeActionImpact(
            binding: inventory.binding,
            sampledAt: sampledAt,
            risk: action.isDestructive ? .elevated : .standard,
            targets: resolved.targets,
            dependencies: resolved.dependencies,
            running: resolved.dependencies.contains {
                $0.state == LocalContainerState.running.rawValue
            },
            inUse: !resolved.dependencies.isEmpty,
            force: false,
            irreversible: action.isDestructive,
            dataLossRisk: action.isDestructive,
            recoveryGuidance: action.recoveryGuidance
        )
    }

    private func impactObjects(
        _ action: LocalResourceAction,
        inventory: LocalRuntimeResourceInventory,
        details: [LocalContainerDetail]
    ) throws -> (
        targets: [LocalRuntimeActionImpactObject],
        dependencies: [LocalRuntimeActionImpactObject]
    ) {
        switch action {
        case .volumeCreate(let options):
            return ([.init(kind: .volume, id: options.id.rawValue, state: "absent")], [])
        case .networkCreate(let options):
            return ([.init(kind: .network, id: options.id.rawValue, state: "absent")], [])
        case .volumeDelete(let identity):
            let target = try volumeTarget(identity.id, inventory: inventory)
            return ([target], volumeDependencies(identity.id, details: details))
        case .networkDelete(let identity):
            let target = try networkTarget(identity.id, inventory: inventory)
            return ([target], networkDependencies(identity.id, details: details))
        case .volumePrune:
            let used = Set(details.flatMap(\.volumeNames))
            let targets = try inventory.volumes.requireAvailable().filter {
                !used.contains($0.id)
            }.map {
                LocalRuntimeActionImpactObject(
                    kind: .volume,
                    id: $0.id.rawValue,
                    state: $0.driver
                )
            }
            return (targets, [])
        case .networkPrune:
            let used = Set(details.flatMap(\.networkNames))
            let targets = try inventory.networks.requireAvailable().filter {
                !$0.isBuiltin && !used.contains($0.id.rawValue)
            }.map {
                LocalRuntimeActionImpactObject(
                    kind: .network,
                    id: $0.id.rawValue,
                    state: $0.mode
                )
            }
            return (targets, [])
        }
    }

    private func volumeTarget(
        _ id: LocalVolumeResourceID,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalRuntimeActionImpactObject {
        guard let value = try inventory.volumes.requireAvailable().first(where: { $0.id == id })
        else { throw LocalRuntimeActionFailure.requestStale }
        return .init(kind: .volume, id: id.rawValue, state: value.driver)
    }

    private func networkTarget(
        _ id: LocalNetworkResourceID,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalRuntimeActionImpactObject {
        guard let value = try inventory.networks.requireAvailable().first(where: { $0.id == id })
        else { throw LocalRuntimeActionFailure.requestStale }
        return .init(kind: .network, id: id.rawValue, state: value.mode)
    }

    private func volumeDependencies(
        _ id: LocalVolumeResourceID,
        details: [LocalContainerDetail]
    ) -> [LocalRuntimeActionImpactObject] {
        details.filter { $0.volumeNames.contains(id) }.map {
            .init(kind: .container, id: $0.summary.id.rawValue, state: $0.summary.state.rawValue)
        }
    }

    private func networkDependencies(
        _ id: LocalNetworkResourceID,
        details: [LocalContainerDetail]
    ) -> [LocalRuntimeActionImpactObject] {
        details.filter { $0.networkNames.contains(id.rawValue) }.map {
            .init(kind: .container, id: $0.summary.id.rawValue, state: $0.summary.state.rawValue)
        }
    }

    private func verify(
        _ plan: LocalResourceActionPlan,
        result: LocalProcessResult,
        sampledAt: Date
    ) async -> LocalRuntimeActionVerification {
        do {
            let inventory = try await capture(
                sampledAt: sampledAt,
                timeoutSeconds: plan.request.timeoutSeconds
            )
            let satisfied = try plan.request.action.isVerified(
                inventory: inventory,
                targets: plan.impact.targets
            )
            let anyApplied = try plan.request.action.anyTargetApplied(
                inventory: inventory,
                targets: plan.impact.targets
            )
            let failure = LocalRuntimeActionFailure.commandFailed(
                exitStatus: result.terminationStatus
            )
            guard result.terminationReason == .exit, result.terminationStatus == 0 else {
                return satisfied || anyApplied
                    ? .partialApplication(inventory, failure)
                    : .executedUnconfirmed(inventory, failure)
            }
            return satisfied
                ? .verified(inventory)
                : .executedUnconfirmed(inventory, .postActionVerificationFailed)
        } catch let failure as LocalRuntimeActionFailure {
            return .executedUnconfirmed(nil, failure)
        } catch {
            return .executedUnconfirmed(nil, .truthUnavailable)
        }
    }

    private func unknown(
        _ plan: LocalResourceActionPlan,
        failure: LocalRuntimeActionFailure,
        sampledAt: Date
    ) async -> LocalRuntimeActionVerification {
        let inventory = try? await capture(
            sampledAt: sampledAt,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        return .outcomeUnknown(inventory, failure)
    }

    private func capture(
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeResourceInventory {
        do {
            let inventory = try await truth.capture(
                sampledAt: sampledAt,
                timeoutSeconds: timeoutSeconds
            )
            guard inventory.binding.service.state == .running else {
                throw LocalRuntimeActionFailure.serviceUnavailable
            }
            return inventory
        } catch let failure as LocalRuntimeActionFailure {
            throw failure
        } catch {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
    }

    private func confirm(
        _ plan: LocalResourceActionPlan,
        confirmation: LocalResourceActionConfirmation,
        now: Date
    ) async throws {
        do {
            try LocalResourceActionConfirmation.validate(
                plan: plan,
                confirmation: confirmation,
                now: now
            )
        } catch let failure as LocalRuntimeActionFailure {
            try await appendRequiredAudit(resourceAudit(.blocked, plan: plan, failure: failure))
            throw failure
        }
    }

    private func makeOutcome(
        plan: LocalResourceActionPlan,
        result: LocalProcessResult?,
        verification: LocalRuntimeActionVerification,
        auditPersistenceFailed: Bool
    ) -> LocalResourceActionOutcome {
        LocalResourceActionOutcome(
            planID: plan.id,
            requestID: plan.request.id,
            processResult: result,
            verification: verification,
            auditPersistenceFailed: auditPersistenceFailed,
            history: .init(
                action: plan.request.action.auditLabel,
                targets: plan.impact.targets.map(\.id),
                outcome: verification.auditLabel
            )
        )
    }

    private func begin(_ id: UUID) throws {
        guard activeRequestIDs.insert(id).inserted else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
    }

    private func appendRequiredAudit(_ record: AuditRecord) async throws {
        do {
            try await auditStore.appendAudit(record)
        } catch {
            throw LocalRuntimeActionFailure.auditPersistenceFailed
        }
    }
}

private extension LocalResourceAction {
    var isDestructive: Bool {
        switch self {
        case .volumeDelete, .volumePrune, .networkDelete, .networkPrune: true
        case .volumeCreate, .networkCreate: false
        }
    }

    var recoveryGuidance: String {
        switch self {
        case .volumeCreate: "Delete the volume if it is no longer needed."
        case .networkCreate: "Delete the network if it is no longer needed."
        case .volumeDelete, .volumePrune: "Deleted volume data requires an external backup."
        case .networkDelete, .networkPrune: "Recreate the network with the same configuration."
        }
    }

    func isVerified(
        inventory: LocalRuntimeResourceInventory,
        targets: [LocalRuntimeActionImpactObject]
    ) throws -> Bool {
        switch self {
        case .volumeCreate(let options):
            return try inventory.volumes.requireAvailable().contains { $0.id == options.id }
        case .networkCreate(let options):
            return try inventory.networks.requireAvailable().contains { $0.id == options.id }
        case .volumeDelete, .volumePrune:
            let current = Set(try inventory.volumes.requireAvailable().map { $0.id.rawValue })
            return targets.allSatisfy { !current.contains($0.id) }
        case .networkDelete, .networkPrune:
            let current = Set(try inventory.networks.requireAvailable().map { $0.id.rawValue })
            return targets.allSatisfy { !current.contains($0.id) }
        }
    }

    func anyTargetApplied(
        inventory: LocalRuntimeResourceInventory,
        targets: [LocalRuntimeActionImpactObject]
    ) throws -> Bool {
        switch self {
        case .volumeCreate(let options):
            return try inventory.volumes.requireAvailable().contains { $0.id == options.id }
        case .networkCreate(let options):
            return try inventory.networks.requireAvailable().contains { $0.id == options.id }
        case .volumeDelete, .volumePrune:
            let current = Set(try inventory.volumes.requireAvailable().map { $0.id.rawValue })
            return targets.contains { !current.contains($0.id) }
        case .networkDelete, .networkPrune:
            let current = Set(try inventory.networks.requireAvailable().map { $0.id.rawValue })
            return targets.contains { !current.contains($0.id) }
        }
    }
}

private enum ResourceAuditPhase { case prepared, confirmed, blocked, started }

private func resourceAudit(
    _ phase: ResourceAuditPhase,
    plan: LocalResourceActionPlan,
    failure: LocalRuntimeActionFailure? = nil
) -> AuditRecord {
    let kind: AuditKind = switch phase {
    case .prepared: .localRuntimeMutationPrepared
    case .confirmed: .localRuntimeMutationConfirmed
    case .blocked: .localRuntimeMutationBlocked
    case .started: .localRuntimeMutationStarted
    }
    var details = [
        "planID": plan.id.uuidString,
        "requestID": plan.request.id.uuidString,
        "action": plan.request.action.auditLabel,
        "affectedCount": String(plan.impact.affectedCount)
    ]
    if let failure { details["failureCode"] = failure.auditCode }
    return AuditRecord(
        kind: kind,
        outcome: phase == .blocked ? .blocked : .success,
        summary: "Local resource mutation",
        details: details
    )
}

private func resourceTerminalAudit(
    _ outcome: LocalResourceActionOutcome,
    plan: LocalResourceActionPlan
) -> AuditRecord {
    let verified: Bool
    if case .verified = outcome.verification { verified = true } else { verified = false }
    var details = [
        "planID": plan.id.uuidString,
        "requestID": outcome.requestID.uuidString,
        "action": plan.request.action.auditLabel,
        "verification": outcome.verification.auditLabel
    ]
    if let result = outcome.processResult {
        details["exitStatus"] = String(result.terminationStatus)
        details["durationMilliseconds"] = String(Int(result.durationMilliseconds.rounded()))
    }
    if let failure = outcome.verification.failure {
        details["failureCode"] = failure.auditCode
    }
    return AuditRecord(
        kind: verified ? .localRuntimeMutationSucceeded : .localRuntimeMutationFailed,
        outcome: verified ? .success : outcome.verification.auditOutcome,
        summary: "Local resource mutation",
        details: details
    )
}
