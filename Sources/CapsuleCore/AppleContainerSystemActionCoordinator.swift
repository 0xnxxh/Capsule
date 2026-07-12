import Foundation

public struct LocalRuntimeSystemTruth: Equatable, Sendable {
    public let binding: AppleContainerRuntimeBinding
    public let sampledAt: Date
    public let inventory: LocalRuntimeResourceInventory

    public init(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        inventory: LocalRuntimeResourceInventory
    ) {
        self.binding = binding
        self.sampledAt = sampledAt
        self.inventory = inventory
    }

    var containers: [LocalRuntimeActionImpactObject] {
        inventory.containers.values.map {
            LocalRuntimeActionImpactObject(
                kind: .container,
                id: $0.id.rawValue,
                state: $0.state.rawValue
            )
        }.sorted { ($0.id, $0.state) < ($1.id, $1.state) }
    }
}

public protocol LocalRuntimeSystemTruthReading: Sendable {
    func capture(sampledAt: Date) async throws -> LocalRuntimeSystemTruth
}

public protocol LocalRuntimeSystemActionExecuting: Sendable {
    func execute(
        _ request: LocalRuntimeSystemActionRequest
    ) async throws -> LocalProcessResult
}

public struct LocalRuntimeSystemActionIntent: Equatable, Sendable {
    public let id: UUID
    public let expectedBinding: AppleContainerRuntimeBinding
    public let action: LocalRuntimeSystemAction
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        expectedBinding: AppleContainerRuntimeBinding,
        action: LocalRuntimeSystemAction,
        timeoutSeconds: Double
    ) throws {
        guard expectedBinding.surface.supports(action.capability),
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        self.id = id
        self.expectedBinding = expectedBinding
        self.action = action
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct LocalRuntimeSystemActionPlan: Equatable, Sendable {
    public let id: UUID
    public let request: LocalRuntimeSystemActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview
    public let readiness: LocalRuntimeSystemStartReadiness?
    public let preparedAt: Date
    public let expiresAt: Date
}

public struct LocalRuntimeSystemActionConfirmation: Equatable, Sendable {
    public let planID: UUID
    public let request: LocalRuntimeSystemActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview
    public let readiness: LocalRuntimeSystemStartReadiness?
    public let previewConfirmed: Bool
    public let elevatedConfirmed: Bool

    public init(
        plan: LocalRuntimeSystemActionPlan,
        previewConfirmed: Bool,
        elevatedConfirmed: Bool
    ) {
        planID = plan.id
        request = plan.request
        impact = plan.impact
        preview = plan.preview
        readiness = plan.readiness
        self.previewConfirmed = previewConfirmed
        self.elevatedConfirmed = elevatedConfirmed
    }
}

public struct LocalRuntimeSystemActionOutcome: Equatable, Sendable {
    public let planID: UUID
    public let requestID: UUID
    public let processResult: LocalProcessResult?
    public let verification: LocalRuntimeActionVerification
    public let auditPersistenceFailed: Bool
}

public actor AppleContainerSystemActionService: LocalRuntimeSystemActionExecuting {
    private let adapter: AppleContainerSystemActionAdapter
    private let runner: any LocalProcessRunning

    public init(
        adapter: AppleContainerSystemActionAdapter = AppleContainerSystemActionAdapter(),
        runner: any LocalProcessRunning = LocalProcessRunner()
    ) {
        self.adapter = adapter
        self.runner = runner
    }

    public func execute(
        _ request: LocalRuntimeSystemActionRequest
    ) async throws -> LocalProcessResult {
        guard !Task.isCancelled else {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(.cancelled),
                dispatchState: .notDispatched
            )
        }
        do {
            let expected = try adapter.render(request)
            let result = try await runner.execute(expected)
            guard result.requestID == request.id,
                  result.executableURL == expected.executableURL,
                  result.arguments == expected.arguments else {
                throw LocalRuntimeActionFailure.requestMismatch
            }
            return result
        } catch let failure as LocalRuntimeActionExecutionFailure {
            throw failure
        } catch let failure as LocalRuntimeActionFailure {
            throw LocalRuntimeActionExecutionFailure(
                failure: failure,
                dispatchState: .notDispatched
            )
        } catch let failure as LocalProcessFailure {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(failure),
                dispatchState: failure == .launchFailed
                    ? .notDispatched
                    : .outcomeUnknown
            )
        } catch {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(.ioFailure),
                dispatchState: .outcomeUnknown
            )
        }
    }

    public func cancelAll() async { await runner.cancelAll() }
}

public actor AppleContainerSystemActionCoordinator {
    private let truth: any LocalRuntimeSystemTruthReading
    private let readiness: any LocalRuntimeSystemStartReadinessProviding
    private let executor: any LocalRuntimeSystemActionExecuting
    private let auditStore: any LocalRuntimeAuditStoring
    private let adapter: AppleContainerSystemActionAdapter
    private var activeRequestIDs: Set<UUID> = []

    public init(
        truth: any LocalRuntimeSystemTruthReading,
        readiness: any LocalRuntimeSystemStartReadinessProviding,
        executor: any LocalRuntimeSystemActionExecuting = AppleContainerSystemActionService(),
        auditStore: any LocalRuntimeAuditStoring,
        adapter: AppleContainerSystemActionAdapter = AppleContainerSystemActionAdapter()
    ) {
        self.truth = truth
        self.readiness = readiness
        self.executor = executor
        self.auditStore = auditStore
        self.adapter = adapter
    }

    public func prepare(
        intent: LocalRuntimeSystemActionIntent,
        sampledAt: Date = Date()
    ) async throws -> LocalRuntimeSystemActionPlan {
        try begin(intent.id)
        defer { activeRequestIDs.remove(intent.id) }
        let current = try await truth.capture(sampledAt: sampledAt)
        guard current.binding == intent.expectedBinding else {
            throw LocalRuntimeActionFailure.stateDrift
        }
        let request = try LocalRuntimeSystemActionRequest(
            id: intent.id,
            executableURL: current.binding.binary.executableURL,
            binding: current.binding,
            action: intent.action,
            timeoutSeconds: intent.timeoutSeconds
        )
        let readinessValue = try startReadiness(
            action: intent.action,
            binding: current.binding
        )
        let process = try adapter.render(request)
        let plan = LocalRuntimeSystemActionPlan(
            id: UUID(),
            request: request,
            impact: impact(action: intent.action, truth: current),
            preview: .init(
                executableURL: process.executableURL,
                arguments: process.arguments
            ),
            readiness: readinessValue,
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
        try await appendRequiredAudit(systemAudit(.prepared, plan: plan))
        return plan
    }

    public func execute(
        plan: LocalRuntimeSystemActionPlan,
        confirmation: LocalRuntimeSystemActionConfirmation,
        revalidationSampledAt: Date = Date(),
        verificationSampledAt: Date = Date()
    ) async throws -> LocalRuntimeSystemActionOutcome {
        try await confirm(plan, confirmation: confirmation, now: revalidationSampledAt)
        try begin(plan.request.id)
        defer { activeRequestIDs.remove(plan.request.id) }
        do {
            try await revalidate(plan, sampledAt: revalidationSampledAt)
        } catch {
            try await appendRequiredAudit(
                systemAudit(.blocked, plan: plan, failure: .stateDrift)
            )
            throw LocalRuntimeActionFailure.stateDrift
        }
        try await appendRequiredAudit(systemAudit(.confirmed, plan: plan))
        try await appendRequiredAudit(systemAudit(.started, plan: plan))
        let execution = await perform(plan, sampledAt: verificationSampledAt)
        let outcome = LocalRuntimeSystemActionOutcome(
            planID: plan.id,
            requestID: plan.request.id,
            processResult: execution.result,
            verification: execution.verification,
            auditPersistenceFailed: false
        )
        do {
            try await auditStore.appendAudit(systemTerminalAudit(outcome, plan: plan))
            return outcome
        } catch {
            return LocalRuntimeSystemActionOutcome(
                planID: outcome.planID,
                requestID: outcome.requestID,
                processResult: outcome.processResult,
                verification: outcome.verification,
                auditPersistenceFailed: true
            )
        }
    }

    private func perform(
        _ plan: LocalRuntimeSystemActionPlan,
        sampledAt: Date
    ) async -> (
        result: LocalProcessResult?,
        verification: LocalRuntimeActionVerification
    ) {
        do {
            let result = try await executor.execute(plan.request)
            let verification = await verify(plan, result: result, sampledAt: sampledAt)
            return (result, verification)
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
        _ plan: LocalRuntimeSystemActionPlan,
        sampledAt: Date
    ) async throws {
        let current = try await truth.capture(sampledAt: sampledAt)
        guard current.binding == plan.request.binding else {
            throw LocalRuntimeActionFailure.stateDrift
        }
        let request = try LocalRuntimeSystemActionRequest(
            id: plan.request.id,
            executableURL: current.binding.binary.executableURL,
            binding: current.binding,
            action: plan.request.action,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        let readinessValue = try startReadiness(
            action: request.action,
            binding: request.binding
        )
        let process = try adapter.render(request)
        guard process.arguments == plan.preview.arguments,
              readinessValue == plan.readiness,
              impact(action: request.action, truth: current).matchesSystem(
                plan.impact
              ) else {
            throw LocalRuntimeActionFailure.stateDrift
        }
    }

    private func verify(
        _ plan: LocalRuntimeSystemActionPlan,
        result: LocalProcessResult,
        sampledAt: Date
    ) async -> LocalRuntimeActionVerification {
        do {
            let current = try await truth.capture(sampledAt: sampledAt)
            let satisfied: Bool = switch plan.request.action {
            case .start: current.binding.service.state == .running
            case .stop: current.binding.service.state != .running
            }
            let failure = LocalRuntimeActionFailure.commandFailed(
                exitStatus: result.terminationStatus
            )
            guard result.terminationReason == .exit,
                  result.terminationStatus == 0 else {
                return satisfied
                    ? .partialApplication(current.inventory, failure)
                    : .executedUnconfirmed(current.inventory, failure)
            }
            return satisfied
                ? .verified(current.inventory)
                : .executedUnconfirmed(
                    current.inventory,
                    .postActionVerificationFailed
                )
        } catch {
            return .executedUnconfirmed(nil, .truthUnavailable)
        }
    }

    private func unknown(
        _ plan: LocalRuntimeSystemActionPlan,
        failure: LocalRuntimeActionFailure,
        sampledAt: Date
    ) async -> LocalRuntimeActionVerification {
        let current = try? await truth.capture(sampledAt: sampledAt)
        return .outcomeUnknown(current?.inventory, failure)
    }

    private func startReadiness(
        action: LocalRuntimeSystemAction,
        binding: AppleContainerRuntimeBinding
    ) throws -> LocalRuntimeSystemStartReadiness? {
        guard case .start(_, let roots) = action else { return nil }
        return try readiness.capture(binding: binding, roots: roots)
    }

    private func impact(
        action: LocalRuntimeSystemAction,
        truth: LocalRuntimeSystemTruth
    ) -> LocalRuntimeActionImpact {
        let serviceTarget = LocalRuntimeActionImpactObject(
            kind: .service,
            id: "com.apple.container.apiserver",
            state: truth.binding.service.state.rawValue
        )
        let dependencies = action == .stop ? truth.containers : []
        return LocalRuntimeActionImpact(
            binding: truth.binding,
            sampledAt: truth.sampledAt,
            risk: .elevated,
            targets: [serviceTarget] + dependencies,
            dependencies: dependencies,
            running: truth.binding.service.state == .running,
            inUse: !dependencies.isEmpty,
            force: false,
            irreversible: false,
            dataLossRisk: false,
            recoveryGuidance: "Restore the original service state explicitly."
        )
    }

    private func confirm(
        _ plan: LocalRuntimeSystemActionPlan,
        confirmation: LocalRuntimeSystemActionConfirmation,
        now: Date
    ) async throws {
        do {
            guard now <= plan.expiresAt,
                  confirmation.planID == plan.id,
                  confirmation.request == plan.request,
                  confirmation.impact == plan.impact,
                  confirmation.preview == plan.preview,
                  confirmation.readiness == plan.readiness else {
                throw LocalRuntimeActionFailure.confirmationMismatch
            }
            guard confirmation.previewConfirmed,
                  confirmation.elevatedConfirmed else {
                throw LocalRuntimeActionFailure.confirmationRequired
            }
        } catch let failure as LocalRuntimeActionFailure {
            try await appendRequiredAudit(
                systemAudit(.blocked, plan: plan, failure: failure)
            )
            throw failure
        }
    }

    private func begin(_ id: UUID) throws {
        guard activeRequestIDs.insert(id).inserted else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
    }

    private func appendRequiredAudit(_ record: AuditRecord) async throws {
        do { try await auditStore.appendAudit(record) } catch {
            throw LocalRuntimeActionFailure.auditPersistenceFailed
        }
    }
}

private extension LocalRuntimeActionImpact {
    func matchesSystem(_ other: Self) -> Bool {
        binding == other.binding
            && risk == other.risk
            && targets == other.targets
            && dependencies == other.dependencies
            && running == other.running
            && inUse == other.inUse
    }
}

private enum SystemAuditPhase { case prepared, confirmed, blocked, started }

private func systemAudit(
    _ phase: SystemAuditPhase,
    plan: LocalRuntimeSystemActionPlan,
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
    if let readiness = plan.readiness {
        details["initImage"] = readiness.initImageReference.rawValue
        details["manifestDigest"] = readiness.manifestDigest
    }
    if let failure { details["failureCode"] = failure.auditCode }
    return AuditRecord(
        kind: kind,
        outcome: phase == .blocked ? .blocked : .success,
        summary: "Local system mutation",
        details: details
    )
}

private func systemTerminalAudit(
    _ outcome: LocalRuntimeSystemActionOutcome,
    plan: LocalRuntimeSystemActionPlan
) -> AuditRecord {
    let verified: Bool
    if case .verified = outcome.verification { verified = true } else { verified = false }
    return AuditRecord(
        kind: verified
            ? .localRuntimeMutationSucceeded
            : .localRuntimeMutationFailed,
        outcome: verified ? .success : .failure,
        summary: "Local system mutation",
        details: [
            "planID": plan.id.uuidString,
            "requestID": outcome.requestID.uuidString,
            "action": plan.request.action.auditLabel
        ]
    )
}

private extension LocalRuntimeSystemAction {
    var auditLabel: String {
        switch self {
        case .start: "systemStart"
        case .stop: "systemStop"
        }
    }
}
