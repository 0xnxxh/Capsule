import CapsuleCore
import Foundation

extension AppModel {
    func prepareLocalRuntimeSystemStart() {
        prepareLocalRuntimeIntent {
            try LocalRuntimeSystemActionIntent(
                expectedBinding: $0.binding,
                action: .start(timeoutSeconds: 60, roots: .production),
                timeoutSeconds: 120
            )
        }
    }

    func prepareLocalRuntimeSystemStop() {
        prepareLocalRuntimeIntent {
            try LocalRuntimeSystemActionIntent(
                expectedBinding: $0.binding,
                action: .stop,
                timeoutSeconds: 120
            )
        }
    }

    func prepareLocalRuntimeContainerRun(
        id: String,
        image: LocalImageSummary,
        initArguments: String
    ) {
        prepareLocalRuntimeIntent { inventory in
            let sampledAt = try requiredSampledAt(inventory.images)
            let identity = try LocalImageIdentity(
                binding: inventory.binding,
                sampledAt: sampledAt,
                reference: image.reference,
                digest: image.digest
            )
            let arguments = initArguments.components(separatedBy: .newlines)
                .filter { !$0.isEmpty }
            let options = try LocalContainerRunOptions(
                id: LocalContainerResourceID(id),
                image: identity,
                initArguments: arguments
            )
            return try LocalRuntimeActionIntent(
                expectedBinding: inventory.binding,
                action: .containerRun(options),
                timeoutSeconds: 120
            )
        }
    }

    func prepareLocalRuntimeContainerStart(_ summary: LocalContainerSummary) {
        prepareContainerIntent(summary) { .containerStart($0) }
    }

    func prepareLocalRuntimeContainerStop(
        _ summary: LocalContainerSummary,
        timeoutSeconds: Int?
    ) {
        prepareContainerIntent(summary) { .containerStop($0, timeoutSeconds: timeoutSeconds) }
    }

    func prepareLocalRuntimeContainerKill(_ summary: LocalContainerSummary) {
        prepareContainerIntent(summary) { .containerKill($0) }
    }

    func prepareLocalRuntimeContainerDelete(
        _ summary: LocalContainerSummary,
        force: Bool
    ) {
        prepareContainerIntent(summary) { .containerDelete($0, force: force) }
    }

    func prepareLocalRuntimeImagePull(_ reference: String) {
        prepareLocalRuntimeIntent { inventory in
            try LocalRuntimeImageActionIntent(
                expectedBinding: inventory.binding,
                action: .pull(
                    reference: LocalImageReference(reference),
                    platform: nil,
                    registry: .blocked
                ),
                timeoutSeconds: 900
            )
        }
    }

    func prepareLocalRuntimeImageBuild(
        contextPath: String,
        tag: String,
        noCache: Bool
    ) {
        guard ensureWritable(), localRuntimeResourceTask == nil,
              case .loaded(let inventory) = localRuntimeResources else { return }
        localRuntimeResourceAction = .preparing
        localRuntimeActionProgress = nil
        localRuntimeResourceTask = Task { [weak self] in
            guard let self else { return }
            defer { localRuntimeResourceTask = nil }
            do {
                let contextURL = URL(fileURLWithPath: contextPath)
                    .standardizedFileURL
                let context = try LocalImageBuildContext(
                    contextURL: contextURL,
                    dockerfileURL: contextURL.appendingPathComponent("Dockerfile")
                )
                let intent = try LocalRuntimeImageActionIntent(
                    expectedBinding: inventory.binding,
                    action: .build(
                        context: context,
                        tag: LocalImageReference(tag),
                        platform: nil,
                        noCache: noCache
                    ),
                    timeoutSeconds: 900
                )
                await prepareLocalRuntimeAction(intent)
            } catch let failure as LocalRuntimeActionFailure {
                guard !Task.isCancelled else { return }
                localRuntimeResourceAction = .failed(nil, failure)
            } catch {
                guard !Task.isCancelled else { return }
                localRuntimeResourceAction = .failed(nil, .invalidRequest)
            }
        }
    }

    func prepareLocalRuntimeImageTag(
        _ summary: LocalImageSummary,
        target: String
    ) {
        prepareImageIntent(summary) {
            .tag($0, target: try LocalImageReference(target))
        }
    }

    func prepareLocalRuntimeImagePush(_ summary: LocalImageSummary) {
        prepareImageIntent(summary) { .push($0, registry: .blocked) }
    }

    func prepareLocalRuntimeImageDelete(
        _ summary: LocalImageSummary,
        force: Bool
    ) {
        prepareImageIntent(summary) { .delete($0, force: force) }
    }

    func prepareLocalRuntimeImagePrune(allUnused: Bool) {
        prepareLocalRuntimeIntent { inventory in
            try LocalRuntimeImageActionIntent(
                expectedBinding: inventory.binding,
                action: .prune(allUnused: allUnused),
                timeoutSeconds: 120
            )
        }
    }

    private func prepareContainerIntent(
        _ summary: LocalContainerSummary,
        action: (LocalContainerIdentity) throws -> LocalContainerAction
    ) {
        prepareLocalRuntimeIntent { inventory in
            let sampledAt = try requiredSampledAt(inventory.containers)
            let identity = try LocalContainerIdentity(
                binding: inventory.binding,
                sampledAt: sampledAt,
                id: summary.id
            )
            return try LocalRuntimeActionIntent(
                expectedBinding: inventory.binding,
                action: action(identity),
                timeoutSeconds: 120
            )
        }
    }

    private func prepareImageIntent(
        _ summary: LocalImageSummary,
        action: (LocalImageIdentity) throws -> LocalRuntimeImageAction
    ) {
        prepareLocalRuntimeIntent { inventory in
            let sampledAt = try requiredSampledAt(inventory.images)
            let identity = try LocalImageIdentity(
                binding: inventory.binding,
                sampledAt: sampledAt,
                reference: summary.reference,
                digest: summary.digest
            )
            return try LocalRuntimeImageActionIntent(
                expectedBinding: inventory.binding,
                action: action(identity),
                timeoutSeconds: 900
            )
        }
    }

    private func prepareLocalRuntimeIntent(
        _ build: (LocalRuntimeResourceInventory) throws -> LocalRuntimeActionIntent
    ) {
        prepareLocalRuntimeIntent { .container(try build($0)) }
    }

    private func prepareLocalRuntimeIntent(
        _ build: (LocalRuntimeResourceInventory) throws -> LocalRuntimeImageActionIntent
    ) {
        prepareLocalRuntimeIntent { .image(try build($0)) }
    }

    private func prepareLocalRuntimeIntent(
        _ build: (LocalRuntimeResourceInventory) throws -> LocalRuntimeSystemActionIntent
    ) {
        prepareLocalRuntimeIntent { .system(try build($0)) }
    }

    private func prepareLocalRuntimeIntent(
        _ build: (LocalRuntimeResourceInventory) throws -> LocalRuntimeActionIntentState
    ) {
        guard case .loaded(let inventory) = localRuntimeResources else {
            localRuntimeResourceAction = .failed(nil, .truthUnavailable)
            return
        }
        do {
            startLocalRuntimeActionPreparation(try build(inventory))
        } catch let failure as LocalRuntimeActionFailure {
            localRuntimeResourceAction = .failed(nil, failure)
        } catch {
            localRuntimeResourceAction = .failed(nil, .invalidRequest)
        }
    }

    private func requiredSampledAt<Value>(
        _ snapshot: LocalRuntimeResourceSnapshot<Value>
    ) throws -> Date where Value: Equatable & Sendable {
        guard let sampledAt = snapshot.provenance?.sampledAt else {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
        return sampledAt
    }
}
