import Foundation

public actor AppleContainerRegistryActionCoordinator {
    private let truth: any LocalRuntimeTruthReading
    private let executor: any LocalRegistryActionExecuting
    private let auditStore: any LocalRuntimeAuditStoring
    private let adapter: AppleContainerRegistryActionAdapter
    private var activeRequestIDs: Set<UUID> = []

    public init(
        truth: any LocalRuntimeTruthReading,
        executor: any LocalRegistryActionExecuting = AppleContainerRegistryActionService(),
        auditStore: any LocalRuntimeAuditStoring,
        adapter: AppleContainerRegistryActionAdapter = AppleContainerRegistryActionAdapter()
    ) {
        self.truth = truth
        self.executor = executor
        self.auditStore = auditStore
        self.adapter = adapter
    }

    public func prepare(
        intent: LocalRegistryActionIntent,
        sampledAt: Date = Date()
    ) async throws -> LocalRegistryActionPlan {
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
        let request = try makeRequest(
            id: intent.id,
            action: action,
            inventory: inventory,
            timeoutSeconds: intent.timeoutSeconds
        )
        let plan = LocalRegistryActionPlan(
            request: request,
            impact: impact(action, inventory: inventory, sampledAt: sampledAt),
            preview: try adapter.preview(request),
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
        try await appendRequiredAudit(registryAudit(.prepared, plan: plan))
        return plan
    }

    public func execute(
        plan: LocalRegistryActionPlan,
        confirmation: LocalRegistryActionConfirmation,
        secret: OneShotRegistrySecret?,
        revalidationSampledAt: Date = Date(),
        verificationSampledAt: Date = Date()
    ) async throws -> LocalRegistryActionOutcome {
        try await confirm(plan, confirmation: confirmation, now: revalidationSampledAt)
        try begin(plan.request.id)
        defer { activeRequestIDs.remove(plan.request.id) }
        do {
            try await revalidate(plan, sampledAt: revalidationSampledAt)
        } catch {
            try await appendRequiredAudit(
                registryAudit(.blocked, plan: plan, failure: .stateDrift)
            )
            throw LocalRuntimeActionFailure.stateDrift
        }
        switch plan.request.action {
        case .login where secret == nil, .logout where secret != nil:
            try await appendRequiredAudit(
                registryAudit(.blocked, plan: plan, failure: .invalidRequest)
            )
            throw LocalRuntimeActionFailure.invalidRequest
        default:
            break
        }
        try await appendRequiredAudit(registryAudit(.confirmed, plan: plan))
        try await appendRequiredAudit(registryAudit(.started, plan: plan))
        let execution = await perform(
            plan,
            secret: secret,
            sampledAt: verificationSampledAt
        )
        let outcome = makeOutcome(
            plan: plan,
            result: execution.result,
            verification: execution.verification,
            auditPersistenceFailed: false
        )
        do {
            try await auditStore.appendAudit(registryTerminalAudit(outcome, plan: plan))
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
        _ plan: LocalRegistryActionPlan,
        secret: OneShotRegistrySecret?,
        sampledAt: Date
    ) async -> (result: LocalProcessResult?, verification: LocalRuntimeActionVerification) {
        do {
            let result: LocalProcessResult
            switch plan.request.action {
            case .login:
                guard let secret else {
                    return (nil, .notDispatched(.invalidRequest))
                }
                result = try await executor.executeLogin(plan.request, secret: secret)
            case .logout:
                guard secret == nil else {
                    return (nil, .notDispatched(.invalidRequest))
                }
                result = try await executor.executeLogout(plan.request)
            }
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
        _ plan: LocalRegistryActionPlan,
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
        let request = try makeRequest(
            id: plan.request.id,
            action: action,
            inventory: inventory,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        let currentImpact = impact(action, inventory: inventory, sampledAt: sampledAt)
        guard try adapter.preview(request) == plan.preview,
              sameRegistryIdentity(
                  request.baselineRegistry,
                  plan.request.baselineRegistry
              ),
              plan.impact.matchesCurrent(currentImpact) else {
            throw LocalRuntimeActionFailure.stateDrift
        }
    }

    private func sameRegistryIdentity(
        _ current: LocalRegistryIdentity?,
        _ planned: LocalRegistryIdentity?
    ) -> Bool {
        switch (current, planned) {
        case (nil, nil):
            true
        case (let current?, let planned?):
            current.binding == planned.binding
                && current.endpoint == planned.endpoint
                && current.account == planned.account
                && current.modifiedAt == planned.modifiedAt
        default:
            false
        }
    }

    private func rebind(
        _ action: LocalRegistryAction,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalRegistryAction {
        let registries = try inventory.registries.requireAvailable()
        let sampledAt = inventory.registries.provenance?.sampledAt ?? inventory.attemptedAt
        switch action {
        case .login(let options):
            if let current = registries.first(where: { $0.endpoint == options.endpoint }) {
                guard current.account == options.account else {
                    throw LocalRuntimeActionFailure.stateDrift
                }
            }
            return action
        case .logout(let identity):
            guard let current = registries.first(where: {
                $0.endpoint == identity.endpoint
                    && $0.account == identity.account
                    && $0.modifiedAt == identity.modifiedAt
            }) else {
                throw LocalRuntimeActionFailure.requestStale
            }
            return .logout(try LocalRegistryIdentity(
                binding: inventory.binding,
                sampledAt: sampledAt,
                endpoint: current.endpoint,
                account: current.account,
                modifiedAt: current.modifiedAt
            ))
        }
    }

    private func makeRequest(
        id: UUID,
        action: LocalRegistryAction,
        inventory: LocalRuntimeResourceInventory,
        timeoutSeconds: Double
    ) throws -> LocalRegistryActionRequest {
        let sampledAt = inventory.registries.provenance?.sampledAt
            ?? inventory.attemptedAt
        let current = try inventory.registries.requireAvailable().first {
            $0.endpoint == action.endpoint && $0.account == action.account
        }
        let baseline = try current.map {
            try LocalRegistryIdentity(
                binding: inventory.binding,
                sampledAt: sampledAt,
                endpoint: $0.endpoint,
                account: $0.account,
                modifiedAt: $0.modifiedAt
            )
        }
        return try LocalRegistryActionRequest(
            id: id,
            executableURL: inventory.binding.binary.executableURL,
            binding: inventory.binding,
            action: action,
            baselineSampledAt: sampledAt,
            baselineRegistry: baseline,
            timeoutSeconds: timeoutSeconds
        )
    }

    private func impact(
        _ action: LocalRegistryAction,
        inventory: LocalRuntimeResourceInventory,
        sampledAt: Date
    ) -> LocalRuntimeActionImpact {
        LocalRuntimeActionImpact(
            binding: inventory.binding,
            sampledAt: sampledAt,
            risk: action.isDestructive ? .elevated : .standard,
            targets: [
                .init(
                    kind: .registry,
                    id: action.endpoint.rawValue,
                    state: action.account.rawValue
                )
            ],
            dependencies: [],
            running: false,
            inUse: false,
            force: false,
            irreversible: action.isDestructive,
            dataLossRisk: false,
            recoveryGuidance: action.recoveryGuidance
        )
    }

    private func verify(
        _ plan: LocalRegistryActionPlan,
        result: LocalProcessResult,
        sampledAt: Date
    ) async -> LocalRuntimeActionVerification {
        do {
            let inventory = try await capture(
                sampledAt: sampledAt,
                timeoutSeconds: plan.request.timeoutSeconds
            )
            let satisfied = try postcondition(plan.request.action, inventory: inventory)
            let failure = LocalRuntimeActionFailure.commandFailed(
                exitStatus: result.terminationStatus
            )
            guard result.terminationReason == .exit, result.terminationStatus == 0 else {
                return satisfied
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

    private func postcondition(
        _ action: LocalRegistryAction,
        inventory: LocalRuntimeResourceInventory
    ) throws -> Bool {
        let registries = try inventory.registries.requireAvailable()
        switch action {
        case .login(let options):
            return registries.contains {
                $0.endpoint == options.endpoint && $0.account == options.account
            }
        case .logout(let identity):
            return !registries.contains {
                $0.endpoint == identity.endpoint && $0.account == identity.account
            }
        }
    }

    private func unknown(
        _ plan: LocalRegistryActionPlan,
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
            guard inventory.binding.service.state == .running,
                  inventory.registries.availability == .available else {
                throw LocalRuntimeActionFailure.truthUnavailable
            }
            return inventory
        } catch let failure as LocalRuntimeActionFailure {
            throw failure
        } catch {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
    }

    private func confirm(
        _ plan: LocalRegistryActionPlan,
        confirmation: LocalRegistryActionConfirmation,
        now: Date
    ) async throws {
        do {
            try LocalRegistryActionConfirmation.validate(
                plan: plan,
                confirmation: confirmation,
                now: now
            )
        } catch let failure as LocalRuntimeActionFailure {
            try await appendRequiredAudit(
                registryAudit(.blocked, plan: plan, failure: failure)
            )
            throw failure
        }
    }

    private func makeOutcome(
        plan: LocalRegistryActionPlan,
        result: LocalProcessResult?,
        verification: LocalRuntimeActionVerification,
        auditPersistenceFailed: Bool
    ) -> LocalRegistryActionOutcome {
        LocalRegistryActionOutcome(
            planID: plan.id,
            requestID: plan.request.id,
            processResult: result,
            verification: verification,
            auditPersistenceFailed: auditPersistenceFailed,
            history: .init(
                action: plan.request.action.auditLabel,
                endpoint: plan.request.action.endpoint.rawValue,
                account: plan.request.action.account.rawValue,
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
        do { try await auditStore.appendAudit(record) }
        catch { throw LocalRuntimeActionFailure.auditPersistenceFailed }
    }
}

private extension LocalRegistryAction {
    var isDestructive: Bool {
        if case .logout = self { return true }
        return false
    }

    var recoveryGuidance: String {
        switch self {
        case .login: "Log out from the same endpoint if the credential is no longer needed."
        case .logout: "Log in again with a new one-time secret."
        }
    }
}

private enum RegistryAuditPhase { case prepared, confirmed, blocked, started }

private func registryAudit(
    _ phase: RegistryAuditPhase,
    plan: LocalRegistryActionPlan,
    failure: LocalRuntimeActionFailure? = nil
) -> AuditRecord {
    let kind: AuditKind = switch phase {
    case .prepared: .localRuntimeMutationPrepared
    case .confirmed: .localRuntimeMutationConfirmed
    case .blocked: .localRuntimeMutationBlocked
    case .started: .localRuntimeMutationStarted
    }
    var details = registryDetails(plan)
    details["affectedCount"] = String(plan.impact.affectedCount)
    if let failure { details["failureCode"] = failure.auditCode }
    return AuditRecord(
        kind: kind,
        outcome: phase == .blocked ? .blocked : .success,
        summary: "Local registry mutation",
        details: details
    )
}

private func registryTerminalAudit(
    _ outcome: LocalRegistryActionOutcome,
    plan: LocalRegistryActionPlan
) -> AuditRecord {
    let verified: Bool
    if case .verified = outcome.verification { verified = true } else { verified = false }
    var details = registryDetails(plan)
    details["verification"] = outcome.verification.auditLabel
    if let result = outcome.processResult {
        details["exitStatus"] = String(result.terminationStatus)
    }
    if let failure = outcome.verification.failure {
        details["failureCode"] = failure.auditCode
    }
    return AuditRecord(
        kind: verified ? .localRuntimeMutationSucceeded : .localRuntimeMutationFailed,
        outcome: verified ? .success : outcome.verification.auditOutcome,
        summary: "Local registry mutation",
        details: details
    )
}

private func registryDetails(
    _ plan: LocalRegistryActionPlan
) -> [String: String] {
    [
        "planID": plan.id.uuidString,
        "requestID": plan.request.id.uuidString,
        "action": plan.request.action.auditLabel,
        "endpoint": plan.request.action.endpoint.rawValue,
        "account": plan.request.action.account.rawValue
    ]
}
