import CapsuleCore
import Crypto
import Foundation
import XCTest
@testable import CapsuleApp

@MainActor
final class AppModelLocalRuntimeTests: XCTestCase {
    @MainActor
    func testStreamPresentationCoalescesBurstsAndDropsCancelledPendingEvents() {
        var batches: [LocalRuntimeStreamBatch] = []
        let coalescer = StreamPresentationCoalescer { batches.append($0) }

        for sequence in 0..<100 {
            coalescer.append(.chunk(.init(
                sequence: sequence,
                stream: .standardOutput,
                bytes: Data("x".utf8)
            )))
        }
        coalescer.append(.truncated(.init(
            sequence: 100,
            stream: .standardError
        )))

        XCTAssertTrue(batches.isEmpty)
        coalescer.flushNow()
        XCTAssertEqual(batches.count, 1)
        XCTAssertEqual(batches[0].output.count, 100)
        XCTAssertEqual(batches[0].truncatedStreams, [.standardError])

        coalescer.append(.chunk(.init(
            sequence: 101,
            stream: .standardOutput,
            bytes: Data("late".utf8)
        )))
        coalescer.cancel()
        coalescer.flushNow()
        XCTAssertEqual(batches.count, 1)
    }
    func testRefreshAndPrepareKeepDiscoveryAndPlanStateDistinct() async throws {
        let fixture = try await AppModelLocalRuntimeFixture()

        await fixture.model.refreshLocalRuntime()
        guard case .loaded(let snapshot) = fixture.model.localRuntimeDiscovery else {
            return XCTFail("Expected loaded discovery")
        }
        XCTAssertEqual(snapshot.versionState, fixture.initialEnvironment.discovery.versionState)
        XCTAssertEqual(fixture.model.localRuntimeUpdate, .idle)

        fixture.model.startLocalRuntimePreparation()
        await fixture.waitForIdleOperation()
        guard case .reviewing(let plan) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected immutable review plan")
        }
        XCTAssertEqual(plan.request.environment, fixture.initialEnvironment)
        XCTAssertEqual(plan.request.release, fixture.release)
        XCTAssertEqual(plan.request.operation, .update)
    }

    func testExecutionUsesExactPlanConfirmationAndPublishesVerifiedOutcome() async throws {
        let fixture = try await AppModelLocalRuntimeFixture()
        fixture.model.startLocalRuntimePreparation()
        await fixture.waitForIdleOperation()
        guard case .reviewing(let plan) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected review plan")
        }

        fixture.model.startLocalRuntimeExecution(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: true,
            administratorAuthorizationAcknowledged: true
        )
        await fixture.waitForIdleOperation()

        guard case .finished(let finishedPlan, let outcome) = fixture.model.localRuntimeUpdate,
              case .verified = outcome.verification else {
            return XCTFail("Expected verified outcome")
        }
        XCTAssertEqual(finishedPlan, plan)
        let audits = await fixture.store.currentDocument().auditRecords
        XCTAssertEqual(audits.map(\.kind), [
            .runtimeUpdatePrepared, .runtimeUpdateConfirmed, .runtimeUpdateVerified
        ])
    }

    func testMissingAcknowledgementFailsBeforeHandoff() async throws {
        let fixture = try await AppModelLocalRuntimeFixture()
        fixture.model.startLocalRuntimePreparation()
        await fixture.waitForIdleOperation()
        guard case .reviewing(let plan) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected review plan")
        }

        fixture.model.startLocalRuntimeExecution(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: false,
            administratorAuthorizationAcknowledged: true
        )
        await fixture.waitForIdleOperation()

        XCTAssertEqual(
            fixture.model.localRuntimeUpdate,
            .failed(plan, .runtime(.confirmationRequired))
        )
        let handoffs = await fixture.environment.handoffCount()
        XCTAssertEqual(handoffs, 0)
        let audits = await fixture.store.currentDocument().auditRecords
        XCTAssertEqual(audits.map(\.kind), [
            .runtimeUpdatePrepared, .runtimeUpdateBlocked
        ])
    }

    func testCancellationBeforeHandoffIsNotDispatched() async throws {
        let fixture = try await AppModelLocalRuntimeFixture(downloadFailure: .cancelled)
        fixture.model.startLocalRuntimePreparation()
        await fixture.waitForIdleOperation()
        guard case .reviewing(let plan) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected review plan")
        }

        fixture.model.startLocalRuntimeExecution(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: true,
            administratorAuthorizationAcknowledged: true
        )
        await fixture.waitForIdleOperation()

        guard case .finished(_, let outcome) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected terminal outcome")
        }
        XCTAssertEqual(outcome.verification, .notDispatched(.cancelled))
        XCTAssertNil(outcome.handoff)
    }

    func testResourceRefreshAndDetailKeepSnapshotIdentity() async throws {
        let core = try AppLocalRuntimeCoreFixture()
        let fixture = try await AppModelLocalRuntimeFixture(core: core.dependencies)

        await fixture.model.refreshLocalRuntime()
        guard case .loaded(let inventory) = fixture.model.localRuntimeResources,
              let container = inventory.containers.values.first else {
            return XCTFail("Expected resource truth")
        }

        fixture.model.selectLocalRuntimeContainer(container)
        await fixture.waitForIdleResourceOperation()
        guard case .container(let detail) = fixture.model.localRuntimeDetail else {
            return XCTFail("Expected typed detail")
        }
        XCTAssertEqual(detail.summary.id, container.id)
        let inspectedIdentity = await core.inspectedIdentity()
        XCTAssertEqual(inspectedIdentity, container.id)
    }

    func testResourceActionUsesExactPlanConfirmationAndProjectsTruth() async throws {
        let core = try AppLocalRuntimeCoreFixture()
        let fixture = try await AppModelLocalRuntimeFixture(core: core.dependencies)
        await fixture.model.refreshLocalRuntime()
        guard case .loaded(let inventory) = fixture.model.localRuntimeResources,
              let summary = inventory.containers.values.first,
              let sampledAt = inventory.containers.provenance?.sampledAt else {
            return XCTFail("Expected resource truth")
        }
        let identity = try LocalContainerIdentity(
            binding: inventory.binding,
            sampledAt: sampledAt,
            id: summary.id
        )
        let intent = try LocalRuntimeActionIntent(
            expectedBinding: inventory.binding,
            action: .containerDelete(identity, force: true),
            timeoutSeconds: 30
        )

        await fixture.model.prepareLocalRuntimeAction(intent)
        guard case .reviewing(.container(let plan)) =
            fixture.model.localRuntimeResourceAction else {
            return XCTFail("Expected action review")
        }
        await fixture.model.executeLocalRuntimeAction(
            .container(plan),
            elevatedConfirmed: true
        )

        guard case .finished(.container(let finished), .container(let outcome)) =
            fixture.model.localRuntimeResourceAction,
              case .verified(let after) = outcome.verification else {
            return XCTFail("Expected verified action")
        }
        XCTAssertEqual(finished, plan)
        XCTAssertTrue(after.containers.values.isEmpty)
        let executedPlan = await core.executedPlan()
        let executedConfirmation = await core.executedConfirmation()
        XCTAssertEqual(executedPlan, plan)
        XCTAssertEqual(executedConfirmation?.binding, plan.binding)
        let document = await fixture.store.currentDocument()
        XCTAssertEqual(document.localRuntimeHistory.count, 1)
        XCTAssertEqual(document.localRuntimeHistory.first?.action, .containerDelete)
        XCTAssertEqual(document.localRuntimeHistory.first?.target.value, summary.id.rawValue)
        XCTAssertEqual(document.localRuntimeHistory.first?.outcome, .verified)
        XCTAssertFalse(fixture.model.localRuntimeHistoryPersistenceFailed)
    }

    func testResourceCancellationPreventsLateDetailWrite() async throws {
        let core = try AppLocalRuntimeCoreFixture(suspendDetail: true)
        let fixture = try await AppModelLocalRuntimeFixture(core: core.dependencies)
        await fixture.model.refreshLocalRuntime()
        guard case .loaded(let inventory) = fixture.model.localRuntimeResources,
              let container = inventory.containers.values.first else {
            return XCTFail("Expected resource truth")
        }

        fixture.model.selectLocalRuntimeContainer(container)
        await core.waitForDetailAdmission()
        let cancellation = Task { await fixture.model.cancelLocalRuntimeResources() }
        await core.releaseDetail()
        await cancellation.value

        XCTAssertEqual(fixture.model.localRuntimeDetail, .idle)
        XCTAssertNil(fixture.model.localRuntimeResourceTask)
    }

    func testFailedResourceRefreshRetainsExplicitLastKnownTruth() async throws {
        let core = try AppLocalRuntimeCoreFixture(failAfterRefresh: true)
        let fixture = try await AppModelLocalRuntimeFixture(core: core.dependencies)

        await fixture.model.refreshLocalRuntime()
        guard case .loaded(let first) = fixture.model.localRuntimeResources else {
            return XCTFail("Expected initial resource truth")
        }
        await fixture.model.refreshLocalRuntime()

        guard case .failed(let lastKnown, .truthUnavailable) =
            fixture.model.localRuntimeResources else {
            return XCTFail("Expected retained last-known truth")
        }
        XCTAssertEqual(lastKnown, first)
    }

    func testRefreshingResourceStateRetainsCurrentTruthUntilReplacement() async throws {
        let core = try AppLocalRuntimeCoreFixture()
        let fixture = try await AppModelLocalRuntimeFixture(core: core.dependencies)

        await fixture.model.refreshLocalRuntime()
        guard case .loaded(let first) = fixture.model.localRuntimeResources else {
            return XCTFail("Expected initial resource truth")
        }

        await core.suspendNextRefresh()
        let refresh = Task { await fixture.model.refreshLocalRuntime() }
        await core.waitForRefreshAdmission()

        guard case .refreshing(let previous) = fixture.model.localRuntimeResources else {
            await core.releaseRefresh()
            await refresh.value
            return XCTFail("Expected retained refreshing truth")
        }
        XCTAssertEqual(previous, first)
        XCTAssertEqual(
            fixture.model.localRuntimeDashboard,
            LocalRuntimeDashboard(inventory: first)
        )

        await core.releaseRefresh()
        await refresh.value
        guard case .loaded(let replacement) = fixture.model.localRuntimeResources else {
            return XCTFail("Expected replacement resource truth")
        }
        XCTAssertEqual(replacement, first)
    }

    func testHistoryRetentionAndClearUpdatePublishedDocument() async throws {
        let fixture = try await AppModelLocalRuntimeFixture()
        try await fixture.store.appendLocalRuntimeHistory(
            LocalRuntimeHistoryEntry(
                action: .systemStart,
                target: .init(kind: .service, value: "apple-container-service"),
                outcome: .verified
            )
        )
        await fixture.model.reload()

        await fixture.model.updateLocalRuntimeHistoryRetention(17)
        XCTAssertEqual(
            fixture.model.document.localRuntimePreferences.historyRetentionLimit,
            17
        )

        await fixture.model.clearLocalRuntimeHistory()
        XCTAssertTrue(fixture.model.document.localRuntimeHistory.isEmpty)
    }

    func testVolumeCreateUsesExactConfirmationAndWritesTypedHistory() async throws {
        let binding = try appRuntimeBinding()
        let inventory = appEmptyInventory(binding: binding, sampledAt: Date(timeIntervalSince1970: 100))
        let state = AppGate7ActionState(inventory: inventory)
        let fixture = try await AppModelLocalRuntimeFixture(core: state.dependencies)
        await fixture.model.refreshLocalRuntime()

        fixture.model.prepareLocalRuntimeVolumeCreate(name: "capsule-g7-app-volume", sizeBytes: 2_048)
        await fixture.waitForIdleResourceOperation()
        guard case .reviewing(.resource(let plan)) = fixture.model.localRuntimeResourceAction else {
            return XCTFail("Expected resource plan")
        }
        await fixture.model.executeLocalRuntimeAction(.resource(plan), elevatedConfirmed: false)

        guard case .finished(.resource, .resource(let outcome)) = fixture.model.localRuntimeResourceAction,
              case .verified = outcome.verification else {
            return XCTFail("Expected verified resource outcome")
        }
        let confirmation = await state.resourceConfirmation()
        XCTAssertEqual(confirmation?.request, plan.request)
        XCTAssertEqual(confirmation?.preview, plan.preview)
        let history = await fixture.store.currentDocument().localRuntimeHistory
        XCTAssertEqual(history.last?.action, .volumeCreate)
        XCTAssertEqual(history.last?.target.value, "capsule-g7-app-volume")
    }

    func testRegistryLoginPassesOneShotSecretAndHistoryOmitsAccount() async throws {
        let binding = try appRuntimeBinding()
        let inventory = appEmptyInventory(binding: binding, sampledAt: Date(timeIntervalSince1970: 100))
        let state = AppGate7ActionState(inventory: inventory)
        let fixture = try await AppModelLocalRuntimeFixture(core: state.dependencies)
        await fixture.model.refreshLocalRuntime()

        fixture.model.prepareLocalRuntimeRegistryLogin(
            endpoint: "localhost:5000",
            account: "capsule-private-account",
            scheme: .http
        )
        await fixture.waitForIdleResourceOperation()
        guard case .reviewing(.registry(let plan)) = fixture.model.localRuntimeResourceAction else {
            return XCTFail("Expected registry plan")
        }
        let secret = try OneShotRegistrySecret("REGISTRY-APP-CANARY")
        await fixture.model.executeLocalRuntimeAction(
            .registry(plan),
            elevatedConfirmed: false,
            registrySecret: secret
        )

        let capturedSecret = await state.registrySecret()
        XCTAssertEqual(capturedSecret, "REGISTRY-APP-CANARY")
        let history = await fixture.store.currentDocument().localRuntimeHistory
        XCTAssertEqual(history.last?.action, .registryLogin)
        XCTAssertEqual(history.last?.target.value, "localhost:5000")
        XCTAssertNotEqual(history.last?.target.value, "capsule-private-account")
    }
}

@MainActor
private struct AppModelLocalRuntimeFixture {
    let model: AppModel
    let store: MetadataStore
    let environment: AppLocalRuntimeEnvironment
    let initialEnvironment: RuntimeUpdateEnvironmentEvidence
    let release: AppleOfficialRelease

    init(
        downloadFailure: RuntimeUpdateFailure? = nil,
        core: LocalRuntimeCoreDependencies? = nil
    ) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-app-runtime-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let paths = ApplicationPaths(dataDirectory: root)
        store = try MetadataStore(fileURL: paths.metadataURL)
        let vault = EncryptedCredentialVault(fileURL: paths.vaultURL)
        let coreFixture = makeAppUpdateFixture(current: "1.0.0", target: "1.1.0")
        initialEnvironment = coreFixture.environment
        release = coreFixture.release
        environment = AppLocalRuntimeEnvironment(
            initial: coreFixture.environment,
            updated: makeAppUpdateFixture(current: "1.1.0", target: "1.2.0").environment,
            artifactURL: root.appendingPathComponent("artifact.pkg"),
            downloadFailure: downloadFailure
        )
        let metadata = AppLocalRuntimeMetadata(release: release)
        let dependencies = LocalRuntimeDependencies(
            discover: { coreFixture.environment.discovery },
            versionManager: AppleContainerVersionManager(
                metadata: metadata,
                environment: environment
            ),
            isFixture: true,
            fixtureRootURL: root,
            uiSmokeOutputURL: nil,
            runsUISmoke: false
        )
        let refresh = HostRefreshCoordinator(
            store: store,
            vault: vault,
            probe: SSHProbeService(),
            concurrencyLimit: 2
        )
        let terminal = SSHTerminalCoordinator(
            store: store,
            vault: vault,
            executor: SSHTerminalExecutor(service: SSHTerminalService())
        )
        model = AppModel(
            paths: paths,
            store: store,
            vault: vault,
            refreshCoordinator: refresh,
            remoteCommandCoordinator: RemoteCommandCoordinator(
                store: store,
                vault: vault,
                executor: RemoteCommandService()
            ),
            terminalCoordinator: terminal,
            backupService: LocalBackupService(store: store, vault: vault),
            localRuntimeDependencies: dependencies,
            localRuntimeCoreDependencies: core
        )
        await model.reload()
        model.localRuntimeDiscovery = .loaded(coreFixture.environment.discovery)
    }

    func waitForIdleOperation() async {
        for _ in 0..<1_000 {
            if model.localRuntimeOperationTask == nil { return }
            await Task.yield()
        }
        XCTFail("Local runtime operation did not finish")
    }

    func waitForIdleResourceOperation() async {
        for _ in 0..<1_000 {
            if model.localRuntimeResourceTask == nil { return }
            await Task.yield()
        }
        XCTFail("Local runtime resource operation did not finish")
    }
}

private struct AppLocalRuntimeCoreFixture {
    let dependencies: LocalRuntimeCoreDependencies
    private let state: AppLocalRuntimeCoreState

    init(
        suspendDetail: Bool = false,
        failAfterRefresh: Bool = false
    ) throws {
        let binding = try appRuntimeBinding()
        let state = try AppLocalRuntimeCoreState(
            binding: binding,
            suspendDetail: suspendDetail,
            failAfterRefresh: failAfterRefresh
        )
        self.state = state
        dependencies = LocalRuntimeCoreDependencies(
            refresh: { _, _ in try await state.currentInventory() },
            inspectContainer: { identity, _, _ in
                try await state.inspectContainer(identity)
            },
            inspectImage: { _, _, _ in throw LocalRuntimeActionFailure.truthUnavailable },
            stats: { _ in throw LocalRuntimeActionFailure.truthUnavailable },
            logs: { _ in throw LocalRuntimeActionFailure.truthUnavailable },
            prepareContainer: { intent, sampledAt in
                try await state.prepare(intent: intent, sampledAt: sampledAt)
            },
            executeContainer: { plan, confirmation, _, _ in
                await state.execute(plan: plan, confirmation: confirmation)
            },
            prepareImage: { _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            executeImage: { _, _, _, _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            prepareSystem: { _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            executeSystem: { _, _, _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            cancelAll: {}
        )
    }

    func inspectedIdentity() async -> LocalContainerResourceID? {
        await state.inspectedIdentity()
    }

    func executedPlan() async -> LocalRuntimeActionPlan? {
        await state.executedPlan()
    }

    func executedConfirmation() async -> LocalRuntimeActionConfirmation? {
        await state.executedConfirmation()
    }

    func waitForDetailAdmission() async {
        await state.waitForDetailAdmission()
    }

    func releaseDetail() async {
        await state.releaseDetail()
    }

    func suspendNextRefresh() async {
        await state.suspendNextRefresh()
    }

    func waitForRefreshAdmission() async {
        await state.waitForRefreshAdmission()
    }

    func releaseRefresh() async {
        await state.releaseRefresh()
    }
}

private actor AppLocalRuntimeCoreState {
    private let inventory: LocalRuntimeResourceInventory
    private let after: LocalRuntimeResourceInventory
    private var inspected: LocalContainerResourceID?
    private var plan: LocalRuntimeActionPlan?
    private var confirmation: LocalRuntimeActionConfirmation?
    private let suspendDetail: Bool
    private var detailAdmitted = false
    private var detailContinuation: CheckedContinuation<Void, Never>?
    private let failAfterRefresh: Bool
    private var refreshCount = 0
    private var shouldSuspendNextRefresh = false
    private var refreshAdmitted = false
    private var refreshContinuation: CheckedContinuation<Void, Never>?

    init(
        binding: AppleContainerRuntimeBinding,
        suspendDetail: Bool,
        failAfterRefresh: Bool
    ) throws {
        self.suspendDetail = suspendDetail
        self.failAfterRefresh = failAfterRefresh
        let sampledAt = Date(timeIntervalSince1970: 100)
        let provenance = LocalRuntimeResourceProvenance(
            binding: binding,
            sampledAt: sampledAt
        )
        let container = LocalContainerSummary(
            id: try LocalContainerResourceID("capsule-g6-app-container"),
            imageReference: "capsule-g6/image:one",
            state: .stopped,
            createdAt: nil,
            labels: [:],
            mountCount: 0,
            networkCount: 0
        )
        let image = LocalImageSummary(
            reference: try LocalImageReference("capsule-g6/image:one"),
            digest: "sha256:abc",
            createdAt: nil,
            variants: []
        )
        inventory = LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: sampledAt,
            containers: .available([container], provenance: provenance),
            images: .available([image], provenance: provenance)
        )
        after = LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: Date(timeIntervalSince1970: 300),
            containers: .available([], provenance: provenance),
            images: .available([image], provenance: provenance)
        )
    }

    func currentInventory() async throws -> LocalRuntimeResourceInventory {
        if shouldSuspendNextRefresh {
            shouldSuspendNextRefresh = false
            refreshAdmitted = true
            await withCheckedContinuation { refreshContinuation = $0 }
        }
        defer { refreshCount += 1 }
        if failAfterRefresh && refreshCount > 0 {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
        return inventory
    }

    func inspectContainer(
        _ identity: LocalContainerIdentity
    ) async throws -> LocalContainerDetail {
        inspected = identity.id
        await awaitDetailReleaseIfNeeded()
        guard let container = inventory.containers.values.first else {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
        return LocalContainerDetail(
            summary: container,
            mountSources: [],
            networkNames: [],
            readOnly: false,
            runtimeHandler: nil
        )
    }

    func prepare(
        intent: LocalRuntimeActionIntent,
        sampledAt: Date
    ) throws -> LocalRuntimeActionPlan {
        guard case .containerDelete(let identity, let force) = intent.action else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        let request = try LocalRuntimeActionRequest(
            id: intent.id,
            executableURL: intent.expectedBinding.binary.executableURL,
            binding: intent.expectedBinding,
            action: .containerDelete(identity, force: force),
            baselineSampledAt: identity.sampledAt,
            timeoutSeconds: 30
        )
        let impact = LocalRuntimeActionImpact(
            binding: intent.expectedBinding,
            sampledAt: sampledAt,
            risk: .elevated,
            targets: [.init(kind: .container, id: identity.id.rawValue, state: "stopped")],
            dependencies: [],
            running: false,
            inUse: false,
            force: force,
            irreversible: true,
            dataLossRisk: true,
            recoveryGuidance: "No rollback."
        )
        let value = LocalRuntimeActionPlan(
            request: request,
            impact: impact,
            preview: try LocalRuntimeActionAdapter().preview(request),
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
        plan = value
        return value
    }

    func execute(
        plan value: LocalRuntimeActionPlan,
        confirmation valueConfirmation: LocalRuntimeActionConfirmation
    ) -> LocalRuntimeActionOutcome {
        plan = value
        confirmation = valueConfirmation
        return LocalRuntimeActionOutcome(
            planID: value.id,
            requestID: value.request.id,
            processResult: nil,
            verification: .verified(after),
            auditPersistenceFailed: false
        )
    }

    func inspectedIdentity() -> LocalContainerResourceID? { inspected }
    func executedPlan() -> LocalRuntimeActionPlan? { plan }
    func executedConfirmation() -> LocalRuntimeActionConfirmation? { confirmation }

    func awaitDetailReleaseIfNeeded() async {
        guard suspendDetail else { return }
        detailAdmitted = true
        await withCheckedContinuation { detailContinuation = $0 }
    }

    func waitForDetailAdmission() async {
        while !detailAdmitted { await Task.yield() }
    }

    func releaseDetail() {
        detailContinuation?.resume()
        detailContinuation = nil
    }

    func suspendNextRefresh() {
        shouldSuspendNextRefresh = true
        refreshAdmitted = false
    }

    func waitForRefreshAdmission() async {
        while !refreshAdmitted { await Task.yield() }
    }

    func releaseRefresh() {
        refreshContinuation?.resume()
        refreshContinuation = nil
    }
}

private struct AppGate7ActionState: Sendable {
    let dependencies: LocalRuntimeCoreDependencies
    private let recorder = AppGate7ActionRecorder()

    init(inventory: LocalRuntimeResourceInventory) {
        let recorder = recorder
        dependencies = LocalRuntimeCoreDependencies(
            refresh: { _, _ in inventory },
            inspectContainer: { _, _, _ in throw LocalRuntimeActionFailure.truthUnavailable },
            inspectImage: { _, _, _ in throw LocalRuntimeActionFailure.truthUnavailable },
            stats: { _ in throw LocalRuntimeActionFailure.truthUnavailable },
            logs: { _ in throw LocalRuntimeActionFailure.truthUnavailable },
            prepareContainer: { _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            executeContainer: { _, _, _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            prepareImage: { _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            executeImage: { _, _, _, _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            prepareSystem: { _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            executeSystem: { _, _, _, _ in throw LocalRuntimeActionFailure.invalidRequest },
            prepareResource: { intent, sampledAt in
                try Self.resourcePlan(intent: intent, inventory: inventory, sampledAt: sampledAt)
            },
            executeResource: { plan, confirmation, _, _ in
                await recorder.capture(confirmation)
                return LocalResourceActionOutcome(
                    planID: plan.id,
                    requestID: plan.request.id,
                    processResult: nil,
                    verification: .verified(inventory),
                    auditPersistenceFailed: false,
                    history: .init(
                        action: "volumeCreate",
                        targets: plan.impact.targets.map(\.id),
                        outcome: "verified"
                    )
                )
            },
            prepareRegistry: { intent, sampledAt in
                try Self.registryPlan(intent: intent, inventory: inventory, sampledAt: sampledAt)
            },
            executeRegistry: { plan, _, secret, _, _ in
                if let secret {
                    await recorder.captureRegistrySecret(
                        String(decoding: try await secret.take(), as: UTF8.self)
                    )
                }
                return LocalRegistryActionOutcome(
                    planID: plan.id,
                    requestID: plan.request.id,
                    processResult: nil,
                    verification: .verified(inventory),
                    auditPersistenceFailed: false,
                    history: .init(
                        action: "registryLogin",
                        endpoint: "localhost:5000",
                        account: "capsule-private-account",
                        outcome: "verified"
                    )
                )
            },
            cancelAll: {}
        )
    }

    func resourceConfirmation() async -> LocalResourceActionConfirmation? {
        await recorder.resourceConfirmation()
    }

    func registrySecret() async -> String? { await recorder.registrySecret() }

    private static func resourcePlan(
        intent: LocalResourceActionIntent,
        inventory: LocalRuntimeResourceInventory,
        sampledAt: Date
    ) throws -> LocalResourceActionPlan {
        let request = try LocalResourceActionRequest(
            id: intent.id,
            executableURL: inventory.binding.binary.executableURL,
            binding: inventory.binding,
            action: intent.action,
            baselineSampledAt: inventory.volumes.provenance?.sampledAt ?? sampledAt,
            timeoutSeconds: intent.timeoutSeconds
        )
        let impact = LocalRuntimeActionImpact(
            binding: inventory.binding,
            sampledAt: sampledAt,
            risk: .standard,
            targets: [.init(kind: .volume, id: "capsule-g7-app-volume", state: "absent")],
            dependencies: [],
            running: false,
            inUse: false,
            force: false,
            irreversible: false,
            dataLossRisk: false,
            recoveryGuidance: "Delete the volume if no longer needed."
        )
        return LocalResourceActionPlan(
            request: request,
            impact: impact,
            preview: try AppleContainerResourceActionAdapter().preview(request),
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
    }

    private static func registryPlan(
        intent: LocalRegistryActionIntent,
        inventory: LocalRuntimeResourceInventory,
        sampledAt: Date
    ) throws -> LocalRegistryActionPlan {
        let request = try LocalRegistryActionRequest(
            id: intent.id,
            executableURL: inventory.binding.binary.executableURL,
            binding: inventory.binding,
            action: intent.action,
            baselineSampledAt: inventory.registries.provenance?.sampledAt ?? sampledAt,
            timeoutSeconds: intent.timeoutSeconds
        )
        let impact = LocalRuntimeActionImpact(
            binding: inventory.binding,
            sampledAt: sampledAt,
            risk: .standard,
            targets: [.init(kind: .registry, id: "localhost:5000", state: "capsule-private-account")],
            dependencies: [],
            running: false,
            inUse: false,
            force: false,
            irreversible: false,
            dataLossRisk: false,
            recoveryGuidance: "Log out when no longer needed."
        )
        return LocalRegistryActionPlan(
            request: request,
            impact: impact,
            preview: try AppleContainerRegistryActionAdapter().preview(request),
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
    }
}

private actor AppGate7ActionRecorder {
    private var confirmation: LocalResourceActionConfirmation?
    private var secret: String?

    func capture(_ value: LocalResourceActionConfirmation) { confirmation = value }
    func captureRegistrySecret(_ value: String) { secret = value }
    func resourceConfirmation() -> LocalResourceActionConfirmation? { confirmation }
    func registrySecret() -> String? { secret }
}

private func appEmptyInventory(
    binding: AppleContainerRuntimeBinding,
    sampledAt: Date
) -> LocalRuntimeResourceInventory {
    let provenance = LocalRuntimeResourceProvenance(binding: binding, sampledAt: sampledAt)
    return LocalRuntimeResourceInventory(
        binding: binding,
        attemptedAt: sampledAt,
        containers: .available([], provenance: provenance),
        images: .available([], provenance: provenance),
        volumes: .available([], provenance: provenance),
        networks: .available([], provenance: provenance),
        registries: .available([], provenance: provenance)
    )
}

private func appRuntimeBinding() throws -> AppleContainerRuntimeBinding {
    let version = AppleContainerVersionInfo(
        version: try AppleContainerVersion.parse("1.1.0"),
        buildType: "release",
        commit: "fixture"
    )
    return AppleContainerRuntimeBinding(
        host: AppleContainerHostPlatform(
            operatingSystemVersion: OperatingSystemVersion(
                majorVersion: 27,
                minorVersion: 0,
                patchVersion: 0
            ),
            buildVersion: "fixture-build",
            architecture: "arm64"
        ),
        binary: AppleContainerBinaryIdentity(
            executableURL: URL(fileURLWithPath: "/tmp/container"),
            fileSystemIdentifier: "fixture:container",
            sizeBytes: 1,
            modificationDate: Date(timeIntervalSince1970: 1)
        ),
        surface: try AppleContainerCLISurface.proven(version: version),
        service: AppleContainerServiceInfo(
            state: .running,
            apiServerVersion: "1.1.0",
            buildType: "release",
            commit: "fixture"
        )
    )
}

private actor AppLocalRuntimeMetadata: AppleOfficialReleaseProviding {
    let release: AppleOfficialRelease
    init(release: AppleOfficialRelease) { self.release = release }
    func latestStableRelease() async throws -> AppleOfficialRelease { release }
}

private actor AppLocalRuntimeEnvironment: RuntimeUpdateEnvironmentProviding {
    private let initial: RuntimeUpdateEnvironmentEvidence
    private let updated: RuntimeUpdateEnvironmentEvidence
    private let artifactURL: URL
    private let downloadFailure: RuntimeUpdateFailure?
    private var captures = 0
    private var handoffs = 0

    init(
        initial: RuntimeUpdateEnvironmentEvidence,
        updated: RuntimeUpdateEnvironmentEvidence,
        artifactURL: URL,
        downloadFailure: RuntimeUpdateFailure?
    ) {
        self.initial = initial
        self.updated = updated
        self.artifactURL = artifactURL
        self.downloadFailure = downloadFailure
    }

    func captureEnvironment() async throws -> RuntimeUpdateEnvironmentEvidence {
        defer { captures += 1 }
        return captures >= 3 ? updated : initial
    }

    func download(_ asset: AppleOfficialInstallerAsset) async throws -> RuntimeDownloadedArtifact {
        if let downloadFailure { throw downloadFailure }
        let data = Data("capsule-app-artifact".utf8)
        try data.write(to: artifactURL, options: .atomic)
        return RuntimeDownloadedArtifact(
            fileURL: artifactURL,
            sizeBytes: Int64(data.count)
        )
    }

    func verifyPackageSignature(at fileURL: URL) async throws -> Bool { true }

    func handoffToInstaller(
        artifactURL: URL,
        installerApplicationURL: URL
    ) async throws -> RuntimeInstallerHandoff {
        handoffs += 1
        return RuntimeInstallerHandoff(acceptedAt: Date())
    }

    func observePostUpdate(target: AppleContainerVersion) async throws -> RuntimePostUpdateObservation {
        RuntimePostUpdateObservation(environment: updated, cliSmokeSucceeded: true)
    }

    func cleanup(artifact: RuntimeDownloadedArtifact) async {
        try? FileManager.default.removeItem(at: artifact.fileURL)
    }

    func handoffCount() -> Int { handoffs }
}

private struct AppUpdateFixture {
    let environment: RuntimeUpdateEnvironmentEvidence
    let release: AppleOfficialRelease
}

private func makeAppUpdateFixture(current: String, target: String) -> AppUpdateFixture {
    let version = try! AppleContainerVersion.parse(current)
    let targetVersion = try! AppleContainerVersion.parse(target)
    let tools = RuntimeUpdateToolset(
        packageVerifier: appTool("/tmp/pkgutil"),
        installerPresenter: appTool("/tmp/open"),
        installerApplication: appTool("/tmp/Installer.app")
    )
    let discovery = LocalRuntimeDiscoverySnapshot(
        platform: AppleContainerHostPlatform(
            operatingSystemVersion: OperatingSystemVersion(
                majorVersion: 27,
                minorVersion: 0,
                patchVersion: 0
            ),
            buildVersion: "fixture-build",
            architecture: "arm64"
        ),
        hostSupport: .supported,
        binaryState: .installed(AppleContainerBinaryIdentity(
            executableURL: URL(fileURLWithPath: "/tmp/container"),
            fileSystemIdentifier: "fixture:container",
            sizeBytes: 1,
            modificationDate: Date(timeIntervalSince1970: 1)
        )),
        versionState: .installed(AppleContainerVersionInfo(
            version: version,
            buildType: "release",
            commit: "fixture"
        )),
        serviceState: AppleContainerServiceDiscoveryState(info: AppleContainerServiceInfo(
            state: .stopped,
            apiServerVersion: nil,
            buildType: nil,
            commit: nil
        )),
        capabilities: AppleContainerCapabilitySnapshot(
            values: Set(AppleContainerCapability.allCases)
        ),
        runningResources: .notAvailable(.serviceNotRunning),
        sampledAt: Date(timeIntervalSince1970: 2),
        issues: []
    )
    let data = Data("capsule-app-artifact".utf8)
    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let name = "container-\(target)-installer-signed.pkg"
    let release = AppleOfficialRelease(
        id: 1,
        repository: "apple/container",
        version: targetVersion,
        publishedAt: Date(timeIntervalSince1970: 1),
        releaseURL: URL(string: "https://github.com/apple/container/releases/tag/\(target)")!,
        asset: AppleOfficialInstallerAsset(
            id: 2,
            name: name,
            sizeBytes: Int64(data.count),
            sha256: digest,
            downloadURL: URL(
                string: "https://github.com/apple/container/releases/download/\(target)/\(name)"
            )!
        ),
        fetchedAt: Date(timeIntervalSince1970: 2)
    )
    return AppUpdateFixture(
        environment: RuntimeUpdateEnvironmentEvidence(
            discovery: discovery,
            receipt: RuntimePackageReceipt(
                identifier: "com.apple.container-installer",
                version: version,
                installTime: Date(timeIntervalSince1970: 1)
            ),
            tools: tools
        ),
        release: release
    )
}

private func appTool(_ path: String) -> RuntimeUpdateToolIdentity {
    RuntimeUpdateToolIdentity(
        executableURL: URL(fileURLWithPath: path),
        fileSystemIdentifier: path,
        sizeBytes: 1,
        modificationDate: Date(timeIntervalSince1970: 1)
    )
}
