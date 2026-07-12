import Foundation
import XCTest
@testable import CapsuleCore

final class LocalRuntimeActionTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")

    func testContainerMutationRendererUsesOnlyTypedOfficialArgv() throws {
        let fixture = try makeFixture(sampledAt: 100, state: .stopped)
        let adapter = LocalRuntimeActionAdapter()
        let image = try imageIdentity(fixture.inventory)
        let run = try request(
            .containerRun(
                LocalContainerRunOptions(
                    id: LocalContainerResourceID("capsule-g6-new"),
                    image: image,
                    initArguments: ["sleep", "30"]
                )
            ),
            inventory: fixture.inventory
        )
        let target = try containerIdentity(fixture.inventory)

        XCTAssertEqual(
            try adapter.render(run).arguments,
            [
                "run", "--detach", "--name", "capsule-g6-new",
                "--progress", "plain", "capsule-g6/image:one", "sleep", "30"
            ]
        )
        XCTAssertEqual(
            try adapter.render(request(.containerStart(target), inventory: fixture.inventory)).arguments,
            ["start", "capsule-g6-one"]
        )
        XCTAssertEqual(
            try adapter.render(
                request(
                    .containerStop(target, timeoutSeconds: 9),
                    inventory: fixture.inventory
                )
            ).arguments,
            ["stop", "--time", "9", "capsule-g6-one"]
        )
        XCTAssertEqual(
            try adapter.render(request(.containerKill(target), inventory: fixture.inventory)).arguments,
            ["kill", "capsule-g6-one"]
        )
        XCTAssertEqual(
            try adapter.render(
                request(.containerDelete(target, force: true), inventory: fixture.inventory)
            ).arguments,
            ["delete", "--force", "capsule-g6-one"]
        )
        XCTAssertEqual(try adapter.render(run).environment, .empty)
    }

    func testRunRequiresBoundLocalImageAndRejectsUnsafeArguments() throws {
        let fixture = try makeFixture(sampledAt: 100, state: .stopped)
        let image = try imageIdentity(fixture.inventory)

        XCTAssertThrowsError(
            try LocalContainerRunOptions(
                id: LocalContainerResourceID("capsule-g6-new"),
                image: image,
                initArguments: ["bad\nargument"]
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .invalidRequest)
        }

        let staleImage = try LocalImageIdentity(
            binding: fixture.inventory.binding,
            sampledAt: Date(timeIntervalSince1970: 99),
            reference: image.reference,
            digest: image.digest
        )
        XCTAssertThrowsError(
            try request(
                .containerRun(
                    LocalContainerRunOptions(
                        id: LocalContainerResourceID("capsule-g6-new"),
                        image: staleImage,
                        initArguments: []
                    )
                ),
                inventory: fixture.inventory
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .requestStale)
        }
    }

    func testDeleteImpactBindsExactStateDependenciesAndDataLoss() async throws {
        let fixture = try makeFixture(sampledAt: 100, state: .running)
        let truth = ActionTruthStub(
            captures: [fixture.inventory],
            details: [fixture.detail]
        )
        let executor = ActionExecutorStub()
        let audit = ActionAuditStoreStub()
        let coordinator = LocalRuntimeActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: audit
        )
        let intent = try LocalRuntimeActionIntent(
            expectedBinding: fixture.inventory.binding,
            action: .containerDelete(
                try containerIdentity(fixture.inventory),
                force: true
            ),
            timeoutSeconds: 30
        )

        let plan = try await coordinator.prepare(
            intent: intent,
            sampledAt: Date(timeIntervalSince1970: 100)
        )

        XCTAssertEqual(plan.impact.targets.map(\.id), ["capsule-g6-one"])
        XCTAssertEqual(plan.impact.targets.map(\.state), ["running"])
        XCTAssertEqual(
            Set(plan.impact.dependencies.map { "\($0.kind.rawValue):\($0.id)" }),
            [
                "image:capsule-g6/image:one",
                "mount:/tmp/capsule-g6-data",
                "network:default"
            ]
        )
        XCTAssertEqual(plan.impact.affectedCount, 1)
        XCTAssertTrue(plan.impact.running)
        XCTAssertTrue(plan.impact.inUse)
        XCTAssertTrue(plan.impact.force)
        XCTAssertTrue(plan.impact.irreversible)
        XCTAssertTrue(plan.impact.dataLossRisk)
        XCTAssertEqual(plan.preview.arguments, ["delete", "--force", "capsule-g6-one"])
    }

    func testStateDriftAndStartAuditFailureBlockDispatch() async throws {
        let initial = try makeFixture(sampledAt: 100, state: .running)
        let drifted = try makeFixture(sampledAt: 200, state: .stopped)
        let truth = ActionTruthStub(
            captures: [initial.inventory, drifted.inventory],
            details: [initial.detail, drifted.detail]
        )
        let executor = ActionExecutorStub()
        let audit = ActionAuditStoreStub()
        let coordinator = LocalRuntimeActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: audit
        )
        let plan = try await coordinator.prepare(
            intent: try intent(.containerStop(
                containerIdentity(initial.inventory),
                timeoutSeconds: 5
            ), inventory: initial.inventory),
            sampledAt: Date(timeIntervalSince1970: 100)
        )

        do {
            _ = try await coordinator.execute(
                plan: plan,
                confirmation: .init(
                    plan: plan,
                    previewConfirmed: true,
                    elevatedConfirmed: false
                ),
                revalidationSampledAt: Date(timeIntervalSince1970: 200),
                verificationSampledAt: Date(timeIntervalSince1970: 300)
            )
            XCTFail("Expected drift failure")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .stateDrift)
        }
        let firstExecutionCount = await executor.executionCount()
        XCTAssertEqual(firstExecutionCount, 0)

        let stableTruth = ActionTruthStub(
            captures: [initial.inventory, initial.inventory],
            details: [initial.detail, initial.detail]
        )
        let failingAudit = ActionAuditStoreStub(failingKind: .localRuntimeMutationStarted)
        let secondExecutor = ActionExecutorStub()
        let second = LocalRuntimeActionCoordinator(
            truth: stableTruth,
            executor: secondExecutor,
            auditStore: failingAudit
        )
        let secondPlan = try await second.prepare(
            intent: try intent(.containerStop(
                containerIdentity(initial.inventory),
                timeoutSeconds: 5
            ), inventory: initial.inventory),
            sampledAt: Date(timeIntervalSince1970: 100)
        )
        do {
            _ = try await second.execute(
                plan: secondPlan,
                confirmation: .init(
                    plan: secondPlan,
                    previewConfirmed: true,
                    elevatedConfirmed: false
                ),
                revalidationSampledAt: Date(timeIntervalSince1970: 100),
                verificationSampledAt: Date(timeIntervalSince1970: 300)
            )
            XCTFail("Expected Audit failure")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .auditPersistenceFailed)
        }
        let secondExecutionCount = await secondExecutor.executionCount()
        XCTAssertEqual(secondExecutionCount, 0)
    }

    func testBinaryServiceCapabilityTargetAndDependencyDriftBlock() async throws {
        let initial = try makeFixture(sampledAt: 100, state: .running)
        let binaryDrift = try makeFixture(
            sampledAt: 200,
            state: .running,
            binding: makeBinding(fileSystemIdentifier: "1:99")
        )
        let serviceDrift = try makeFixture(
            sampledAt: 200,
            state: .running,
            binding: makeBinding(
                serviceCommit: "other-server"
            )
        )
        let capabilityDrift = try makeFixture(
            sampledAt: 200,
            state: .running,
            binding: makeBinding(version: "1.0.0", commit: "ee848e3")
        )
        let missingTarget = try makeFixture(
            sampledAt: 200,
            state: .running,
            includeTarget: false
        )
        let dependencyDrift = try makeFixture(
            sampledAt: 200,
            state: .running,
            mountSources: ["/tmp/capsule-g6-other"]
        )

        for drifted in [
            binaryDrift,
            serviceDrift,
            capabilityDrift,
            missingTarget,
            dependencyDrift
        ] {
            try await assertDriftBlocks(initial: initial, drifted: drifted)
        }
    }

    func testCoordinatorReturnsAllFiveTruthClassesAndAllowlistedAudit() async throws {
        let running = try makeFixture(sampledAt: 100, state: .running)
        let stopped = try makeFixture(sampledAt: 300, state: .stopped)

        let verified = try await executeStop(
            before: running,
            after: stopped,
            executor: .result(status: 0)
        )
        guard case .verified = verified.outcome.verification else {
            return XCTFail("Expected verified")
        }

        let unconfirmed = try await executeStop(
            before: running,
            after: running,
            executor: .result(status: 0)
        )
        guard case .executedUnconfirmed = unconfirmed.outcome.verification else {
            return XCTFail("Expected executedUnconfirmed")
        }

        let partial = try await executeStop(
            before: running,
            after: stopped,
            executor: .result(status: 7)
        )
        guard case .partialApplication = partial.outcome.verification else {
            return XCTFail("Expected partialApplication")
        }

        let unknown = try await executeStop(
            before: running,
            after: running,
            executor: .failure(.localProcess(.timedOut), .outcomeUnknown)
        )
        guard case .outcomeUnknown = unknown.outcome.verification else {
            return XCTFail("Expected outcomeUnknown")
        }

        let notDispatched = try await executeStop(
            before: running,
            after: running,
            executor: .failure(.localProcess(.launchFailed), .notDispatched)
        )
        guard case .notDispatched = notDispatched.outcome.verification else {
            return XCTFail("Expected notDispatched")
        }

        let records = verified.records
        XCTAssertEqual(records.map(\.kind).suffix(3), [
            .localRuntimeMutationConfirmed,
            .localRuntimeMutationStarted,
            .localRuntimeMutationSucceeded
        ])
        let serialized = records.flatMap { record in
            [record.summary] + record.details.flatMap { [$0.key, $0.value] }
        }.joined(separator: " ")
        XCTAssertFalse(serialized.contains("stdout-canary"))
        XCTAssertFalse(serialized.contains("stderr-canary"))
        XCTAssertFalse(serialized.contains("registry-secret-canary"))
        XCTAssertFalse(serialized.contains("--time"))
    }

    func testCancellationBeforeDispatchIsNotDispatched() async throws {
        let fixture = try makeFixture(sampledAt: 100, state: .running)
        let truth = ActionTruthStub(
            captures: [fixture.inventory],
            details: [fixture.detail]
        )
        let executor = ActionExecutorStub()
        let audit = ActionAuditStoreStub()
        let coordinator = LocalRuntimeActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: audit
        )
        let plan = try await coordinator.prepare(
            intent: try intent(
                .containerStop(
                    containerIdentity(fixture.inventory),
                    timeoutSeconds: 5
                ),
                inventory: fixture.inventory
            ),
            sampledAt: fixture.inventory.attemptedAt
        )
        let cancelled = ActionTruthStub(
            captures: [],
            details: []
        )
        await cancelled.setFailure(.localProcess(.cancelled))
        let cancelledCoordinator = LocalRuntimeActionCoordinator(
            truth: cancelled,
            executor: executor,
            auditStore: audit
        )

        let outcome = try await cancelledCoordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: false
            ),
            revalidationSampledAt: fixture.inventory.attemptedAt,
            verificationSampledAt: Date(timeIntervalSince1970: 200)
        )

        XCTAssertEqual(
            outcome.verification,
            .notDispatched(.localProcess(.cancelled))
        )
        let executionCount = await executor.executionCount()
        XCTAssertEqual(executionCount, 0)
    }

    private enum ExecutorBehavior {
        case result(status: Int32)
        case failure(LocalRuntimeActionFailure, LocalRuntimeActionDispatchState)
    }

    private func executeStop(
        before: ActionFixture,
        after: ActionFixture,
        executor behavior: ExecutorBehavior
    ) async throws -> (outcome: LocalRuntimeActionOutcome, records: [AuditRecord]) {
        let truth = ActionTruthStub(
            captures: [before.inventory, before.inventory, after.inventory],
            details: [before.detail, before.detail]
        )
        let executor = ActionExecutorStub()
        switch behavior {
        case .result(let status):
            await executor.setResultStatus(status)
        case .failure(let failure, let dispatch):
            await executor.setFailure(
                LocalRuntimeActionExecutionFailure(
                    failure: failure,
                    dispatchState: dispatch
                )
            )
        }
        let audit = ActionAuditStoreStub()
        let coordinator = LocalRuntimeActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: audit
        )
        let plan = try await coordinator.prepare(
            intent: try intent(
                .containerStop(containerIdentity(before.inventory), timeoutSeconds: 5),
                inventory: before.inventory
            ),
            sampledAt: before.inventory.attemptedAt
        )
        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: false
            ),
            revalidationSampledAt: before.inventory.attemptedAt,
            verificationSampledAt: after.inventory.attemptedAt
        )
        return (outcome, await audit.records())
    }

    private func assertDriftBlocks(
        initial: ActionFixture,
        drifted: ActionFixture
    ) async throws {
        let truth = ActionTruthStub(
            captures: [initial.inventory, drifted.inventory],
            details: [initial.detail, drifted.detail]
        )
        let executor = ActionExecutorStub()
        let coordinator = LocalRuntimeActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: ActionAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: try intent(
                .containerStop(
                    containerIdentity(initial.inventory),
                    timeoutSeconds: 5
                ),
                inventory: initial.inventory
            ),
            sampledAt: initial.inventory.attemptedAt
        )

        do {
            _ = try await coordinator.execute(
                plan: plan,
                confirmation: .init(
                    plan: plan,
                    previewConfirmed: true,
                    elevatedConfirmed: false
                ),
                revalidationSampledAt: drifted.inventory.attemptedAt,
                verificationSampledAt: Date(timeIntervalSince1970: 300)
            )
            XCTFail("Expected drift failure")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .stateDrift)
        }
        let executionCount = await executor.executionCount()
        XCTAssertEqual(executionCount, 0)
    }

    private func intent(
        _ action: LocalContainerAction,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalRuntimeActionIntent {
        try LocalRuntimeActionIntent(
            expectedBinding: inventory.binding,
            action: action,
            timeoutSeconds: 30
        )
    }

    private func request(
        _ action: LocalContainerAction,
        inventory: LocalRuntimeResourceInventory
    ) throws -> LocalRuntimeActionRequest {
        try LocalRuntimeActionRequest(
            executableURL: inventory.binding.binary.executableURL,
            binding: inventory.binding,
            action: action,
            baselineSampledAt: inventory.containers.provenance?.sampledAt
                ?? inventory.images.provenance!.sampledAt,
            timeoutSeconds: 30
        )
    }

    private func containerIdentity(
        _ inventory: LocalRuntimeResourceInventory
    ) throws -> LocalContainerIdentity {
        try LocalContainerIdentity(
            binding: inventory.binding,
            sampledAt: inventory.containers.provenance!.sampledAt,
            id: LocalContainerResourceID("capsule-g6-one")
        )
    }

    private func imageIdentity(
        _ inventory: LocalRuntimeResourceInventory
    ) throws -> LocalImageIdentity {
        try LocalImageIdentity(
            binding: inventory.binding,
            sampledAt: inventory.images.provenance!.sampledAt,
            reference: LocalImageReference("capsule-g6/image:one"),
            digest: "sha256:abc"
        )
    }

    private func makeFixture(
        sampledAt: TimeInterval,
        state: LocalContainerState,
        binding suppliedBinding: AppleContainerRuntimeBinding? = nil,
        includeTarget: Bool = true,
        mountSources: [String] = ["/tmp/capsule-g6-data"]
    ) throws -> ActionFixture {
        let binding = try suppliedBinding ?? makeBinding()
        let date = Date(timeIntervalSince1970: sampledAt)
        let container = LocalContainerSummary(
            id: try LocalContainerResourceID("capsule-g6-one"),
            imageReference: "capsule-g6/image:one",
            state: state,
            createdAt: Date(timeIntervalSince1970: 50),
            labels: [:],
            mountCount: 1,
            networkCount: 1
        )
        let image = LocalImageSummary(
            reference: try LocalImageReference("capsule-g6/image:one"),
            digest: "sha256:abc",
            createdAt: Date(timeIntervalSince1970: 40),
            variants: []
        )
        let provenance = LocalRuntimeResourceProvenance(
            binding: binding,
            sampledAt: date
        )
        let inventory = LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: date,
            containers: .available(
                includeTarget ? [container] : [],
                provenance: provenance
            ),
            images: .available([image], provenance: provenance)
        )
        return ActionFixture(
            inventory: inventory,
            detail: LocalContainerDetail(
                summary: container,
                mountSources: mountSources,
                networkNames: ["default"],
                readOnly: false,
                runtimeHandler: "container-runtime-linux"
            )
        )
    }

    private func makeBinding(
        fileSystemIdentifier: String = "1:2",
        service: AppleContainerServiceStateValue = .running,
        version: String = "1.1.0",
        commit: String = "5973b9c",
        serviceCommit: String = "server"
    ) throws -> AppleContainerRuntimeBinding {
        AppleContainerRuntimeBinding(
            host: AppleContainerHostPlatform(
                operatingSystemVersion: OperatingSystemVersion(
                    majorVersion: 27,
                    minorVersion: 0,
                    patchVersion: 0
                ),
                buildVersion: "fixture",
                architecture: "arm64"
            ),
            binary: AppleContainerBinaryIdentity(
                executableURL: binaryURL,
                fileSystemIdentifier: fileSystemIdentifier,
                sizeBytes: 100,
                modificationDate: Date(timeIntervalSince1970: 10)
            ),
            surface: try AppleContainerCLISurface.proven(
                version: AppleContainerVersionInfo(
                    version: AppleContainerVersion.parse(version),
                    buildType: "release",
                    commit: commit
                )
            ),
            service: AppleContainerServiceInfo(
                state: service,
                apiServerVersion: service == .running ? version : nil,
                buildType: service == .running ? "release" : nil,
                commit: service == .running ? serviceCommit : nil
            )
        )
    }
}

private struct ActionFixture {
    let inventory: LocalRuntimeResourceInventory
    let detail: LocalContainerDetail
}

private actor ActionTruthStub: LocalRuntimeTruthReading {
    private var captures: [LocalRuntimeResourceInventory]
    private var details: [LocalContainerDetail]
    private var failure: LocalRuntimeActionFailure?

    init(
        captures: [LocalRuntimeResourceInventory],
        details: [LocalContainerDetail]
    ) {
        self.captures = captures
        self.details = details
    }

    func capture(
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeResourceInventory {
        if let failure { throw failure }
        guard !captures.isEmpty else { throw LocalRuntimeActionFailure.truthUnavailable }
        return captures.removeFirst()
    }

    func inspectContainer(
        _ identity: LocalContainerIdentity,
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalContainerDetail {
        if let failure { throw failure }
        guard !details.isEmpty else { throw LocalRuntimeActionFailure.impactUnavailable }
        return details.removeFirst()
    }

    func setFailure(_ failure: LocalRuntimeActionFailure?) {
        self.failure = failure
    }
}

private actor ActionExecutorStub: LocalRuntimeActionExecuting {
    private var status: Int32 = 0
    private var failure: LocalRuntimeActionExecutionFailure?
    private var count = 0

    func execute(
        _ request: LocalRuntimeActionRequest
    ) async throws -> LocalProcessResult {
        count += 1
        if let failure { throw failure }
        let rendered = try LocalRuntimeActionAdapter().render(request)
        return LocalProcessResult(
            requestID: request.id,
            executableURL: request.executableURL,
            arguments: rendered.arguments,
            standardOutput: "stdout-canary",
            standardError: "stderr-canary registry-secret-canary",
            terminationReason: .exit,
            terminationStatus: status,
            durationMilliseconds: 4
        )
    }

    func setResultStatus(_ status: Int32) { self.status = status }
    func setFailure(_ failure: LocalRuntimeActionExecutionFailure?) {
        self.failure = failure
    }
    func executionCount() -> Int { count }
}

private actor ActionAuditStoreStub: LocalRuntimeAuditStoring {
    private var values: [AuditRecord] = []
    private let failingKind: AuditKind?

    init(failingKind: AuditKind? = nil) {
        self.failingKind = failingKind
    }

    func appendAudit(_ record: AuditRecord) async throws {
        if record.kind == failingKind { throw LocalRuntimeActionFailure.auditPersistenceFailed }
        values.append(record)
    }

    func records() -> [AuditRecord] { values }
}
