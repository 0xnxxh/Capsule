import CapsuleCore
import Foundation

extension AppModel {
    func startLocalRuntimePreparation() {
        guard ensureWritable(), localRuntimeOperationTask == nil else { return }
        localRuntimeUpdate = .preparing
        localRuntimeAuditPersistenceFailed = false
        localRuntimeOperationTask = Task { [weak self] in
            guard let self else { return }
            await prepareLocalRuntimeUpdate()
            localRuntimeOperationTask = nil
        }
    }

    func startLocalRuntimeExecution(
        plan: RuntimeUpdatePlan,
        previewConfirmed: Bool,
        interruptionConfirmed: Bool,
        administratorAuthorizationAcknowledged: Bool
    ) {
        guard ensureWritable(), localRuntimeOperationTask == nil else { return }
        guard case .reviewing(let currentPlan) = localRuntimeUpdate,
              currentPlan == plan else {
            localRuntimeUpdate = .failed(
                plan,
                .runtime(.confirmationMismatch)
            )
            return
        }
        let confirmation = RuntimeUpdateConfirmation(
            plan: plan,
            previewConfirmed: previewConfirmed,
            interruptionConfirmed: interruptionConfirmed,
            administratorAuthorizationAcknowledged: administratorAuthorizationAcknowledged
        )
        localRuntimeUpdate = .executing(plan)
        localRuntimeOperationTask = Task { [weak self] in
            guard let self else { return }
            await executeLocalRuntimeUpdate(plan: plan, confirmation: confirmation)
            localRuntimeOperationTask = nil
        }
    }

    func dismissLocalRuntimeUpdate() {
        guard localRuntimeOperationTask == nil else { return }
        localRuntimeUpdate = .idle
        localRuntimeAuditPersistenceFailed = false
    }

    func cancelLocalRuntimeOperation() async {
        guard let task = localRuntimeOperationTask else { return }
        task.cancel()
        await task.value
    }

    private func prepareLocalRuntimeUpdate() async {
        do {
            let plan = try await localRuntimeDependencies.versionManager.prepare()
            try await store.appendAudit(RuntimeUpdateAudit.prepared(plan))
            await reload()
            localRuntimeUpdate = .reviewing(plan)
        } catch let failure as RuntimeUpdateFailure {
            localRuntimeUpdate = .failed(nil, .runtime(failure))
        } catch {
            localRuntimeUpdate = .failed(nil, .auditPersistence)
            show(error)
        }
    }

    private func executeLocalRuntimeUpdate(
        plan: RuntimeUpdatePlan,
        confirmation: RuntimeUpdateConfirmation
    ) async {
        let executionDate = Date()
        do {
            try plan.validateExecutionTime(executionDate)
            try RuntimeUpdateConfirmation.validate(
                plan: plan,
                confirmation: confirmation
            )
        } catch let failure as RuntimeUpdateFailure {
            await appendBlockedAudit(plan: plan, failure: failure)
            localRuntimeUpdate = .failed(plan, .runtime(failure))
            return
        } catch {
            localRuntimeUpdate = .failed(plan, .unexpected)
            return
        }
        do {
            try await store.appendAudit(
                RuntimeUpdateAudit.confirmed(plan, at: executionDate)
            )
        } catch {
            localRuntimeUpdate = .failed(plan, .auditPersistence)
            show(error)
            return
        }
        do {
            let outcome = try await localRuntimeDependencies.versionManager.execute(
                plan: plan,
                confirmation: confirmation,
                now: executionDate
            )
            projectDiscovery(from: outcome)
            do {
                try await store.appendAudit(RuntimeUpdateAudit.outcome(outcome, at: Date()))
                await reload()
            } catch {
                localRuntimeAuditPersistenceFailed = true
                show(error)
            }
            localRuntimeUpdate = .finished(plan, outcome)
        } catch let failure as RuntimeUpdateFailure {
            await appendBlockedAudit(plan: plan, failure: failure)
            localRuntimeUpdate = .failed(plan, .runtime(failure))
        } catch {
            localRuntimeUpdate = .failed(plan, .unexpected)
            show(error)
        }
    }

    private func appendBlockedAudit(
        plan: RuntimeUpdatePlan,
        failure: RuntimeUpdateFailure
    ) async {
        do {
            try await store.appendAudit(
                RuntimeUpdateAudit.blocked(plan, failure: failure, at: Date())
            )
            await reload()
        } catch {
            localRuntimeAuditPersistenceFailed = true
            show(error)
        }
    }

    private func projectDiscovery(from outcome: RuntimeUpdateOutcome) {
        let observation: RuntimePostUpdateObservation? = switch outcome.verification {
        case .verified(let value), .partialUpdate(let value),
             .executedUnconfirmed(let value, _): value
        case .notDispatched, .outcomeUnknown: nil
        }
        if let observation {
            localRuntimeDiscovery = .loaded(observation.environment.discovery)
        }
    }

    func runLocalRuntimeUISmoke() async {
        guard localRuntimeDependencies.runsUISmoke,
              let outputURL = localRuntimeDependencies.uiSmokeOutputURL else {
            return
        }
        await refreshLocalRuntime()
        let gate7Inventory: LocalRuntimeResourceInventory? = if case .loaded(let value) = localRuntimeResources {
            value
        } else {
            nil
        }
        let gate7DashboardAvailable = localRuntimeDashboard != nil
        do {
            try localRuntimeDependencies.prepareUISmokeUpdate?()
        } catch {
            try? writeLocalRuntimeUISmoke(
                outputURL: outputURL,
                result: "fixtureTransitionFailed",
                plan: nil,
                outcome: nil,
                gate7Inventory: gate7Inventory,
                gate7DashboardAvailable: gate7DashboardAvailable
            )
            return
        }
        await prepareLocalRuntimeUpdate()
        guard case .reviewing(let plan) = localRuntimeUpdate else {
            try? writeLocalRuntimeUISmoke(
                outputURL: outputURL,
                result: "prepareFailed",
                plan: nil,
                outcome: nil,
                gate7Inventory: gate7Inventory,
                gate7DashboardAvailable: gate7DashboardAvailable
            )
            return
        }
        let confirmation = RuntimeUpdateConfirmation(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: true,
            administratorAuthorizationAcknowledged: true
        )
        localRuntimeUpdate = .executing(plan)
        await executeLocalRuntimeUpdate(plan: plan, confirmation: confirmation)
        await refreshLocalRuntime()
        let outcome: RuntimeUpdateOutcome? = if case .finished(_, let value) = localRuntimeUpdate {
            value
        } else {
            nil
        }
        try? await Task.sleep(for: .milliseconds(500))
        try? writeLocalRuntimeUISmoke(
            outputURL: outputURL,
            result: outcome?.verification.uiSmokeResult ?? "executionFailed",
            plan: plan,
            outcome: outcome,
            gate7Inventory: gate7Inventory,
            gate7DashboardAvailable: gate7DashboardAvailable
        )
    }

    private func writeLocalRuntimeUISmoke(
        outputURL: URL,
        result: String,
        plan: RuntimeUpdatePlan?,
        outcome: RuntimeUpdateOutcome?,
        gate7Inventory: LocalRuntimeResourceInventory? = nil,
        gate7DashboardAvailable: Bool? = nil
    ) throws {
        let snapshot: LocalRuntimeDiscoverySnapshot? = if case .loaded(let value) = localRuntimeDiscovery {
            value
        } else {
            nil
        }
        let inventory: LocalRuntimeResourceInventory? = if case .loaded(let value) = localRuntimeResources {
            value
        } else {
            nil
        }
        let payload: [String: Any] = [
            "fixture": localRuntimeDependencies.isFixture,
            "result": result,
            "currentVersion": snapshot?.installedVersion?.description ?? "unknown",
            "service": snapshot?.serviceState.state.rawValue ?? "unknown",
            "targetVersion": plan?.releaseSource.version.description ?? "unknown",
            "installerPresented": outcome?.handoff != nil,
            "auditPersistenceFailed": localRuntimeAuditPersistenceFailed,
            "coreExecutable": inventory?.binding.binary.executableURL.path ?? "unknown",
            "coreFileSystemIdentity": inventory?.binding.binary.fileSystemIdentifier ?? "unknown",
            "coreBinarySize": inventory?.binding.binary.sizeBytes ?? -1,
            "coreCLIVersion": inventory?.binding.surface.version.version.description ?? "unknown",
            "coreCLICommit": inventory?.binding.surface.version.commit ?? "unknown",
            "coreService": inventory?.binding.service.state.rawValue ?? "unknown",
            "containerAvailability": inventory?.containers.availability.uiSmokeValue ?? "unknown",
            "containerCount": inventory.map { resourceCount($0.containers) } ?? -1,
            "imageAvailability": inventory?.images.availability.uiSmokeValue ?? "unknown",
            "imageCount": inventory.map { resourceCount($0.images) } ?? -1,
            "volumeAvailability": gate7Inventory?.volumes.availability.uiSmokeValue ?? "unknown",
            "volumeCount": gate7Inventory.map { resourceCount($0.volumes) } ?? -1,
            "networkAvailability": gate7Inventory?.networks.availability.uiSmokeValue ?? "unknown",
            "networkCount": gate7Inventory.map { resourceCount($0.networks) } ?? -1,
            "registryAvailability": gate7Inventory?.registries.availability.uiSmokeValue ?? "unknown",
            "registryCount": gate7Inventory.map { resourceCount($0.registries) } ?? -1,
            "gate7Service": gate7Inventory?.binding.service.state.rawValue ?? "unknown",
            "dashboardAvailable": gate7DashboardAvailable ?? false
        ]
        try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            .write(to: outputURL, options: .atomic)
    }

    private func resourceCount<Value>(
        _ snapshot: LocalRuntimeResourceSnapshot<Value>
    ) -> Int where Value: Equatable & Sendable {
        snapshot.values.isEmpty
            ? snapshot.lastKnownValues?.count ?? 0
            : snapshot.values.count
    }
}

private extension LocalRuntimeDiscoverySnapshot {
    var installedVersion: AppleContainerVersion? {
        guard case .installed(let info) = versionState else { return nil }
        return info.version
    }
}

private extension RuntimeUpdateVerification {
    var uiSmokeResult: String {
        switch self {
        case .notDispatched: "notDispatched"
        case .verified: "verified"
        case .executedUnconfirmed: "executedUnconfirmed"
        case .partialUpdate: "partialUpdate"
        case .outcomeUnknown: "outcomeUnknown"
        }
    }
}

private extension LocalRuntimeResourceAvailability {
    var uiSmokeValue: String {
        switch self {
        case .available: "available"
        case .partial: "partial"
        case .unavailable: "unavailable"
        case .stale: "stale"
        case .lastKnown: "lastKnown"
        case .unknown: "unknown"
        }
    }
}
