import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerMutationCoordinatorTests: XCTestCase {
    func testExitZeroRefreshesAndPublishesVerifiedTruth() async throws {
        let fixture = try await Fixture()
        let request = try fixture.request()
        await fixture.executor.setMutationResult(exitStatus: 0)

        let outcome = try await fixture.coordinator.mutate(
            request: request,
            verificationSampledAt: Date(timeIntervalSince1970: 600)
        )

        XCTAssertEqual(outcome.remoteResult?.exitStatus, 0)
        guard case .verified(let snapshot) = outcome.verification else {
            return XCTFail("Expected verified truth")
        }
        XCTAssertEqual(snapshot.sampledAt, Date(timeIntervalSince1970: 600))
        let state = await fixture.coordinator.state(for: fixture.host.id)
        XCTAssertEqual(state.lastSuccess, snapshot)
    }

    func testNonZeroResultIsPreservedAndStillRefreshesForPartialApplication() async throws {
        let fixture = try await Fixture()
        let request = try fixture.request()
        await fixture.executor.setMutationResult(
            exitStatus: 1,
            standardOutput: "first target changed",
            standardError: "second target failed"
        )

        let outcome = try await fixture.coordinator.mutate(
            request: request,
            verificationSampledAt: Date(timeIntervalSince1970: 601)
        )

        XCTAssertEqual(outcome.remoteResult?.exitStatus, 1)
        XCTAssertEqual(outcome.remoteResult?.standardOutput, "first target changed")
        guard case .verified(let snapshot) = outcome.verification else {
            return XCTFail("Expected refreshed truth after non-zero")
        }
        XCTAssertEqual(snapshot.sampledAt, Date(timeIntervalSince1970: 601))
        let document = await fixture.core.store.currentDocument()
        let encoded = try JSONEncoder.capsule.encode(document.auditRecords)
        let auditText = String(decoding: encoded, as: UTF8.self)
        XCTAssertFalse(auditText.contains("first target changed"))
        XCTAssertFalse(auditText.contains("second target failed"))
    }

    func testExitZeroWithRefreshFailureIsExecutedUnconfirmed() async throws {
        let fixture = try await Fixture()
        let request = try fixture.request()
        await fixture.executor.setMutationResult(exitStatus: 0)
        await fixture.executor.failRefreshAfterMutation(.daemonUnavailable)

        let outcome = try await fixture.coordinator.mutate(
            request: request,
            verificationSampledAt: Date(timeIntervalSince1970: 602)
        )

        XCTAssertEqual(outcome.remoteResult?.exitStatus, 0)
        XCTAssertEqual(outcome.verification, .executedUnconfirmed(.daemonUnavailable))
        guard case .failure(let lastSuccess, _, _, let failure) =
                await fixture.coordinator.state(for: fixture.host.id) else {
            return XCTFail("Expected Last-Known failure state")
        }
        XCTAssertEqual(lastSuccess?.sampledAt, fixture.baseline.sampledAt)
        XCTAssertEqual(failure, .daemonUnavailable)
    }

    func testRefreshWithoutExpectedStateIsExecutedUnconfirmed() async throws {
        let fixture = try await Fixture()
        let container = try XCTUnwrap(fixture.baseline.containers.first)
        let request = try fixture.request(
            .containerStop(container.identity, timeoutSeconds: 10)
        )
        await fixture.executor.setMutationResult(exitStatus: 0)

        let outcome = try await fixture.coordinator.mutate(
            request: request,
            verificationSampledAt: Date(timeIntervalSince1970: 604)
        )

        XCTAssertEqual(outcome.remoteResult?.exitStatus, 0)
        XCTAssertEqual(
            outcome.verification,
            .executedUnconfirmed(.postActionVerificationFailed)
        )
    }

    func testComposeVerificationRequiresEveryRequestedService() async throws {
        let fixture = try await Fixture()
        let project = try XCTUnwrap(fixture.baseline.composeProjects.first)
        let request = try fixture.request(
            .composeUp(
                project.identity,
                services: ["web", "worker"],
                forceRecreate: false,
                removeOrphans: false
            )
        )
        await fixture.executor.setMutationResult(exitStatus: 1)

        let outcome = try await fixture.coordinator.mutate(
            request: request,
            verificationSampledAt: Date(timeIntervalSince1970: 605)
        )

        XCTAssertEqual(outcome.remoteResult?.exitStatus, 1)
        XCTAssertEqual(
            outcome.verification,
            .executedUnconfirmed(.postActionVerificationFailed)
        )
    }

    func testNonStatefulActionsRequireRemoteExitZero() async throws {
        let fixture = try await Fixture()
        let container = try XCTUnwrap(fixture.baseline.containers.first)
        let request = try fixture.request(
            .containerExec(
                container.identity,
                executable: "false",
                arguments: []
            )
        )
        await fixture.executor.setMutationResult(exitStatus: 1)

        let outcome = try await fixture.coordinator.mutate(
            request: request,
            verificationSampledAt: Date(timeIntervalSince1970: 606)
        )

        XCTAssertEqual(
            outcome.verification,
            .executedUnconfirmed(.postActionVerificationFailed)
        )
    }

    func testCancellationWithoutRemoteResultIsUnknownAndAttemptsRefresh() async throws {
        let fixture = try await Fixture()
        let request = try fixture.request()
        await fixture.executor.setMutationFailure(.ssh(.operationCancelled))

        let outcome = try await fixture.coordinator.mutate(
            request: request,
            verificationSampledAt: Date(timeIntervalSince1970: 603)
        )

        XCTAssertNil(outcome.remoteResult)
        guard case .outcomeUnknown(let refresh, let failure) = outcome.verification else {
            return XCTFail("Expected unknown outcome")
        }
        XCTAssertEqual(failure, .ssh(.operationCancelled))
        XCTAssertEqual(refresh?.sampledAt, Date(timeIntervalSince1970: 603))
    }

    func testStaleBaselineBlocksBeforeMutationExecution() async throws {
        let fixture = try await Fixture()
        let stale = try RemoteDockerMutationRequest(
            host: fixture.host,
            action: .containerStart(
                RemoteDockerContainerIdentity(
                    hostID: fixture.host.id,
                    sampledAt: fixture.baseline.sampledAt.addingTimeInterval(-1),
                    capabilityVersion: fixture.baseline.capabilityVersion,
                    id: "container1",
                    name: "web-1"
                )
            ),
            capabilityVersion: fixture.baseline.capabilityVersion,
            baselineSampledAt: fixture.baseline.sampledAt.addingTimeInterval(-1),
            timeoutSeconds: 30
        )

        await assertRemoteDockerFailure(.requestStale) {
            _ = try await fixture.coordinator.mutate(request: stale)
        }
        let mutationCount = await fixture.executor.mutationCount()
        XCTAssertEqual(mutationCount, 0)
    }

    func testImagePullAndPrunePostconditionsUseFreshTruth() throws {
        let fixture = try ImpactFixture()
        let pulled = RemoteDockerImage(
            hostID: fixture.host.id,
            sampledAt: fixture.sampledAt,
            capabilityVersion: fixture.capability,
            id: "sha256:pulled",
            repository: "busybox",
            tag: "latest",
            digest: "<none>",
            createdAt: "now",
            size: "1MB"
        )
        let afterPull = snapshot(fixture.snapshot, images: [pulled])
        XCTAssertTrue(
            RemoteDockerMutationAction.imagePull(reference: "busybox")
                .isVerified(
                    by: afterPull,
                    remoteExitStatus: 0,
                    expectedImpact: nil
                )
        )

        let alias = RemoteDockerImage(
            hostID: fixture.host.id,
            sampledAt: fixture.sampledAt,
            capabilityVersion: fixture.capability,
            id: fixture.image.id,
            repository: "capsule",
            tag: "alias",
            digest: "<none>",
            createdAt: "now",
            size: "1MB"
        )
        let afterReferenceRemove = snapshot(
            fixture.snapshot,
            images: [alias, fixture.unusedImage]
        )
        let remove = RemoteDockerMutationAction.imageRemove(
            fixture.image.identity,
            force: false,
            pruneChildren: true
        )
        XCTAssertTrue(
            remove.isVerified(
                by: afterReferenceRemove,
                remoteExitStatus: 0,
                expectedImpact: nil
            )
        )
        XCTAssertFalse(
            remove.isVerified(
                by: fixture.snapshot,
                remoteExitStatus: 0,
                expectedImpact: nil
            )
        )

        let pruneImpact = RemoteDockerMutationImpact(
            hostID: fixture.host.id,
            sampledAt: fixture.sampledAt,
            capabilityVersion: fixture.capability,
            risk: .elevated,
            targets: [
                RemoteDockerMutationImpactObject(
                    kind: .image,
                    id: fixture.unusedImage.id,
                    name: fixture.unusedImage.identity.reference,
                    state: "available"
                )
            ],
            irreversible: true,
            recoveryGuidance: "Pull or rebuild pruned images again."
        )

        let afterPrune = snapshot(
            fixture.snapshot,
            images: [fixture.image]
        )
        XCTAssertTrue(
            RemoteDockerMutationAction.imagePrune(allUnused: true)
                .isVerified(
                    by: afterPrune,
                    remoteExitStatus: 0,
                    expectedImpact: pruneImpact
                )
        )
        XCTAssertFalse(
            RemoteDockerMutationAction.imagePrune(allUnused: true)
                .isVerified(
                    by: fixture.snapshot,
                    remoteExitStatus: 0,
                    expectedImpact: pruneImpact
                )
        )
    }

    private func snapshot(
        _ source: RemoteDockerSnapshot,
        images: [RemoteDockerImage]
    ) -> RemoteDockerSnapshot {
        RemoteDockerSnapshot(
            hostID: source.hostID,
            sampledAt: source.sampledAt,
            capabilityVersion: source.capabilityVersion,
            images: images,
            containers: source.containers,
            stats: source.stats,
            composeProjects: source.composeProjects,
            composeServices: source.composeServices,
            composeContainers: source.composeContainers,
            composeAvailability: source.composeAvailability
        )
    }

}

private actor MutationCoordinatorExecutor: RemoteDockerExecuting {
    private let reads: SuccessfulRemoteDockerExecutor
    private var result = RemoteDockerMutationRemoteResult(
        requestID: UUID(),
        hostID: UUID(),
        standardOutput: "",
        standardError: "",
        exitStatus: 0,
        durationMilliseconds: 1
    )
    private var failure: RemoteDockerMutationExecutionFailure?
    private var refreshFailure: RemoteDockerFailure?
    private var didMutate = false
    private var mutations = 0

    init(hostID: UUID) {
        reads = SuccessfulRemoteDockerExecutor(hostID: hostID)
    }

    func setMutationResult(
        exitStatus: Int,
        standardOutput: String = "",
        standardError: String = ""
    ) {
        result = RemoteDockerMutationRemoteResult(
            requestID: result.requestID,
            hostID: result.hostID,
            standardOutput: standardOutput,
            standardError: standardError,
            exitStatus: exitStatus,
            durationMilliseconds: 1
        )
        failure = nil
    }

    func setMutationFailure(
        _ failure: RemoteDockerFailure,
        dispatchState: RemoteDockerMutationDispatchState = .outcomeUnknown
    ) {
        self.failure = RemoteDockerMutationExecutionFailure(
            failure: failure,
            dispatchState: dispatchState
        )
    }

    func failRefreshAfterMutation(_ failure: RemoteDockerFailure) {
        refreshFailure = failure
    }

    func execute(
        request: RemoteDockerReadRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerReadResult {
        if didMutate, let refreshFailure {
            throw refreshFailure
        }
        return try await reads.execute(
            request: request,
            credential: credential,
            unsavedPassphrase: unsavedPassphrase,
            knownHost: knownHost
        )
    }

    func execute(
        request: RemoteDockerMutationRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerMutationRemoteResult {
        mutations += 1
        didMutate = true
        if let failure { throw failure }
        return RemoteDockerMutationRemoteResult(
            requestID: request.id,
            hostID: request.hostID,
            standardOutput: result.standardOutput,
            standardError: result.standardError,
            exitStatus: result.exitStatus,
            durationMilliseconds: result.durationMilliseconds
        )
    }

    func cancel(requestID: UUID) async {}
    func cancelAll() async {}
    func activity() async -> RemoteDockerActivity { await reads.activity() }
    func mutationCount() -> Int { mutations }
}

private struct Fixture {
    let core: RemoteDockerCoordinatorFixture
    let host: CapsuleCore.Host
    let executor: MutationCoordinatorExecutor
    let coordinator: RemoteDockerCoordinator
    let baseline: RemoteDockerSnapshot

    init() async throws {
        core = try await RemoteDockerCoordinatorFixture()
        host = core.host
        executor = MutationCoordinatorExecutor(hostID: host.id)
        coordinator = RemoteDockerCoordinator(
            store: core.store,
            vault: core.vault,
            executor: executor
        )
        let refreshed = try await coordinator.refresh(
            request: RemoteDockerRefreshRequest(
                host: host,
                sampledAt: Date(timeIntervalSince1970: 500),
                timeoutSeconds: 30
            )
        )
        baseline = try XCTUnwrap(refreshed.state.lastSuccess)
    }

    func request() throws -> RemoteDockerMutationRequest {
        let container = try XCTUnwrap(baseline.containers.first)
        return try request(.containerStart(container.identity))
    }

    func request(
        _ action: RemoteDockerMutationAction
    ) throws -> RemoteDockerMutationRequest {
        try RemoteDockerMutationRequest(
            host: host,
            action: action,
            capabilityVersion: baseline.capabilityVersion,
            baselineSampledAt: baseline.sampledAt,
            timeoutSeconds: 30
        )
    }
}
