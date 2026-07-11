import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

@MainActor
final class AppModelRemoteDockerTests: XCTestCase {
    func testImageRowsRemainDistinctForMultipleTagsOfOneImageID() {
        let hostID = UUID()
        let sampledAt = Date(timeIntervalSince1970: 1_000)
        let capability = RemoteDockerCapabilityVersion(
            dockerCLI: try? RemoteDockerSemanticVersion.parse("27.5.1"),
            engine: try? RemoteDockerSemanticVersion.parse("27.5.1"),
            apiVersion: "1.47",
            compose: try? RemoteDockerSemanticVersion.parse("2.32.4"),
            capabilities: [.imageJSON, .imageMutations]
        )
        let original = RemoteDockerImageIdentity(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "sha256:shared",
            reference: "fixture/remove:1"
        )
        let tagged = RemoteDockerImageIdentity(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: original.id,
            reference: "fixture/ui-tagged:1"
        )

        XCTAssertNotEqual(original.presentationIdentity, tagged.presentationIdentity)
        XCTAssertEqual(tagged.reference, "fixture/ui-tagged:1")
    }

    func testHostSelectionWaitsForCleanupAndRejectsLateSuccess() async throws {
        let fixture = try await AppModelRemoteDockerFixture()
        fixture.model.selectedHostID = fixture.firstHost.id
        await fixture.executor.blockNextExecution()

        let refresh = Task {
            await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        }
        await fixture.executor.waitForExecutionCount(1)
        let selection = Task {
            await fixture.model.selectHost(fixture.secondHost.id)
        }
        await fixture.executor.waitForCancellation()

        XCTAssertEqual(fixture.model.selectedHostID, fixture.firstHost.id)
        await fixture.executor.releaseBlockedExecution()
        await refresh.value
        await selection.value

        XCTAssertEqual(fixture.model.selectedHostID, fixture.secondHost.id)
        XCTAssertEqual(
            fixture.model.remoteDockerPresentation(for: fixture.firstHost).state,
            .neverRefreshed
        )
        XCTAssertNil(fixture.model.activeRemoteDockerRequest)
        let activity = await fixture.executor.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testRefreshAndTypedDetailRemainBoundToHost() async throws {
        let fixture = try await AppModelRemoteDockerFixture()

        await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        let presentation = fixture.model.remoteDockerPresentation(
            for: fixture.firstHost
        )
        let snapshot = try XCTUnwrap(presentation.state.lastSuccess)
        XCTAssertEqual(presentation.host, fixture.firstHost)
        XCTAssertEqual(snapshot.hostID, fixture.firstHost.id)
        XCTAssertTrue(snapshot.images.allSatisfy { $0.hostID == fixture.firstHost.id })
        XCTAssertTrue(snapshot.containers.allSatisfy { $0.hostID == fixture.firstHost.id })

        let container = try XCTUnwrap(snapshot.containers.first)
        await fixture.model.readRemoteDocker(
            .containerInspect(container.identity),
            hostID: fixture.firstHost.id
        )
        let detail = fixture.model.remoteDockerPresentation(
            for: fixture.firstHost
        ).detail
        guard case .succeeded(let result) = detail,
              case .inspect(let inspect) = result.payload else {
            XCTFail("Expected typed inspect result")
            return
        }
        XCTAssertEqual(result.hostID, fixture.firstHost.id)
        XCTAssertEqual(inspect.hostID, fixture.firstHost.id)
        XCTAssertEqual(inspect.id, container.id)
        XCTAssertNil(fixture.model.activeRemoteDockerRequest)
    }

    func testFailureRetainsLastKnownAndFreshnessBecomesStale() async throws {
        let fixture = try await AppModelRemoteDockerFixture()
        fixture.model.freshnessNow = Date(timeIntervalSince1970: 0)
        await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        let success = fixture.model.remoteDockerPresentation(for: fixture.firstHost)
        let snapshot = try XCTUnwrap(success.state.lastSuccess)
        XCTAssertGreaterThanOrEqual(fixture.model.freshnessNow, snapshot.sampledAt)
        XCTAssertEqual(
            success.freshness(now: fixture.model.freshnessNow).state,
            .fresh
        )

        fixture.model.freshnessNow = snapshot.sampledAt.addingTimeInterval(
            HostRefreshPolicy.staleInterval + 1
        )
        XCTAssertEqual(
            fixture.model.remoteDockerPresentation(for: fixture.firstHost)
                .freshness(now: fixture.model.freshnessNow).state,
            .stale
        )

        await fixture.executor.failNext(.daemonUnavailable)
        await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        let failed = fixture.model.remoteDockerPresentation(for: fixture.firstHost)
        let freshness = failed.freshness(now: Date())
        XCTAssertEqual(freshness.state, .lastKnown)
        XCTAssertEqual(freshness.failure, .daemonUnavailable)
        XCTAssertEqual(failed.state.lastSuccess, snapshot)
    }

    func testTrustAndPassphraseResumeExactRefreshRequest() async throws {
        let trustFixture = try await AppModelRemoteDockerFixture()
        await trustFixture.executor.failNext(
            .ssh(.trustRequired(.remoteDockerFixture))
        )
        await trustFixture.model.refreshRemoteDocker(
            hostID: trustFixture.firstHost.id
        )
        let trustRequest = try XCTUnwrap(
            trustFixture.model.pendingTrust?.remoteDockerRefreshRequest
        )

        await trustFixture.model.acceptPendingTrust()
        let trustRequestIDs = await trustFixture.executor.requestIDs()
        XCTAssertGreaterThan(trustRequestIDs.count, 1)
        XCTAssertTrue(trustRequestIDs.allSatisfy { $0 == trustRequest.id })
        XCTAssertNotNil(
            trustFixture.model.remoteDockerPresentation(
                for: trustFixture.firstHost
            ).state.lastSuccess
        )

        let passphraseFixture = try await AppModelRemoteDockerFixture(
            credentialKind: .privateKeyWithPassphrase
        )
        await passphraseFixture.model.refreshRemoteDocker(
            hostID: passphraseFixture.firstHost.id
        )
        guard case .remoteDockerRefresh(let passphraseRequest) =
                passphraseFixture.model.pendingPassphrase else {
            XCTFail("Expected Docker passphrase request")
            return
        }
        await passphraseFixture.model.refreshRemoteDocker(
            request: passphraseRequest,
            unsavedPassphrase: "one-time-passphrase"
        )
        let passphraseRequestIDs = await passphraseFixture.executor.requestIDs()
        XCTAssertTrue(passphraseRequestIDs.allSatisfy {
            $0 == passphraseRequest.id
        })
        let passphrases = await passphraseFixture.executor.passphrases()
        XCTAssertEqual(passphrases.first, Data("one-time-passphrase".utf8))
    }

    func testMutationReviewAndExecutionPublishVerifiedCLITruth() async throws {
        let fixture = try await AppModelRemoteDockerFixture()
        await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        let snapshot = try XCTUnwrap(
            fixture.model.remoteDockerPresentation(for: fixture.firstHost)
                .state.lastSuccess
        )
        let container = try XCTUnwrap(snapshot.containers.first)

        await fixture.model.prepareRemoteDockerMutation(
            .containerStop(container.identity, timeoutSeconds: 10),
            hostID: fixture.firstHost.id
        )
        guard case .reviewing(let plan) = fixture.model
            .remoteDockerPresentation(for: fixture.firstHost).mutation else {
            XCTFail("Expected immutable mutation review")
            return
        }
        XCTAssertEqual(plan.request.host, fixture.firstHost)
        XCTAssertEqual(plan.impact.hostID, fixture.firstHost.id)
        XCTAssertEqual(plan.impact.targets.map(\.id), [container.id])

        await fixture.model.executeRemoteDockerMutation(
            plan: plan,
            elevatedConfirmed: false
        )
        guard case .finished(let completedPlan, let outcome) = fixture.model
            .remoteDockerPresentation(for: fixture.firstHost).mutation else {
            XCTFail("Expected mutation result")
            return
        }
        XCTAssertEqual(completedPlan, plan)
        XCTAssertEqual(outcome.requestID, plan.request.id)
        guard case .verified(let refreshed) = outcome.verification else {
            XCTFail("Expected post-action CLI verification")
            return
        }
        XCTAssertEqual(
            refreshed.containers.first(where: { $0.id == container.id })?.state,
            "exited"
        )
        XCTAssertEqual(
            fixture.model.remoteDockerPresentation(for: fixture.firstHost)
                .state.lastSuccess,
            refreshed
        )
        let mutationRequestIDs = await fixture.executor.mutationRequestIDs()
        XCTAssertTrue(mutationRequestIDs.allSatisfy { $0 == plan.request.id })
    }

    func testMutationTrustResumePreservesIntentAndPlan() async throws {
        let fixture = try await AppModelRemoteDockerFixture()
        await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        let container = try XCTUnwrap(
            fixture.model.remoteDockerPresentation(for: fixture.firstHost)
                .state.lastSuccess?.containers.first
        )
        await fixture.executor.failNext(
            .ssh(.trustRequired(.remoteDockerFixture))
        )

        await fixture.model.prepareRemoteDockerMutation(
            .containerStop(container.identity, timeoutSeconds: nil),
            hostID: fixture.firstHost.id
        )
        let pendingIntent = try XCTUnwrap(
            fixture.model.pendingTrust?.remoteDockerMutationIntent
        )
        await fixture.model.acceptPendingTrust()
        guard case .reviewing(let plan) = fixture.model
            .remoteDockerPresentation(for: fixture.firstHost).mutation else {
            XCTFail("Expected review after accepting trust")
            return
        }
        XCTAssertEqual(plan.request.id, pendingIntent.id)

        await fixture.executor.failNext(
            .ssh(.trustRequired(.remoteDockerFixture))
        )
        await fixture.model.executeRemoteDockerMutation(
            plan: plan,
            elevatedConfirmed: false
        )
        let pendingExecution = try XCTUnwrap(
            fixture.model.pendingTrust?.remoteDockerMutationExecution
        )
        XCTAssertEqual(pendingExecution.plan, plan)
        await fixture.model.acceptPendingTrust()
        guard case .finished(let completedPlan, _) = fixture.model
            .remoteDockerPresentation(for: fixture.firstHost).mutation else {
            XCTFail("Expected result after accepting execution trust")
            return
        }
        XCTAssertEqual(completedPlan, plan)
    }

    func testMutationUnknownOutcomeIsNotDiscarded() async throws {
        let fixture = try await AppModelRemoteDockerFixture()
        await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        let container = try XCTUnwrap(
            fixture.model.remoteDockerPresentation(for: fixture.firstHost)
                .state.lastSuccess?.containers.first
        )
        await fixture.model.prepareRemoteDockerMutation(
            .containerStop(container.identity, timeoutSeconds: nil),
            hostID: fixture.firstHost.id
        )
        guard case .reviewing(let plan) = fixture.model
            .remoteDockerPresentation(for: fixture.firstHost).mutation else {
            XCTFail("Expected review")
            return
        }
        await fixture.executor.failNextMutation(
            RemoteDockerMutationExecutionFailure(
                failure: .ssh(.operationCancelled),
                dispatchState: .outcomeUnknown
            )
        )

        await fixture.model.executeRemoteDockerMutation(
            plan: plan,
            elevatedConfirmed: false
        )
        guard case .finished(_, let outcome) = fixture.model
            .remoteDockerPresentation(for: fixture.firstHost).mutation,
              case .outcomeUnknown(let refresh, let failure) =
                outcome.verification else {
            XCTFail("Expected explicit unknown outcome")
            return
        }
        XCTAssertEqual(failure, .ssh(.operationCancelled))
        XCTAssertNotNil(refresh)
        XCTAssertNil(outcome.remoteResult)
    }

    func testHostSelectionClearsPendingMutationCredentialResume() async throws {
        let fixture = try await AppModelRemoteDockerFixture(
            credentialKind: .privateKeyWithPassphrase
        )
        fixture.model.selectedHostID = fixture.firstHost.id
        let action = RemoteDockerMutationAction.imagePull(
            reference: "capsule-fixture:1"
        )
        await fixture.model.prepareRemoteDockerMutation(
            action,
            hostID: fixture.firstHost.id
        )
        guard case .remoteDockerMutationPreparation =
                fixture.model.pendingPassphrase else {
            XCTFail("Expected pending mutation passphrase")
            return
        }

        await fixture.model.selectHost(fixture.secondHost.id)

        XCTAssertNil(fixture.model.pendingPassphrase)
        XCTAssertEqual(fixture.model.selectedHostID, fixture.secondHost.id)
        XCTAssertEqual(
            fixture.model.remoteDockerPresentation(for: fixture.firstHost)
                .mutation,
            .idle
        )
    }
}
