import Foundation

public actor AppleContainerImageActionCoordinator {
    private let truth: any LocalRuntimeTruthReading
    private let executor: any LocalRuntimeImageActionExecuting
    private let buildReadiness: any LocalRuntimeImageBuildReadinessProviding
    private let pruneTruth: any LocalRuntimeImagePruneTruthProviding
    private let referenceResolver: any LocalRuntimeImageReferenceResolving
    let auditStore: any LocalRuntimeAuditStoring
    private let adapter: AppleContainerImageActionAdapter
    var activeRequestIDs: Set<UUID> = []

    public init(
        truth: any LocalRuntimeTruthReading,
        executor: any LocalRuntimeImageActionExecuting = AppleContainerImageActionService(),
        buildReadiness: any LocalRuntimeImageBuildReadinessProviding = SystemLocalRuntimeImageBuildReadinessProvider(),
        pruneTruth: any LocalRuntimeImagePruneTruthProviding = SystemLocalRuntimeImagePruneTruthProvider(),
        referenceResolver: any LocalRuntimeImageReferenceResolving = SystemLocalRuntimeImageReferenceResolver(),
        auditStore: any LocalRuntimeAuditStoring,
        adapter: AppleContainerImageActionAdapter = AppleContainerImageActionAdapter()
    ) {
        self.truth = truth
        self.executor = executor
        self.buildReadiness = buildReadiness
        self.pruneTruth = pruneTruth
        self.referenceResolver = referenceResolver
        self.auditStore = auditStore
        self.adapter = adapter
    }

    public func prepare(
        intent: LocalRuntimeImageActionIntent,
        sampledAt: Date = Date()
    ) async throws -> LocalRuntimeImageActionPlan {
        try begin(intent.id)
        defer { activeRequestIDs.remove(intent.id) }
        let inventory = try await capture(
            sampledAt: sampledAt,
            timeoutSeconds: intent.timeoutSeconds
        )
        guard inventory.binding == intent.expectedBinding else {
            throw LocalRuntimeActionFailure.stateDrift
        }
        let action = try await resolve(
            rebind(intent.action, inventory: inventory),
            binding: inventory.binding,
            timeoutSeconds: intent.timeoutSeconds
        )
        let pruneTargets = try imagePruneTargets(
            action: action,
            inventory: inventory
        )
        let request = try LocalRuntimeImageActionRequest(
            id: intent.id,
            executableURL: inventory.binding.binary.executableURL,
            binding: inventory.binding,
            action: action,
            baselineSampledAt: baselineSampledAt(action, inventory: inventory),
            timeoutSeconds: intent.timeoutSeconds
        )
        let readiness = try await imageBuildReadiness(
            action: action,
            binding: inventory.binding,
            timeoutSeconds: intent.timeoutSeconds
        )
        let plan = LocalRuntimeImageActionPlan(
            id: UUID(),
            request: request,
            impact: try impact(
                action,
                inventory: inventory,
                buildReadiness: readiness,
                pruneTargets: pruneTargets,
                sampledAt: sampledAt
            ),
            preview: try preview(request),
            buildReadiness: readiness,
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
        try await appendRequiredAudit(imageAudit(.prepared, plan: plan))
        return plan
    }

    public func execute(
        plan: LocalRuntimeImageActionPlan,
        confirmation: LocalRuntimeImageActionConfirmation,
        revalidationSampledAt: Date = Date(),
        verificationSampledAt: Date = Date(),
        onEvent: @escaping @Sendable (LocalProcessStreamEvent) async -> Void = { _ in }
    ) async throws -> LocalRuntimeImageActionOutcome {
        try await confirm(plan, confirmation: confirmation, now: revalidationSampledAt)
        try begin(plan.request.id)
        defer { activeRequestIDs.remove(plan.request.id) }
        do {
            try await revalidate(plan, sampledAt: revalidationSampledAt)
        } catch {
            try await appendRequiredAudit(
                imageAudit(.blocked, plan: plan, failure: .stateDrift)
            )
            throw LocalRuntimeActionFailure.stateDrift
        }
        try await appendRequiredAudit(imageAudit(.confirmed, plan: plan))
        try await appendRequiredAudit(imageAudit(.started, plan: plan))
        let execution = await perform(
            plan,
            sampledAt: verificationSampledAt,
            onEvent: onEvent
        )
        let outcome = LocalRuntimeImageActionOutcome(
            planID: plan.id,
            requestID: plan.request.id,
            processResult: execution.result?.summary,
            verification: execution.verification,
            auditPersistenceFailed: false
        )
        do {
            try await auditStore.appendAudit(imageTerminalAudit(outcome, plan: plan))
            return outcome
        } catch {
            return LocalRuntimeImageActionOutcome(
                planID: outcome.planID,
                requestID: outcome.requestID,
                processResult: outcome.processResult,
                verification: outcome.verification,
                auditPersistenceFailed: true
            )
        }
    }

    private func perform(
        _ plan: LocalRuntimeImageActionPlan,
        sampledAt: Date,
        onEvent: @escaping @Sendable (LocalProcessStreamEvent) async -> Void
    ) async -> (
        result: LocalRuntimeImageExecutionResult?,
        verification: LocalRuntimeActionVerification
    ) {
        do {
            let result = try await executor.execute(
                plan.request,
                onEvent: onEvent
            )
            let verification = await verify(
                plan,
                result: result,
                sampledAt: sampledAt
            )
            return (result, verification)
        } catch let failure as LocalRuntimeActionExecutionFailure {
            if failure.dispatchState == .notDispatched {
                return (nil, .notDispatched(failure.failure))
            }
            return (
                nil,
                await unknown(plan, failure: failure.failure, sampledAt: sampledAt)
            )
        } catch {
            return (
                nil,
                await unknown(plan, failure: .localProcess(.ioFailure), sampledAt: sampledAt)
            )
        }
    }

    private func revalidate(
        _ plan: LocalRuntimeImageActionPlan,
        sampledAt: Date
    ) async throws {
        let inventory = try await capture(
            sampledAt: sampledAt,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        guard inventory.binding == plan.request.binding else {
            throw LocalRuntimeActionFailure.stateDrift
        }
        let action = try await resolve(
            rebind(plan.request.action, inventory: inventory),
            binding: inventory.binding,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        let pruneTargets = try imagePruneTargets(
            action: action,
            inventory: inventory
        )
        let request = try LocalRuntimeImageActionRequest(
            id: plan.request.id,
            executableURL: inventory.binding.binary.executableURL,
            binding: inventory.binding,
            action: action,
            baselineSampledAt: baselineSampledAt(action, inventory: inventory),
            timeoutSeconds: plan.request.timeoutSeconds
        )
        let readiness = try await imageBuildReadiness(
            action: action,
            binding: inventory.binding,
            timeoutSeconds: plan.request.timeoutSeconds
        )
        let impact = try impact(
            action,
            inventory: inventory,
            buildReadiness: readiness,
            pruneTargets: pruneTargets,
            sampledAt: sampledAt
        )
        guard try preview(request) == plan.preview,
              readiness == plan.buildReadiness,
              plan.impact.matchesCurrent(impact) else {
            throw LocalRuntimeActionFailure.stateDrift
        }
    }

    private func rebind(
        _ action: LocalRuntimeImageAction,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalRuntimeImageAction {
        let images = try inventory.images.requireAvailable()
        switch action {
        case .pull(let reference, let platform, let registry):
            try registry.validate(inventory: inventory)
            return .pull(reference: reference, platform: platform, registry: registry)
        case .build(let old, let tag, let platform, let noCache):
            let fresh = try LocalImageBuildContext(
                contextURL: old.contextURL,
                dockerfileURL: old.dockerfileURL,
                maximumBytes: old.maximumBytes,
                maximumFiles: old.maximumFiles
            )
            guard fresh.identity == old.identity else {
                throw LocalRuntimeActionFailure.stateDrift
            }
            return .build(
                context: fresh,
                tag: tag,
                platform: platform,
                noCache: noCache
            )
        case .tag(let identity, let target):
            return .tag(try image(identity, in: images, inventory: inventory), target: target)
        case .push(let identity, let registry):
            try registry.validate(inventory: inventory)
            return .push(try image(identity, in: images, inventory: inventory), registry: registry)
        case .delete(let identity, let force):
            return .delete(try image(identity, in: images, inventory: inventory), force: force)
        case .prune(let allUnused):
            return .prune(allUnused: allUnused)
        }
    }

    private func resolve(
        _ action: LocalRuntimeImageAction,
        binding: AppleContainerRuntimeBinding,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeImageAction {
        guard case .tag(let identity, let target) = action else { return action }
        return .tag(
            identity,
            target: try await referenceResolver.resolveTagTarget(
                target,
                binding: binding,
                timeoutSeconds: timeoutSeconds
            )
        )
    }

    private func image(
        _ identity: LocalImageIdentity,
        in images: [LocalImageSummary],
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalImageIdentity {
        guard let value = images.first(where: {
            $0.reference == identity.reference && $0.digest == identity.digest
        }), let sampledAt = inventory.images.provenance?.sampledAt else {
            throw LocalRuntimeActionFailure.requestStale
        }
        return try LocalImageIdentity(
            binding: inventory.binding,
            sampledAt: sampledAt,
            reference: value.reference,
            digest: value.digest
        )
    }

    private func baselineSampledAt(
        _ action: LocalRuntimeImageAction,
        inventory: LocalRuntimeResourceInventory
    ) -> Date {
        switch action {
        case .tag(let identity, _), .push(let identity, _), .delete(let identity, _):
            identity.sampledAt
        case .pull, .build, .prune:
            inventory.images.provenance?.sampledAt ?? inventory.attemptedAt
        }
    }

    private func impact(
        _ action: LocalRuntimeImageAction,
        inventory: LocalRuntimeResourceInventory,
        buildReadiness: LocalRuntimeImageBuildReadiness?,
        pruneTargets: [LocalRuntimeActionImpactObject],
        sampledAt: Date
    ) throws -> LocalRuntimeActionImpact {
        let containers = try inventory.containers.requireAvailable()
        let images = try inventory.images.requireAvailable()
        let target = action.target(images: images)
        var dependencies = target.map { target in
            containers.filter { $0.imageReference == target.reference.rawValue }.map {
                LocalRuntimeActionImpactObject(
                    kind: .container,
                    id: $0.id.rawValue,
                    state: $0.state.rawValue
                )
            }
        } ?? []
        if case .prune = action {
            let pruneTargetIDs = Set(pruneTargets.map(\.id))
            dependencies.append(contentsOf: containers.filter {
                pruneTargetIDs.contains($0.imageReference)
            }.map {
                .init(
                    kind: .container,
                    id: $0.id.rawValue,
                    state: $0.state.rawValue
                )
            })
            if pruneTargets.contains(where: { localRuntimeInfrastructureImage($0.id) }) {
                dependencies.append(
                    .init(
                        kind: .service,
                        id: "com.apple.container.apiserver",
                        state: inventory.binding.service.state.rawValue
                    )
                )
            }
        }
        if let buildReadiness {
            dependencies.append(
                .init(
                    kind: .image,
                    id: buildReadiness.builder.storedReference.rawValue,
                    state: buildReadiness.builder.indexDigest
                )
            )
            dependencies.append(contentsOf: buildReadiness.baseImages.map {
                .init(
                    kind: .image,
                    id: $0.storedReference.rawValue,
                    state: $0.indexDigest
                )
            })
        }
        let targets = target.map {
            [LocalRuntimeActionImpactObject(
                kind: .image,
                id: $0.reference.rawValue,
                state: $0.digest
            )]
        } ?? action.prospectiveTargets(
            images: images,
            containers: containers,
            pruneTargets: pruneTargets
        )
        return LocalRuntimeActionImpact(
            binding: inventory.binding,
            sampledAt: sampledAt,
            risk: action.risk,
            targets: targets,
            dependencies: dependencies,
            running: dependencies.contains { $0.state == LocalContainerState.running.rawValue },
            inUse: !dependencies.isEmpty,
            force: action.force,
            irreversible: action.irreversible,
            dataLossRisk: action.irreversible,
            recoveryGuidance: action.guidance
        )
    }

    private func imagePruneTargets(
        action: LocalRuntimeImageAction,
        inventory: LocalRuntimeResourceInventory
    ) throws -> [LocalRuntimeActionImpactObject] {
        guard case .prune(let allUnused) = action else { return [] }
        return try pruneTruth.targets(
            binding: inventory.binding,
            allUnused: allUnused,
            containers: inventory.containers.requireAvailable()
        )
    }

    private func imageBuildReadiness(
        action: LocalRuntimeImageAction,
        binding: AppleContainerRuntimeBinding,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeImageBuildReadiness? {
        guard case .build(let context, _, let platform, _) = action else {
            return nil
        }
        return try await buildReadiness.capture(
            binding: binding,
            context: context,
            platform: platform,
            timeoutSeconds: timeoutSeconds
        )
    }

    private func verify(
        _ plan: LocalRuntimeImageActionPlan,
        result: LocalRuntimeImageExecutionResult,
        sampledAt: Date
    ) async -> LocalRuntimeActionVerification {
        if let failure = result.failure {
            return await unknown(plan, failure: .localProcess(failure), sampledAt: sampledAt)
        }
        do {
            let inventory = try await capture(
                sampledAt: sampledAt,
                timeoutSeconds: plan.request.timeoutSeconds
            )
            let satisfied = try localRuntimeImagePostTruthSatisfied(
                plan: plan,
                inventory: inventory,
                pruneTruth: pruneTruth
            )
            let failure = LocalRuntimeActionFailure.commandFailed(
                exitStatus: result.terminationStatus
            )
            guard result.terminationReason == .exit,
                  result.terminationStatus == 0 else {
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

    private func unknown(
        _ plan: LocalRuntimeImageActionPlan,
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

    private func preview(
        _ request: LocalRuntimeImageActionRequest
    ) throws -> LocalRuntimeActionCommandPreview {
        try localRuntimeImagePreview(request, adapter: adapter)
    }

    private func confirm(
        _ plan: LocalRuntimeImageActionPlan,
        confirmation: LocalRuntimeImageActionConfirmation,
        now: Date
    ) async throws {
        do {
            try LocalRuntimeImageActionConfirmation.validate(
                plan: plan,
                confirmation: confirmation,
                now: now
            )
        } catch let failure as LocalRuntimeActionFailure {
            try await appendRequiredAudit(
                imageAudit(.blocked, plan: plan, failure: failure)
            )
            throw failure
        }
    }

}
