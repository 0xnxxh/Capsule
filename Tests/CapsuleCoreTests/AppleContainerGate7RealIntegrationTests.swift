import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerGate7RealIntegrationTests: XCTestCase {
    func testControlledVolumeNetworkRegistryMatrix() async throws {
        let configuration = try Gate7RealConfiguration.load()
        let store = try MetadataStore(
            fileURL: configuration.rootURL.appendingPathComponent("metadata.json")
        )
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
        let resource = AppleContainerResourceActionCoordinator(
            truth: truth,
            auditStore: store
        )
        let image = AppleContainerImageActionCoordinator(
            truth: truth,
            auditStore: store
        )
        let registry = AppleContainerRegistryActionCoordinator(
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
        try requireVerified(
            try await system.execute(
                plan: startPlan,
                confirmation: .init(
                    plan: startPlan,
                    previewConfirmed: true,
                    elevatedConfirmed: true
                )
            ).verification,
            operation: "systemStart"
        )
        print("PASS gate7-real-system-start")

        var inventory = try await truth.capture(timeoutSeconds: 30)
        XCTAssertEqual(inventory.binding.service.appRoot, configuration.appRootURL)
        try assertNoRunScopedResources(inventory, runID: configuration.runID)

        let deleteVolume = try LocalVolumeResourceID("\(configuration.runID)-delete-volume")
        let pruneVolume = try LocalVolumeResourceID("\(configuration.runID)-prune-volume")
        for id in [deleteVolume, pruneVolume] {
            let outcome = try await executeResource(
                .volumeCreate(
                    LocalVolumeCreateOptions(
                        id: id,
                        sizeBytes: 1_048_576,
                        labels: [:],
                        driverOptions: [:]
                    )
                ),
                inventory: inventory,
                coordinator: resource,
                elevated: false
            )
            try await store.appendLocalRuntimeHistory(
                LocalRuntimeHistoryEntry.resource(plan: outcome.plan, outcome: outcome.outcome)
            )
            inventory = try await truth.capture(timeoutSeconds: 30)
        }
        let volumeSummary = try requireVolume(deleteVolume, inventory: inventory)
        let volumeIdentity = try volumeIdentity(volumeSummary, inventory: inventory)
        let inspectedVolume = try await truth.inspectVolume(volumeIdentity, timeoutSeconds: 30)
        XCTAssertEqual(inspectedVolume.summary.id, deleteVolume)
        let deletedVolume = try await executeResource(
            .volumeDelete(volumeIdentity),
            inventory: inventory,
            coordinator: resource,
            elevated: true
        )
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.resource(
                plan: deletedVolume.plan,
                outcome: deletedVolume.outcome
            )
        )
        print("PASS gate7-real-volume-create-inspect-delete")

        inventory = try await truth.capture(timeoutSeconds: 30)
        let volumePrunePlan = try await resource.prepare(
            intent: LocalResourceActionIntent(
                expectedBinding: inventory.binding,
                action: .volumePrune(
                    LocalResourceActionBinding(
                        binding: inventory.binding,
                        sampledAt: try requiredSample(inventory.volumes)
                    )
                ),
                timeoutSeconds: 120
            )
        )
        XCTAssertEqual(volumePrunePlan.impact.targets.map(\.id), [pruneVolume.rawValue])
        let volumePruned = try await resource.execute(
            plan: volumePrunePlan,
            confirmation: .init(
                plan: volumePrunePlan,
                previewConfirmed: true,
                elevatedConfirmed: true
            )
        )
        try requireVerified(volumePruned.verification, operation: "volumePrune")
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.resource(plan: volumePrunePlan, outcome: volumePruned)
        )
        print("PASS gate7-real-volume-prune-exact")

        inventory = try await truth.capture(timeoutSeconds: 30)
        let deleteNetwork = try LocalNetworkResourceID("\(configuration.runID)-delete-network")
        let pruneNetwork = try LocalNetworkResourceID("\(configuration.runID)-prune-network")
        for id in [deleteNetwork, pruneNetwork] {
            let outcome = try await executeResource(
                .networkCreate(
                    LocalNetworkCreateOptions(
                        id: id,
                        hostOnly: true,
                        ipv4Subnet: nil,
                        ipv6Subnet: nil,
                        labels: [:],
                        options: [:]
                    )
                ),
                inventory: inventory,
                coordinator: resource,
                elevated: false
            )
            try await store.appendLocalRuntimeHistory(
                LocalRuntimeHistoryEntry.resource(plan: outcome.plan, outcome: outcome.outcome)
            )
            inventory = try await truth.capture(timeoutSeconds: 30)
        }
        let networkSummary = try requireNetwork(deleteNetwork, inventory: inventory)
        let networkIdentity = try networkIdentity(networkSummary, inventory: inventory)
        let inspectedNetwork = try await truth.inspectNetwork(networkIdentity, timeoutSeconds: 30)
        XCTAssertEqual(inspectedNetwork.summary.id, deleteNetwork)
        let deletedNetwork = try await executeResource(
            .networkDelete(networkIdentity),
            inventory: inventory,
            coordinator: resource,
            elevated: true
        )
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.resource(
                plan: deletedNetwork.plan,
                outcome: deletedNetwork.outcome
            )
        )
        print("PASS gate7-real-network-create-inspect-delete")

        inventory = try await truth.capture(timeoutSeconds: 30)
        let networkPrunePlan = try await resource.prepare(
            intent: LocalResourceActionIntent(
                expectedBinding: inventory.binding,
                action: .networkPrune(
                    LocalResourceActionBinding(
                        binding: inventory.binding,
                        sampledAt: try requiredSample(inventory.networks)
                    )
                ),
                timeoutSeconds: 120
            )
        )
        XCTAssertEqual(networkPrunePlan.impact.targets.map(\.id), [pruneNetwork.rawValue])
        let networkPruned = try await resource.execute(
            plan: networkPrunePlan,
            confirmation: .init(
                plan: networkPrunePlan,
                previewConfirmed: true,
                elevatedConfirmed: true
            )
        )
        try requireVerified(networkPruned.verification, operation: "networkPrune")
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.resource(plan: networkPrunePlan, outcome: networkPruned)
        )
        print("PASS gate7-real-network-prune-exact")

        inventory = try await truth.capture(timeoutSeconds: 30)
        let builtReference = try LocalImageReference(
            "\(configuration.runID)/image:built"
        )
        let buildContext = try LocalImageBuildContext(
            contextURL: configuration.contextURL,
            dockerfileURL: configuration.contextURL.appendingPathComponent("Dockerfile")
        )
        let built = try await executeImage(
            .build(
                context: buildContext,
                tag: builtReference,
                platform: try LocalImagePlatform("linux/arm64"),
                noCache: true
            ),
            inventory: inventory,
            coordinator: image,
            elevated: false
        )
        try requireVerified(built.outcome.verification, operation: "imageBuild")
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.image(plan: built.plan, outcome: built.outcome)
        )
        print("PASS gate7-real-image-build")

        inventory = try await truth.capture(timeoutSeconds: 30)
        let endpoint = try LocalRegistryEndpoint(configuration.registryEndpoint)
        let account = try LocalRegistryAccount(configuration.registryAccount)
        let loginPlan = try await registry.prepare(
            intent: LocalRegistryActionIntent(
                expectedBinding: inventory.binding,
                action: .login(
                    LocalRegistryLoginOptions(
                        endpoint: endpoint,
                        account: account,
                        scheme: .http
                    )
                ),
                timeoutSeconds: 120
            )
        )
        let secretValue = try configuration.secret()
        let login = try await registry.execute(
            plan: loginPlan,
            confirmation: .init(
                plan: loginPlan,
                previewConfirmed: true,
                elevatedConfirmed: false
            ),
            secret: OneShotRegistrySecret(secretValue)
        )
        try requireVerified(login.verification, operation: "registryLogin")
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.registry(plan: loginPlan, outcome: login)
        )
        try await configuration.authorizeRegistryCredential()
        print("PASS gate7-real-registry-login")
        inventory = try await truth.capture(timeoutSeconds: 30)
        let registrySummary = try requireRegistry(
            endpoint: endpoint,
            account: account,
            inventory: inventory
        )
        let remoteReference = try LocalImageReference(configuration.remoteReference)
        let tagged = try await executeImage(
            .tag(
                try imageIdentity(
                    requireImage(builtReference, inventory: inventory),
                    inventory: inventory
                ),
                target: remoteReference
            ),
            inventory: inventory,
            coordinator: image,
            elevated: false
        )
        try requireVerified(tagged.outcome.verification, operation: "imageTag")
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.image(plan: tagged.plan, outcome: tagged.outcome)
        )

        inventory = try await truth.capture(timeoutSeconds: 30)
        var authorization = try LocalRuntimeRegistryAuthorization.controlledAuthenticatedLoopback(
            identity: registryIdentity(
                try requireRegistry(endpoint: endpoint, account: account, inventory: inventory),
                inventory: inventory
            ),
            runID: configuration.runID
        )
        let pushed = try await executeImage(
            .push(
                try imageIdentity(
                    requireImage(remoteReference, inventory: inventory),
                    inventory: inventory
                ),
                registry: authorization
            ),
            inventory: inventory,
            coordinator: image,
            elevated: false
        )
        try requireExecutedUnconfirmed(pushed.outcome.verification, operation: "imagePush")
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.image(plan: pushed.plan, outcome: pushed.outcome)
        )
        print("PASS gate7-real-authenticated-image-push")

        inventory = try await truth.capture(timeoutSeconds: 30)
        let deletedRemoteTag = try await executeImage(
            .delete(
                try imageIdentity(
                    requireImage(remoteReference, inventory: inventory),
                    inventory: inventory
                ),
                force: false
            ),
            inventory: inventory,
            coordinator: image,
            elevated: true
        )
        try requireVerified(deletedRemoteTag.outcome.verification, operation: "imageDeleteTag")
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.image(
                plan: deletedRemoteTag.plan,
                outcome: deletedRemoteTag.outcome
            )
        )

        inventory = try await truth.capture(timeoutSeconds: 30)
        authorization = try LocalRuntimeRegistryAuthorization.controlledAuthenticatedLoopback(
            identity: registryIdentity(
                try requireRegistry(endpoint: endpoint, account: account, inventory: inventory),
                inventory: inventory
            ),
            runID: configuration.runID
        )
        let pulled = try await executeImage(
            .pull(reference: remoteReference, platform: nil, registry: authorization),
            inventory: inventory,
            coordinator: image,
            elevated: false
        )
        try requireVerified(pulled.outcome.verification, operation: "imagePull")
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.image(plan: pulled.plan, outcome: pulled.outcome)
        )
        print("PASS gate7-real-authenticated-image-pull")

        for reference in [remoteReference, builtReference] {
            inventory = try await truth.capture(timeoutSeconds: 30)
            let deleted = try await executeImage(
                .delete(
                    try imageIdentity(
                        requireImage(reference, inventory: inventory),
                        inventory: inventory
                    ),
                    force: true
                ),
                inventory: inventory,
                coordinator: image,
                elevated: true
            )
            try requireVerified(deleted.outcome.verification, operation: "imageDelete")
            try await store.appendLocalRuntimeHistory(
                LocalRuntimeHistoryEntry.image(plan: deleted.plan, outcome: deleted.outcome)
            )
        }

        inventory = try await truth.capture(timeoutSeconds: 30)
        let logoutPlan = try await registry.prepare(
            intent: LocalRegistryActionIntent(
                expectedBinding: inventory.binding,
                action: .logout(
                    LocalRegistryIdentity(
                        binding: inventory.binding,
                        sampledAt: try requiredSample(inventory.registries),
                        endpoint: registrySummary.endpoint,
                        account: registrySummary.account,
                        modifiedAt: registrySummary.modifiedAt
                    )
                ),
                timeoutSeconds: 120
            )
        )
        let logout = try await registry.execute(
            plan: logoutPlan,
            confirmation: .init(
                plan: logoutPlan,
                previewConfirmed: true,
                elevatedConfirmed: true
            ),
            secret: nil
        )
        try requireVerified(logout.verification, operation: "registryLogout")
        try await store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry.registry(plan: logoutPlan, outcome: logout)
        )
        print("PASS gate7-real-registry-login-logout")

        inventory = try await truth.capture(timeoutSeconds: 30)
        try assertNoRunScopedResources(inventory, runID: configuration.runID)
        let document = await store.currentDocument()
        XCTAssertEqual(document.localRuntimeHistory.count, 17)
        XCTAssertTrue(document.auditRecords.count >= 32)
        XCTAssertFalse(document.localRuntimeHistory.contains {
            $0.target.value == account.rawValue
        })
        let metadataText = String(
            decoding: try Data(contentsOf: configuration.rootURL.appendingPathComponent("metadata.json")),
            as: UTF8.self
        )
        XCTAssertFalse(metadataText.contains(secretValue))
        let diagnostics = try LocalRuntimeDiagnostics().data(
            dashboard: LocalRuntimeDashboard(inventory: inventory),
            history: document.localRuntimeHistory
        )
        let diagnosticsText = String(decoding: diagnostics, as: UTF8.self)
        XCTAssertFalse(diagnosticsText.contains(secretValue))
        XCTAssertFalse(diagnosticsText.contains(account.rawValue))
        XCTAssertFalse(diagnosticsText.contains(endpoint.rawValue))
        print("PASS gate7-real-history-diagnostics-redacted")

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
        print("PASS gate7-real-system-stop")
    }

    private func executeResource(
        _ action: LocalResourceAction,
        inventory: LocalRuntimeResourceInventory,
        coordinator: AppleContainerResourceActionCoordinator,
        elevated: Bool
    ) async throws -> (plan: LocalResourceActionPlan, outcome: LocalResourceActionOutcome) {
        let plan = try await coordinator.prepare(
            intent: LocalResourceActionIntent(
                expectedBinding: inventory.binding,
                action: action,
                timeoutSeconds: 120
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
        try requireVerified(outcome.verification, operation: action.capability.rawValue)
        return (plan, outcome)
    }

    private func executeImage(
        _ action: LocalRuntimeImageAction,
        inventory: LocalRuntimeResourceInventory,
        coordinator: AppleContainerImageActionCoordinator,
        elevated: Bool
    ) async throws -> (plan: LocalRuntimeImageActionPlan, outcome: LocalRuntimeImageActionOutcome) {
        let plan = try await coordinator.prepare(
            intent: LocalRuntimeImageActionIntent(
                expectedBinding: inventory.binding,
                action: action,
                timeoutSeconds: 900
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
        return (plan, outcome)
    }

    private func requireVolume(
        _ id: LocalVolumeResourceID,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalVolumeSummary {
        guard let value = inventory.volumes.values.first(where: { $0.id == id }) else {
            throw Gate7RealFailure.missingResource(id.rawValue)
        }
        return value
    }

    private func requireNetwork(
        _ id: LocalNetworkResourceID,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalNetworkSummary {
        guard let value = inventory.networks.values.first(where: { $0.id == id }) else {
            throw Gate7RealFailure.missingResource(id.rawValue)
        }
        return value
    }

    private func requireRegistry(
        endpoint: LocalRegistryEndpoint,
        account: LocalRegistryAccount,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalRegistrySummary {
        guard let value = inventory.registries.values.first(where: {
            $0.endpoint == endpoint && $0.account == account
        }) else {
            throw Gate7RealFailure.missingResource(endpoint.rawValue)
        }
        return value
    }

    private func requireImage(
        _ reference: LocalImageReference,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalImageSummary {
        guard let value = inventory.images.values.first(where: {
            $0.reference == reference
        }) else {
            throw Gate7RealFailure.missingResource(reference.rawValue)
        }
        return value
    }

    private func imageIdentity(
        _ summary: LocalImageSummary,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalImageIdentity {
        try LocalImageIdentity(
            binding: inventory.binding,
            sampledAt: requiredSample(inventory.images),
            reference: summary.reference,
            digest: summary.digest
        )
    }

    private func registryIdentity(
        _ summary: LocalRegistrySummary,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalRegistryIdentity {
        try LocalRegistryIdentity(
            binding: inventory.binding,
            sampledAt: requiredSample(inventory.registries),
            endpoint: summary.endpoint,
            account: summary.account,
            modifiedAt: summary.modifiedAt
        )
    }

    private func volumeIdentity(
        _ summary: LocalVolumeSummary,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalVolumeIdentity {
        try LocalVolumeIdentity(
            binding: inventory.binding,
            sampledAt: requiredSample(inventory.volumes),
            id: summary.id
        )
    }

    private func networkIdentity(
        _ summary: LocalNetworkSummary,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalNetworkIdentity {
        try LocalNetworkIdentity(
            binding: inventory.binding,
            sampledAt: requiredSample(inventory.networks),
            id: summary.id
        )
    }

    private func requiredSample<Value>(
        _ snapshot: LocalRuntimeResourceSnapshot<Value>
    ) throws -> Date where Value: Equatable & Sendable {
        guard let sampledAt = snapshot.provenance?.sampledAt else {
            throw Gate7RealFailure.missingTruth
        }
        return sampledAt
    }

    private func assertNoRunScopedResources(
        _ inventory: LocalRuntimeResourceInventory,
        runID: String
    ) throws {
        XCTAssertFalse(inventory.containers.values.contains { $0.id.rawValue.contains(runID) })
        XCTAssertFalse(inventory.images.values.contains { $0.reference.rawValue.contains(runID) })
        XCTAssertFalse(inventory.volumes.values.contains { $0.id.rawValue.contains(runID) })
        XCTAssertFalse(inventory.networks.values.contains { $0.id.rawValue.contains(runID) })
        XCTAssertFalse(inventory.registries.values.contains { $0.endpoint.rawValue.contains(runID) })
    }
}

private struct Gate7RealConfiguration {
    let rootURL: URL
    let appRootURL: URL
    let logRootURL: URL
    let runID: String
    let registryPort: Int
    let registryAccount: String
    let secretURL: URL
    let keychainSignalURL: URL
    let keychainAcknowledgementURL: URL

    var registryEndpoint: String { "\(runID).localhost:\(registryPort)" }
    var remoteReference: String { "\(registryEndpoint)/\(runID)/image:remote" }
    var contextURL: URL { rootURL.appendingPathComponent("build-context") }

    static func load() throws -> Self {
        let environment = ProcessInfo.processInfo.environment
        guard environment["CAPSULE_GATE7_REAL_INTEGRATION"] == "1" else {
            throw XCTSkip("Gate 7 controlled real integration is not active")
        }
        guard let root = environment["CAPSULE_GATE7_ROOT"],
              let runID = environment["CAPSULE_GATE7_RUN_ID"],
              let port = environment["CAPSULE_GATE7_REGISTRY_PORT"].flatMap(Int.init),
              let account = environment["CAPSULE_GATE7_REGISTRY_ACCOUNT"],
              let secretPath = environment["CAPSULE_GATE7_REGISTRY_SECRET_PATH"],
              let signalPath = environment["CAPSULE_GATE7_KEYCHAIN_SIGNAL_PATH"],
              let acknowledgementPath = environment["CAPSULE_GATE7_KEYCHAIN_ACK_PATH"] else {
            throw Gate7RealFailure.invalidConfiguration
        }
        let rootURL = URL(fileURLWithPath: root).standardizedFileURL
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        guard runID.hasPrefix("capsule-g7-"),
              rootURL.resolvingSymlinksInPath().path.hasPrefix(temporary + "/"),
              rootURL.pathComponents.contains(runID),
              (1...65_535).contains(port),
              account == "\(runID)-account",
              URL(fileURLWithPath: secretPath).standardizedFileURL.path.hasPrefix(rootURL.path + "/"),
              URL(fileURLWithPath: signalPath).standardizedFileURL.path.hasPrefix(rootURL.path + "/"),
              URL(fileURLWithPath: acknowledgementPath).standardizedFileURL.path.hasPrefix(rootURL.path + "/") else {
            throw Gate7RealFailure.invalidConfiguration
        }
        return Self(
            rootURL: rootURL,
            appRootURL: rootURL.appendingPathComponent("app-root"),
            logRootURL: rootURL.appendingPathComponent("logs"),
            runID: runID,
            registryPort: port,
            registryAccount: account,
            secretURL: URL(fileURLWithPath: secretPath).standardizedFileURL,
            keychainSignalURL: URL(fileURLWithPath: signalPath).standardizedFileURL,
            keychainAcknowledgementURL: URL(
                fileURLWithPath: acknowledgementPath
            ).standardizedFileURL
        )
    }

    func secret() throws -> String {
        let handle = try FileHandle(forReadingFrom: secretURL)
        defer { try? handle.close() }
        let data = try handle.readToEnd() ?? Data()
        let value = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw Gate7RealFailure.invalidConfiguration }
        return value
    }

    func authorizeRegistryCredential() async throws {
        guard FileManager.default.createFile(
            atPath: keychainSignalURL.path,
            contents: Data()
        ) else {
            throw Gate7RealFailure.invalidConfiguration
        }
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: keychainAcknowledgementURL.path) {
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Gate7RealFailure.keychainAuthorizationTimedOut
    }
}

private enum Gate7RealFailure: Error {
    case invalidConfiguration
    case missingResource(String)
    case missingTruth
    case unexpectedOutcome(String)
    case keychainAuthorizationTimedOut
}

private func requireVerified(
    _ verification: LocalRuntimeActionVerification,
    operation: String
) throws {
    guard case .verified = verification else {
        throw Gate7RealFailure.unexpectedOutcome(operation)
    }
}

private func requireExecutedUnconfirmed(
    _ verification: LocalRuntimeActionVerification,
    operation: String
) throws {
    guard case .executedUnconfirmed = verification else {
        throw Gate7RealFailure.unexpectedOutcome(operation)
    }
}
