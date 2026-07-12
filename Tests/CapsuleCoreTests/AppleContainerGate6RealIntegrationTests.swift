import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerGate6RealIntegrationTests: XCTestCase {
    func testControlledRealCLIMatrix() async throws {
        let configuration = try Gate6RealConfiguration.load()
        let paths = ApplicationPaths(
            dataDirectory: configuration.rootURL.appendingPathComponent("capsule-data")
        )
        let store = try MetadataStore(fileURL: paths.metadataURL)
        let discovery = AppleContainerCoordinator()
        let resources = AppleContainerResourceCoordinator()
        let truth = AppleContainerLocalRuntimeTruthReader(
            discovery: discovery,
            resources: resources
        )
        let system = AppleContainerSystemActionCoordinator(
            truth: AppleContainerSystemTruthReader(
                discovery: discovery,
                resources: resources
            ),
            readiness: SystemLocalRuntimeStartReadinessProvider(),
            auditStore: store
        )
        let container = LocalRuntimeActionCoordinator(
            truth: truth,
            auditStore: store
        )
        let image = AppleContainerImageActionCoordinator(
            truth: truth,
            auditStore: store
        )

        let initial = await discovery.discover()
        let initialBinding = try initial.resourceBinding()
        XCTAssertNotEqual(initialBinding.service.state, .running)
        let roots = try LocalRuntimeSystemRoots.controlledFixture(
            appRoot: configuration.appRootURL,
            logRoot: configuration.logRootURL,
            runID: configuration.runID
        )
        let startPlan = try await system.prepare(
            intent: LocalRuntimeSystemActionIntent(
                expectedBinding: initialBinding,
                action: .start(timeoutSeconds: 120, roots: roots),
                timeoutSeconds: 180
            )
        )
        XCTAssertTrue(startPlan.preview.arguments.contains("--disable-kernel-install"))
        XCTAssertFalse(startPlan.preview.arguments.contains("--enable-kernel-install"))
        XCTAssertEqual(startPlan.preview.executableURL.path, "/usr/local/bin/container")
        let started = try await system.execute(
            plan: startPlan,
            confirmation: .init(
                plan: startPlan,
                previewConfirmed: true,
                elevatedConfirmed: true
            )
        )
        try requireVerified(started.verification, operation: "systemStart")
        print("PASS gate6-real-system-start")

        var inventory = try await truth.capture(timeoutSeconds: 30)
        XCTAssertEqual(inventory.binding.service.appRoot, configuration.appRootURL)
        try assertProtectedResourcesAbsent(
            inventory: inventory,
            runID: configuration.runID
        )

        let builtReference = try LocalImageReference(
            "\(configuration.runID)/image:built"
        )
        let context = try LocalImageBuildContext(
            contextURL: configuration.contextURL,
            dockerfileURL: configuration.contextURL.appendingPathComponent("Dockerfile")
        )
        let buildPlan = try await image.prepare(
            intent: LocalRuntimeImageActionIntent(
                expectedBinding: inventory.binding,
                action: .build(
                    context: context,
                    tag: builtReference,
                    platform: try LocalImagePlatform("linux/arm64"),
                    noCache: true
                ),
                timeoutSeconds: 900
            )
        )
        let progress = Gate6ProgressRecorder()
        let built = try await image.execute(
            plan: buildPlan,
            confirmation: .init(
                plan: buildPlan,
                previewConfirmed: true,
                elevatedConfirmed: false
            ),
            onEvent: { await progress.record($0) }
        )
        try requireVerified(built.verification, operation: "imageBuild")
        let buildEvents = await progress.eventCount()
        XCTAssertGreaterThan(buildEvents, 0)
        print("PASS gate6-real-image-build-stream")

        inventory = try await truth.capture(timeoutSeconds: 30)
        let builtImage = try requireImage(builtReference, inventory: inventory)
        let builtIdentity = try imageIdentity(builtImage, inventory: inventory)
        let detail = try await truth.inspectImage(
            builtIdentity,
            timeoutSeconds: 30
        )
        XCTAssertEqual(detail.summary.reference, builtReference)
        print("PASS gate6-real-image-inspect")

        let containerID = try LocalContainerResourceID(
            "\(configuration.runID)-container"
        )
        let runPlan = try await container.prepare(
            intent: LocalRuntimeActionIntent(
                expectedBinding: inventory.binding,
                action: .containerRun(
                    try LocalContainerRunOptions(
                        id: containerID,
                        image: builtIdentity,
                        initArguments: []
                    )
                ),
                timeoutSeconds: 180
            )
        )
        try requireVerified(
            try await container.execute(
                plan: runPlan,
                confirmation: .init(
                    plan: runPlan,
                    previewConfirmed: true,
                    elevatedConfirmed: false
                )
            ).verification,
            operation: "containerRun"
        )
        inventory = try await truth.capture(timeoutSeconds: 30)
        var summary = try requireContainer(containerID, inventory: inventory)
        var containerIdentity = try localContainerIdentity(summary, inventory: inventory)
        let containerDetail = try await truth.inspectContainer(
            containerIdentity,
            timeoutSeconds: 30
        )
        XCTAssertEqual(containerDetail.summary.id, containerID)
        try await verifyObservation(
            identity: containerIdentity,
            binding: inventory.binding
        )
        print("PASS gate6-real-container-run-inspect-logs-stats")

        try await executeContainerAction(
            .containerStop(containerIdentity, timeoutSeconds: 30),
            inventory: inventory,
            coordinator: container,
            elevated: false,
            operation: "containerStop"
        )
        inventory = try await truth.capture(timeoutSeconds: 30)
        summary = try requireContainer(containerID, inventory: inventory)
        containerIdentity = try localContainerIdentity(summary, inventory: inventory)
        try await executeContainerAction(
            .containerStart(containerIdentity),
            inventory: inventory,
            coordinator: container,
            elevated: false,
            operation: "containerStart"
        )
        inventory = try await truth.capture(timeoutSeconds: 30)
        summary = try requireContainer(containerID, inventory: inventory)
        containerIdentity = try localContainerIdentity(summary, inventory: inventory)
        try await executeContainerAction(
            .containerKill(containerIdentity),
            inventory: inventory,
            coordinator: container,
            elevated: true,
            operation: "containerKill"
        )
        inventory = try await truth.capture(timeoutSeconds: 30)
        summary = try requireContainer(containerID, inventory: inventory)
        containerIdentity = try localContainerIdentity(summary, inventory: inventory)
        try await executeContainerAction(
            .containerDelete(containerIdentity, force: true),
            inventory: inventory,
            coordinator: container,
            elevated: true,
            operation: "containerDelete"
        )
        print("PASS gate6-real-container-lifecycle")

        inventory = try await truth.capture(timeoutSeconds: 30)
        let taggedReference = try LocalImageReference(
            "docker.io/\(configuration.runID)/image:tagged"
        )
        try await executeImageAction(
            .tag(try imageIdentity(requireImage(builtReference, inventory: inventory), inventory: inventory), target: taggedReference),
            inventory: inventory,
            coordinator: image,
            elevated: false,
            operation: "imageTag"
        )
        inventory = try await truth.capture(timeoutSeconds: 30)
        let remoteReference = try LocalImageReference(configuration.remoteReference)
        try await executeImageAction(
            .tag(try imageIdentity(requireImage(builtReference, inventory: inventory), inventory: inventory), target: remoteReference),
            inventory: inventory,
            coordinator: image,
            elevated: false,
            operation: "imageRemoteTag"
        )
        inventory = try await truth.capture(timeoutSeconds: 30)
        let registry = try LocalRuntimeRegistryAuthorization.controlledAnonymousLoopback(
            host: configuration.registryHost,
            port: configuration.registryPort,
            runID: configuration.runID
        )
        let remoteIdentity = try imageIdentity(
            requireImage(remoteReference, inventory: inventory),
            inventory: inventory
        )
        let pushOutcome = try await executeImage(
            .push(remoteIdentity, registry: registry),
            inventory: inventory,
            coordinator: image,
            elevated: false
        )
        guard case .executedUnconfirmed = pushOutcome.verification else {
            throw Gate6RealFailure.unexpectedOutcome("imagePush")
        }
        print("PASS gate6-real-image-push-executed-unconfirmed")

        inventory = try await truth.capture(timeoutSeconds: 30)
        try await executeImageAction(
            .delete(
                try imageIdentity(
                    requireImage(remoteReference, inventory: inventory),
                    inventory: inventory
                ),
                force: false
            ),
            inventory: inventory,
            coordinator: image,
            elevated: true,
            operation: "imageDeleteRemoteTag"
        )
        inventory = try await truth.capture(timeoutSeconds: 30)
        try await executeImageAction(
            .pull(reference: remoteReference, platform: nil, registry: registry),
            inventory: inventory,
            coordinator: image,
            elevated: false,
            operation: "imagePull"
        )
        print("PASS gate6-real-loopback-push-pull")

        inventory = try await truth.capture(timeoutSeconds: 30)
        let prunePlan = try await image.prepare(
            intent: LocalRuntimeImageActionIntent(
                expectedBinding: inventory.binding,
                action: .prune(allUnused: true),
                timeoutSeconds: 120
            )
        )
        XCTAssertTrue(prunePlan.impact.targets.contains {
            !$0.id.contains(configuration.runID)
        })
        print("PASS gate6-real-prune-protected-inventory-block")

        for reference in [remoteReference, taggedReference, builtReference] {
            inventory = try await truth.capture(timeoutSeconds: 30)
            if let value = inventory.images.values.first(where: { $0.reference == reference }) {
                try await executeImageAction(
                    .delete(try imageIdentity(value, inventory: inventory), force: true),
                    inventory: inventory,
                    coordinator: image,
                    elevated: true,
                    operation: "imageDelete"
                )
            }
        }
        inventory = try await truth.capture(timeoutSeconds: 30)
        try assertProtectedResourcesAbsent(
            inventory: inventory,
            runID: configuration.runID
        )
        print("PASS gate6-real-run-scoped-resources-absent")

        let stopPlan = try await system.prepare(
            intent: LocalRuntimeSystemActionIntent(
                expectedBinding: inventory.binding,
                action: .stop,
                timeoutSeconds: 180
            )
        )
        try requireVerified(
            try await system.execute(
                plan: stopPlan,
                confirmation: .init(
                    plan: stopPlan,
                    previewConfirmed: true,
                    elevatedConfirmed: true
                )
            ).verification,
            operation: "systemStop"
        )
        let audits = await store.currentDocument().auditRecords
        XCTAssertGreaterThan(audits.count, 20)
        XCTAssertTrue(audits.contains { $0.kind == .localRuntimeMutationSucceeded })
        print("PASS gate6-real-system-stop-audit")
    }

    private func executeContainerAction(
        _ action: LocalContainerAction,
        inventory: LocalRuntimeResourceInventory,
        coordinator: LocalRuntimeActionCoordinator,
        elevated: Bool,
        operation: String
    ) async throws {
        let plan = try await coordinator.prepare(
            intent: LocalRuntimeActionIntent(
                expectedBinding: inventory.binding,
                action: action,
                timeoutSeconds: 180
            )
        )
        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: elevated
            )
        )
        try requireVerified(outcome.verification, operation: operation)
    }

    private func executeImageAction(
        _ action: LocalRuntimeImageAction,
        inventory: LocalRuntimeResourceInventory,
        coordinator: AppleContainerImageActionCoordinator,
        elevated: Bool,
        operation: String
    ) async throws {
        let outcome = try await executeImage(
            action,
            inventory: inventory,
            coordinator: coordinator,
            elevated: elevated
        )
        try requireVerified(outcome.verification, operation: operation)
    }

    private func executeImage(
        _ action: LocalRuntimeImageAction,
        inventory: LocalRuntimeResourceInventory,
        coordinator: AppleContainerImageActionCoordinator,
        elevated: Bool
    ) async throws -> LocalRuntimeImageActionOutcome {
        let plan = try await coordinator.prepare(
            intent: LocalRuntimeImageActionIntent(
                expectedBinding: inventory.binding,
                action: action,
                timeoutSeconds: 900
            )
        )
        return try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: elevated
            )
        )
    }

    private func verifyObservation(
        identity: LocalContainerIdentity,
        binding: AppleContainerRuntimeBinding
    ) async throws {
        let observation = AppleContainerObservationService()
        let stats = try await observation.stats(
            AppleContainerObservationRequest(
                executableURL: binding.binary.executableURL,
                binding: binding,
                operation: .stats([identity]),
                timeoutSeconds: 30
            )
        )
        XCTAssertEqual(stats.values.first?.id, identity.id)
        let session = try await observation.logs(
            AppleContainerObservationRequest(
                executableURL: binding.binary.executableURL,
                binding: binding,
                operation: .logs(identity, boot: false, follow: false, tail: 100),
                timeoutSeconds: 30
            )
        )
        while await session.nextEvent() != nil {}
        let result = await session.result()
        XCTAssertNil(result.failure)
        XCTAssertEqual(result.terminationStatus, 0)
    }

    private func requireVerified(
        _ verification: LocalRuntimeActionVerification,
        operation: String
    ) throws {
        guard case .verified = verification else {
            throw Gate6RealFailure.unexpectedOutcome(operation)
        }
    }

    private func requireImage(
        _ reference: LocalImageReference,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalImageSummary {
        guard let value = inventory.images.values.first(where: {
            $0.reference == reference
        }) else { throw Gate6RealFailure.missingResource(reference.rawValue) }
        return value
    }

    private func requireContainer(
        _ id: LocalContainerResourceID,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalContainerSummary {
        guard let value = inventory.containers.values.first(where: { $0.id == id }) else {
            throw Gate6RealFailure.missingResource(id.rawValue)
        }
        return value
    }

    private func imageIdentity(
        _ summary: LocalImageSummary,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalImageIdentity {
        guard let sampledAt = inventory.images.provenance?.sampledAt else {
            throw Gate6RealFailure.missingTruth
        }
        return try LocalImageIdentity(
            binding: inventory.binding,
            sampledAt: sampledAt,
            reference: summary.reference,
            digest: summary.digest
        )
    }

    private func localContainerIdentity(
        _ summary: LocalContainerSummary,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalContainerIdentity {
        guard let sampledAt = inventory.containers.provenance?.sampledAt else {
            throw Gate6RealFailure.missingTruth
        }
        return try LocalContainerIdentity(
            binding: inventory.binding,
            sampledAt: sampledAt,
            id: summary.id
        )
    }

    private func assertProtectedResourcesAbsent(
        inventory: LocalRuntimeResourceInventory,
        runID: String
    ) throws {
        XCTAssertFalse(inventory.containers.values.contains {
            $0.id.rawValue.contains(runID)
        })
        XCTAssertFalse(inventory.images.values.contains {
            $0.reference.rawValue.contains(runID)
        })
    }
}

private struct Gate6RealConfiguration {
    let rootURL: URL
    let appRootURL: URL
    let logRootURL: URL
    let contextURL: URL
    let runID: String
    let registryHost: String
    let registryPort: Int

    var remoteReference: String {
        "\(registryHost):\(registryPort)/\(runID)/image:remote"
    }

    static func load() throws -> Self {
        let environment = ProcessInfo.processInfo.environment
        guard environment["CAPSULE_GATE6_REAL_INTEGRATION"] == "1" else {
            throw XCTSkip("Gate 6 controlled real integration is not active")
        }
        guard let root = environment["CAPSULE_GATE6_ROOT"],
              let runID = environment["CAPSULE_GATE6_RUN_ID"],
              let port = environment["CAPSULE_GATE6_REGISTRY_PORT"].flatMap(Int.init) else {
            throw Gate6RealFailure.invalidConfiguration
        }
        let rootURL = URL(fileURLWithPath: root).standardizedFileURL
        let temporary = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath().path
        guard runID.hasPrefix("capsule-g6-"),
              rootURL.resolvingSymlinksInPath().path.hasPrefix(temporary + "/"),
              rootURL.pathComponents.contains(runID),
              (1...65_535).contains(port) else {
            throw Gate6RealFailure.invalidConfiguration
        }
        return Self(
            rootURL: rootURL,
            appRootURL: rootURL.appendingPathComponent("app-root"),
            logRootURL: rootURL.appendingPathComponent("logs"),
            contextURL: rootURL.appendingPathComponent("build-context"),
            runID: runID,
            registryHost: "\(runID).localhost",
            registryPort: port
        )
    }
}

private actor Gate6ProgressRecorder {
    private var count = 0
    func record(_ event: LocalProcessStreamEvent) { count += 1 }
    func eventCount() -> Int { count }
}

private enum Gate6RealFailure: Error {
    case invalidConfiguration
    case missingResource(String)
    case missingTruth
    case unexpectedOutcome(String)
}
