import CapsuleCore
import Foundation

extension AppModel {
    var localRuntimeDashboard: LocalRuntimeDashboard? {
        localRuntimeResources.inventory.map(LocalRuntimeDashboard.init)
    }

    func revealLocalRuntimePathInFinder(_ path: String) {
        do { try TerminalSystemHandoff.revealLocalRuntimePath(path) }
        catch { show(error) }
    }

    func openLocalRuntimePathInTerminal(_ path: String) {
        do { try TerminalSystemHandoff.openLocalRuntimePathInTerminal(path) }
        catch { show(error) }
    }

    func refreshLocalRuntime() async {
        let previousDiscovery = localRuntimeDiscovery.snapshot
        let previousResources = localRuntimeResources.inventory
        localRuntimeDiscovery = .loading(previous: previousDiscovery)
        localRuntimeResources = .refreshing(previous: previousResources)
        let snapshot = await localRuntimeDependencies.discover()
        localRuntimeDiscovery = .loaded(snapshot)
        do {
            localRuntimeResources = .loaded(
                try await localRuntimeCoreDependencies.refresh(Date(), 30)
            )
        } catch let failure as LocalRuntimeActionFailure {
            localRuntimeResources = .failed(
                lastKnown: previousResources,
                failure: failure
            )
        } catch {
            localRuntimeResources = .failed(
                lastKnown: previousResources,
                failure: .truthUnavailable
            )
        }
    }

    func selectLocalRuntimeContainer(_ summary: LocalContainerSummary) {
        guard localRuntimeResourceTask == nil,
              case .loaded(let inventory) = localRuntimeResources,
              let sampledAt = inventory.containers.provenance?.sampledAt else {
            return
        }
        localRuntimeDetail = .loading(summary.id.rawValue)
        localRuntimeResourceTask = Task { [weak self] in
            guard let self else { return }
            defer { localRuntimeResourceTask = nil }
            do {
                let identity = try LocalContainerIdentity(
                    binding: inventory.binding,
                    sampledAt: sampledAt,
                    id: summary.id
                )
                let detail = try await localRuntimeCoreDependencies.inspectContainer(
                    identity,
                    Date(),
                    30
                )
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .container(detail)
            } catch let failure as LocalRuntimeActionFailure {
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .failed(failure)
            } catch {
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .failed(.truthUnavailable)
            }
        }
    }

    func selectLocalRuntimeImage(_ summary: LocalImageSummary) {
        guard localRuntimeResourceTask == nil,
              case .loaded(let inventory) = localRuntimeResources,
              let sampledAt = inventory.images.provenance?.sampledAt else {
            return
        }
        localRuntimeDetail = .loading(summary.reference.rawValue)
        localRuntimeResourceTask = Task { [weak self] in
            guard let self else { return }
            defer { localRuntimeResourceTask = nil }
            do {
                let identity = try LocalImageIdentity(
                    binding: inventory.binding,
                    sampledAt: sampledAt,
                    reference: summary.reference,
                    digest: summary.digest
                )
                let detail = try await localRuntimeCoreDependencies.inspectImage(
                    identity,
                    Date(),
                    30
                )
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .image(detail)
            } catch let failure as LocalRuntimeActionFailure {
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .failed(failure)
            } catch {
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .failed(.truthUnavailable)
            }
        }
    }

    func selectLocalRuntimeVolume(_ summary: LocalVolumeSummary) {
        guard localRuntimeResourceTask == nil,
              case .loaded(let inventory) = localRuntimeResources,
              let sampledAt = inventory.volumes.provenance?.sampledAt else { return }
        localRuntimeDetail = .loading(summary.id.rawValue)
        localRuntimeResourceTask = Task { [weak self] in
            guard let self else { return }
            defer { localRuntimeResourceTask = nil }
            do {
                let identity = try LocalVolumeIdentity(
                    binding: inventory.binding,
                    sampledAt: sampledAt,
                    id: summary.id
                )
                let detail = try await localRuntimeCoreDependencies.inspectVolume(
                    identity,
                    Date(),
                    30
                )
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .volume(detail)
            } catch let failure as LocalRuntimeActionFailure {
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .failed(failure)
            } catch {
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .failed(.truthUnavailable)
            }
        }
    }

    func selectLocalRuntimeNetwork(_ summary: LocalNetworkSummary) {
        guard localRuntimeResourceTask == nil,
              case .loaded(let inventory) = localRuntimeResources,
              let sampledAt = inventory.networks.provenance?.sampledAt else { return }
        localRuntimeDetail = .loading(summary.id.rawValue)
        localRuntimeResourceTask = Task { [weak self] in
            guard let self else { return }
            defer { localRuntimeResourceTask = nil }
            do {
                let identity = try LocalNetworkIdentity(
                    binding: inventory.binding,
                    sampledAt: sampledAt,
                    id: summary.id
                )
                let detail = try await localRuntimeCoreDependencies.inspectNetwork(
                    identity,
                    Date(),
                    30
                )
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .network(detail)
            } catch let failure as LocalRuntimeActionFailure {
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .failed(failure)
            } catch {
                guard !Task.isCancelled else { return }
                localRuntimeDetail = .failed(.truthUnavailable)
            }
        }
    }

    func refreshLocalRuntimeStats() async {
        guard case .loaded(let inventory) = localRuntimeResources,
              inventory.containers.availability == .available,
              let sampledAt = inventory.containers.provenance?.sampledAt else {
            return
        }
        do {
            let identities = try inventory.containers.values.map {
                try LocalContainerIdentity(
                    binding: inventory.binding,
                    sampledAt: sampledAt,
                    id: $0.id
                )
            }
            let request = try AppleContainerObservationRequest(
                executableURL: inventory.binding.binary.executableURL,
                binding: inventory.binding,
                operation: .stats(identities),
                sampledAt: Date(),
                timeoutSeconds: 30
            )
            localRuntimeStats = try await localRuntimeCoreDependencies.stats(request)
        } catch {
            localRuntimeStats = nil
            show(error)
        }
    }

    func startLocalRuntimeLogs(
        _ summary: LocalContainerSummary,
        follow: Bool = true,
        tail: Int = 500
    ) {
        guard localRuntimeLogTask == nil,
              case .loaded(let inventory) = localRuntimeResources,
              let sampledAt = inventory.containers.provenance?.sampledAt else {
            return
        }
        localRuntimeLogTask = Task { [weak self] in
            guard let self else { return }
            defer { localRuntimeLogTask = nil }
            do {
                let identity = try LocalContainerIdentity(
                    binding: inventory.binding,
                    sampledAt: sampledAt,
                    id: summary.id
                )
                let request = try AppleContainerObservationRequest(
                    executableURL: inventory.binding.binary.executableURL,
                    binding: inventory.binding,
                    operation: .logs(identity, boot: false, follow: follow, tail: tail),
                    sampledAt: Date(),
                    timeoutSeconds: 900
                )
                localRuntimeLogs = LocalRuntimeLogPresentation(
                    requestID: request.id,
                    containerID: summary.id
                )
                let coalescer = makeLocalRuntimeLogCoalescer(requestID: request.id)
                localRuntimeLogCoalescer = coalescer
                defer {
                    coalescer.cancel()
                    if localRuntimeLogCoalescer === coalescer {
                        localRuntimeLogCoalescer = nil
                    }
                }
                let session = try await localRuntimeCoreDependencies.logs(request)
                while let event = await session.nextEvent() {
                    coalescer.append(event)
                }
                let result = await session.result()
                guard localRuntimeLogs?.requestID == request.id else { return }
                coalescer.flushNow()
                localRuntimeLogs?.result = result
                localRuntimeLogs?.standardOutputBytes = result.standardOutputBytes
                localRuntimeLogs?.standardErrorBytes = result.standardErrorBytes
                localRuntimeLogs?.truncatedStreams = result.truncatedStreams
            } catch {
                guard !Task.isCancelled else { return }
                show(error)
            }
        }
    }

    func cancelLocalRuntimeLogs() async {
        guard let task = localRuntimeLogTask else { return }
        task.cancel()
        localRuntimeLogCoalescer?.cancel()
        await localRuntimeCoreDependencies.cancelAll()
        await task.value
        localRuntimeLogTask = nil
        localRuntimeLogCoalescer = nil
    }

    func prepareLocalRuntimeAction(_ intent: LocalRuntimeActionIntent) async {
        await prepareLocalRuntimeActionPlan(.container(intent))
    }

    func prepareLocalRuntimeAction(_ intent: LocalRuntimeImageActionIntent) async {
        await prepareLocalRuntimeActionPlan(.image(intent))
    }

    func prepareLocalRuntimeAction(_ intent: LocalRuntimeSystemActionIntent) async {
        await prepareLocalRuntimeActionPlan(.system(intent))
    }

    func startLocalRuntimeActionPreparation(_ intent: LocalRuntimeActionIntentState) {
        guard ensureWritable(), localRuntimeResourceTask == nil else { return }
        localRuntimeResourceTask = Task { [weak self] in
            guard let self else { return }
            defer { localRuntimeResourceTask = nil }
            await prepareLocalRuntimeActionPlan(intent)
        }
    }

    private func prepareLocalRuntimeActionPlan(
        _ intent: LocalRuntimeActionIntentState
    ) async {
        localRuntimeResourceAction = .preparing
        localRuntimeActionProgress = nil
        do {
            let plan: LocalRuntimeActionPlanState = switch intent {
            case .container(let value):
                .container(try await localRuntimeCoreDependencies.prepareContainer(
                    value,
                    Date()
                ))
            case .image(let value):
                .image(try await localRuntimeCoreDependencies.prepareImage(
                    value,
                    Date()
                ))
            case .system(let value):
                .system(try await localRuntimeCoreDependencies.prepareSystem(
                    value,
                    Date()
                ))
            case .resource(let value):
                .resource(try await localRuntimeCoreDependencies.prepareResource(
                    value,
                    Date()
                ))
            case .registry(let value):
                .registry(try await localRuntimeCoreDependencies.prepareRegistry(
                    value,
                    Date()
                ))
            }
            guard !Task.isCancelled else { return }
            localRuntimeResourceAction = .reviewing(plan)
        } catch let failure as LocalRuntimeActionFailure {
            guard !Task.isCancelled else { return }
            localRuntimeResourceAction = .failed(nil, failure)
        } catch {
            guard !Task.isCancelled else { return }
            localRuntimeResourceAction = .failed(nil, .truthUnavailable)
        }
    }

    func executeLocalRuntimeAction(
        _ plan: LocalRuntimeActionPlanState,
        elevatedConfirmed: Bool,
        registrySecret: OneShotRegistrySecret? = nil
    ) async {
        guard case .reviewing(let current) = localRuntimeResourceAction,
              current == plan else {
            localRuntimeResourceAction = .failed(plan, .confirmationMismatch)
            return
        }
        localRuntimeResourceAction = .executing(plan)
        localRuntimeActionProgress = LocalRuntimeActionProgress()
        let actionCoalescer = makeLocalRuntimeActionCoalescer()
        localRuntimeActionCoalescer = actionCoalescer
        defer {
            actionCoalescer.cancel()
            if localRuntimeActionCoalescer === actionCoalescer {
                localRuntimeActionCoalescer = nil
            }
        }
        do {
            let outcome: LocalRuntimeActionOutcomeState = switch plan {
            case .container(let value):
                .container(try await localRuntimeCoreDependencies.executeContainer(
                    value,
                    .init(
                        plan: value,
                        previewConfirmed: true,
                        elevatedConfirmed: elevatedConfirmed
                    ),
                    Date(),
                    Date()
                ))
            case .image(let value):
                .image(try await localRuntimeCoreDependencies.executeImage(
                    value,
                    .init(
                        plan: value,
                        previewConfirmed: true,
                        elevatedConfirmed: elevatedConfirmed
                    ),
                    Date(),
                    Date(),
                    { event in
                        await actionCoalescer.append(event)
                    }
                ))
            case .system(let value):
                .system(try await localRuntimeCoreDependencies.executeSystem(
                    value,
                    .init(
                        plan: value,
                        previewConfirmed: true,
                        elevatedConfirmed: elevatedConfirmed
                    ),
                    Date(),
                    Date()
                ))
            case .resource(let value):
                .resource(try await localRuntimeCoreDependencies.executeResource(
                    value,
                    .init(
                        plan: value,
                        previewConfirmed: true,
                        elevatedConfirmed: elevatedConfirmed
                    ),
                    Date(),
                    Date()
                ))
            case .registry(let value):
                .registry(try await localRuntimeCoreDependencies.executeRegistry(
                    value,
                    .init(
                        plan: value,
                        previewConfirmed: true,
                        elevatedConfirmed: elevatedConfirmed
                    ),
                    registrySecret,
                    Date(),
                    Date()
                ))
            }
            guard !Task.isCancelled else { return }
            actionCoalescer.flushNow()
            localRuntimeResourceAction = .finished(plan, outcome)
            projectLocalRuntimeInventory(from: outcome)
            await appendLocalRuntimeHistory(plan: plan, outcome: outcome)
        } catch let failure as LocalRuntimeActionFailure {
            guard !Task.isCancelled else { return }
            localRuntimeResourceAction = .failed(plan, failure)
        } catch {
            guard !Task.isCancelled else { return }
            localRuntimeResourceAction = .failed(plan, .truthUnavailable)
        }
    }

    func startLocalRuntimeActionExecution(
        _ plan: LocalRuntimeActionPlanState,
        elevatedConfirmed: Bool,
        registrySecret: OneShotRegistrySecret? = nil
    ) {
        guard ensureWritable(), localRuntimeResourceTask == nil else { return }
        localRuntimeResourceTask = Task { [weak self] in
            guard let self else { return }
            defer { localRuntimeResourceTask = nil }
            await executeLocalRuntimeAction(
                plan,
                elevatedConfirmed: elevatedConfirmed,
                registrySecret: registrySecret
            )
        }
    }

    func dismissLocalRuntimeResourceAction() {
        guard localRuntimeResourceTask == nil else { return }
        localRuntimeResourceAction = .idle
        localRuntimeActionProgress = nil
    }

    func cancelLocalRuntimeResources() async {
        localRuntimeResourceTask?.cancel()
        localRuntimeLogTask?.cancel()
        localRuntimeActionCoalescer?.cancel()
        localRuntimeLogCoalescer?.cancel()
        await localRuntimeCoreDependencies.cancelAll()
        await localRuntimeResourceTask?.value
        await localRuntimeLogTask?.value
        localRuntimeResourceTask = nil
        localRuntimeLogTask = nil
        if case .loading = localRuntimeDetail { localRuntimeDetail = .idle }
        if case .preparing = localRuntimeResourceAction {
            localRuntimeResourceAction = .failed(nil, .localProcess(.cancelled))
        } else if case .executing(let plan) = localRuntimeResourceAction {
            localRuntimeResourceAction = .failed(plan, .localProcess(.cancelled))
        }
    }

    private func makeLocalRuntimeLogCoalescer(
        requestID: UUID
    ) -> StreamPresentationCoalescer {
        StreamPresentationCoalescer { [weak self] batch in
            guard let self, localRuntimeLogs?.requestID == requestID else { return }
            localRuntimeLogs?.output = boundedLocalRuntimeOutput(
                localRuntimeLogs?.output ?? "",
                appending: batch.output
            )
            localRuntimeLogs?.truncatedStreams.formUnion(batch.truncatedStreams)
        }
    }

    private func makeLocalRuntimeActionCoalescer() -> StreamPresentationCoalescer {
        StreamPresentationCoalescer { [weak self] batch in
            guard let self, localRuntimeActionProgress != nil else { return }
            localRuntimeActionProgress?.output = boundedLocalRuntimeOutput(
                localRuntimeActionProgress?.output ?? "",
                appending: batch.output
            )
            localRuntimeActionProgress?.truncatedStreams.formUnion(
                batch.truncatedStreams
            )
        }
    }

    private func boundedLocalRuntimeOutput(
        _ current: String,
        appending value: String,
        maximumCharacters: Int = 64_000
    ) -> String {
        let combined = current + value
        guard combined.count > maximumCharacters else { return combined }
        return String(combined.suffix(maximumCharacters))
    }

    private func projectLocalRuntimeInventory(
        from outcome: LocalRuntimeActionOutcomeState
    ) {
        let verification: LocalRuntimeActionVerification = switch outcome {
        case .container(let value): value.verification
        case .image(let value): value.verification
        case .system(let value): value.verification
        case .resource(let value): value.verification
        case .registry(let value): value.verification
        }
        switch verification {
        case .verified(let inventory),
             .partialApplication(let inventory, _):
            localRuntimeResources = .loaded(inventory)
        case .executedUnconfirmed(let inventory, _),
             .outcomeUnknown(let inventory, _):
            if let inventory { localRuntimeResources = .loaded(inventory) }
        case .notDispatched:
            break
        }
    }

    private func appendLocalRuntimeHistory(
        plan: LocalRuntimeActionPlanState,
        outcome: LocalRuntimeActionOutcomeState
    ) async {
        do {
            let entry: LocalRuntimeHistoryEntry = switch (plan, outcome) {
            case (.container(let plan), .container(let outcome)):
                try .container(plan: plan, outcome: outcome)
            case (.image(let plan), .image(let outcome)):
                try .image(plan: plan, outcome: outcome)
            case (.system(let plan), .system(let outcome)):
                try .system(plan: plan, outcome: outcome)
            case (.resource(let plan), .resource(let outcome)):
                try .resource(plan: plan, outcome: outcome)
            case (.registry(let plan), .registry(let outcome)):
                try .registry(plan: plan, outcome: outcome)
            default:
                throw LocalRuntimeActionFailure.requestMismatch
            }
            try await store.appendLocalRuntimeHistory(entry)
            document = await store.currentDocument()
            localRuntimeHistoryPersistenceFailed = false
        } catch {
            localRuntimeHistoryPersistenceFailed = true
            show(error)
        }
    }

}
