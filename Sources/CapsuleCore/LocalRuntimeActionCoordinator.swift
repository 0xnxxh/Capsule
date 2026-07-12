import Foundation

public actor LocalRuntimeActionCoordinator {
    let truth: any LocalRuntimeTruthReading
    private let executor: any LocalRuntimeActionExecuting
    private let auditStore: any LocalRuntimeAuditStoring
    private let adapter: LocalRuntimeActionAdapter
    private var activeRequestIDs: Set<UUID> = []

    public init(
        truth: any LocalRuntimeTruthReading,
        executor: any LocalRuntimeActionExecuting = LocalRuntimeActionService(),
        auditStore: any LocalRuntimeAuditStoring,
        adapter: LocalRuntimeActionAdapter = LocalRuntimeActionAdapter()
    ) {
        self.truth = truth
        self.executor = executor
        self.auditStore = auditStore
        self.adapter = adapter
    }

    public func prepare(
        intent: LocalRuntimeActionIntent,
        sampledAt: Date = Date()
    ) async throws -> LocalRuntimeActionPlan {
        try begin(intent.id)
        defer { activeRequestIDs.remove(intent.id) }
        let inventory = try await capture(
            sampledAt: sampledAt,
            timeoutSeconds: intent.timeoutSeconds
        )
        guard inventory.binding == intent.expectedBinding else {
            throw LocalRuntimeActionFailure.stateDrift
        }
        let action = try rebind(intent.action, to: inventory)
        let request = try LocalRuntimeActionRequest(
            id: intent.id,
            executableURL: inventory.binding.binary.executableURL,
            binding: inventory.binding,
            action: action,
            baselineSampledAt: action.sampledAt,
            timeoutSeconds: intent.timeoutSeconds
        )
        let impact = try await impact(
            request: request,
            inventory: inventory,
            sampledAt: sampledAt
        )
        let plan = LocalRuntimeActionPlan(
            request: request,
            impact: impact,
            preview: try adapter.preview(request),
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
        try await appendRequiredAudit(LocalRuntimeActionAudit.prepared(plan))
        return plan
    }

    public func execute(
        plan: LocalRuntimeActionPlan,
        confirmation: LocalRuntimeActionConfirmation,
        revalidationSampledAt: Date = Date(),
        verificationSampledAt: Date = Date()
    ) async throws -> LocalRuntimeActionOutcome {
        try await confirm(
            plan: plan,
            confirmation: confirmation,
            sampledAt: revalidationSampledAt
        )
        try begin(plan.request.id)
        defer { activeRequestIDs.remove(plan.request.id) }
        do {
            try await revalidate(plan, sampledAt: revalidationSampledAt)
        } catch let failure as LocalRuntimeActionFailure
            where failure == .localProcess(.cancelled) {
            let outcome = LocalRuntimeActionOutcome(
                planID: plan.id,
                requestID: plan.request.id,
                processResult: nil,
                verification: .notDispatched(failure),
                auditPersistenceFailed: false
            )
            return await appendTerminalAudit(outcome, plan: plan)
        } catch {
            try await appendRequiredAudit(
                LocalRuntimeActionAudit.blocked(plan, failure: .stateDrift)
            )
            throw LocalRuntimeActionFailure.stateDrift
        }
        try await appendRequiredAudit(LocalRuntimeActionAudit.confirmed(plan))
        try await appendRequiredAudit(LocalRuntimeActionAudit.started(plan))
        let execution = await perform(
            plan: plan,
            sampledAt: verificationSampledAt
        )
        let outcome = LocalRuntimeActionOutcome(
            planID: plan.id,
            requestID: plan.request.id,
            processResult: execution.result,
            verification: execution.verification,
            auditPersistenceFailed: false
        )
        return await appendTerminalAudit(outcome, plan: plan)
    }

    private func perform(
        plan: LocalRuntimeActionPlan,
        sampledAt: Date
    ) async -> (
        result: LocalProcessResult?,
        verification: LocalRuntimeActionVerification
    ) {
        let processResult: LocalProcessResult?
        let verification: LocalRuntimeActionVerification
        do {
            let result = try await executor.execute(plan.request)
            try adapter.validate(result, for: plan.request)
            processResult = result
            verification = await verify(
                plan: plan,
                processResult: result,
                sampledAt: sampledAt
            )
        } catch let failure as LocalRuntimeActionExecutionFailure {
            processResult = nil
            switch failure.dispatchState {
            case .notDispatched:
                verification = .notDispatched(failure.failure)
            case .outcomeUnknown:
                verification = await unknownOutcome(
                    plan: plan,
                    failure: failure.failure,
                    sampledAt: sampledAt
                )
            }
        } catch let failure as LocalRuntimeActionFailure {
            processResult = nil
            verification = .notDispatched(failure)
        } catch is CancellationError {
            processResult = nil
            verification = await unknownOutcome(
                plan: plan,
                failure: .localProcess(.cancelled),
                sampledAt: sampledAt
            )
        } catch {
            processResult = nil
            verification = await unknownOutcome(
                plan: plan,
                failure: .localProcess(.ioFailure),
                sampledAt: sampledAt
            )
        }
        return (processResult, verification)
    }

    private func confirm(
        plan: LocalRuntimeActionPlan,
        confirmation: LocalRuntimeActionConfirmation,
        sampledAt: Date
    ) async throws {
        do {
            try LocalRuntimeActionConfirmation.validate(
                plan: plan,
                confirmation: confirmation,
                now: sampledAt
            )
        } catch let failure as LocalRuntimeActionFailure {
            try await appendRequiredAudit(
                LocalRuntimeActionAudit.blocked(plan, failure: failure)
            )
            throw failure
        }
    }

    private func appendTerminalAudit(
        _ outcome: LocalRuntimeActionOutcome,
        plan: LocalRuntimeActionPlan
    ) async -> LocalRuntimeActionOutcome {
        do {
            try await auditStore.appendAudit(
                LocalRuntimeActionAudit.terminal(outcome, plan: plan)
            )
            return outcome
        } catch {
            return LocalRuntimeActionOutcome(
                planID: outcome.planID,
                requestID: outcome.requestID,
                processResult: outcome.processResult,
                verification: outcome.verification,
                auditPersistenceFailed: true
            )
        }
    }

    private func begin(_ requestID: UUID) throws {
        guard activeRequestIDs.insert(requestID).inserted else {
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

    private func revalidate(
        _ plan: LocalRuntimeActionPlan,
        sampledAt: Date
    ) async throws {
        let inventory = try await capture(
            sampledAt: sampledAt,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        guard inventory.binding == plan.request.binding else {
            throw LocalRuntimeActionFailure.stateDrift
        }
        let action = try rebind(plan.request.action, to: inventory)
        let candidate = try LocalRuntimeActionRequest(
            id: plan.request.id,
            executableURL: inventory.binding.binary.executableURL,
            binding: inventory.binding,
            action: action,
            baselineSampledAt: action.sampledAt,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        let candidateImpact = try await impact(
            request: candidate,
            inventory: inventory,
            sampledAt: sampledAt
        )
        guard try adapter.preview(candidate) == plan.preview,
              plan.impact.matches(candidateImpact) else {
            throw LocalRuntimeActionFailure.stateDrift
        }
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
        } catch let failure as AppleContainerFailure {
            throw failure == .serviceUnavailable
                ? LocalRuntimeActionFailure.serviceUnavailable
                : LocalRuntimeActionFailure.truthUnavailable
        } catch let failure as LocalProcessFailure {
            throw LocalRuntimeActionFailure.localProcess(failure)
        } catch is CancellationError {
            throw LocalRuntimeActionFailure.localProcess(.cancelled)
        } catch {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
    }

    private func verify(
        plan: LocalRuntimeActionPlan,
        processResult: LocalProcessResult,
        sampledAt: Date
    ) async -> LocalRuntimeActionVerification {
        do {
            let inventory = try await capture(
                sampledAt: sampledAt,
                timeoutSeconds: plan.request.timeoutSeconds
            )
            let satisfied = postcondition(
                plan.request.action,
                inventory: inventory
            )
            if processResult.terminationReason == .exit,
               processResult.terminationStatus == 0 {
                return satisfied
                    ? .verified(inventory)
                    : .executedUnconfirmed(
                        inventory,
                        .postActionVerificationFailed
                    )
            }
            let failure = LocalRuntimeActionFailure.commandFailed(
                exitStatus: processResult.terminationStatus
            )
            return satisfied
                ? .partialApplication(inventory, failure)
                : .executedUnconfirmed(inventory, failure)
        } catch let failure as LocalRuntimeActionFailure {
            return .executedUnconfirmed(nil, failure)
        } catch {
            return .executedUnconfirmed(nil, .truthUnavailable)
        }
    }

    private func unknownOutcome(
        plan: LocalRuntimeActionPlan,
        failure: LocalRuntimeActionFailure,
        sampledAt: Date
    ) async -> LocalRuntimeActionVerification {
        let inventory = try? await capture(
            sampledAt: sampledAt,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        return .outcomeUnknown(inventory, failure)
    }

    private func postcondition(
        _ action: LocalContainerAction,
        inventory: LocalRuntimeResourceInventory
    ) -> Bool {
        guard inventory.binding == action.binding,
              inventory.containers.availability == .available else {
            return false
        }
        switch action {
        case .containerRun(let options):
            return inventory.containers.values.contains { $0.id == options.id }
        case .containerStart(let identity):
            return inventory.containers.values.contains {
                $0.id == identity.id && $0.state == .running
            }
        case .containerStop(let identity, _), .containerKill(let identity):
            return inventory.containers.values.contains {
                $0.id == identity.id && $0.state == .stopped
            }
        case .containerDelete(let identity, _):
            return !inventory.containers.values.contains { $0.id == identity.id }
        }
    }
}

private extension LocalRuntimeActionImpact {
    func matches(_ other: Self) -> Bool {
        binding == other.binding
            && risk == other.risk
            && targets == other.targets
            && dependencies == other.dependencies
            && affectedCount == other.affectedCount
            && running == other.running
            && inUse == other.inUse
            && force == other.force
            && irreversible == other.irreversible
            && dataLossRisk == other.dataLossRisk
            && recoveryGuidance == other.recoveryGuidance
    }
}
