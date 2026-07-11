import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerMutationPlanningCoordinatorTests: XCTestCase {
    func testPrepareRefreshesTruthAndDoesNotDispatchMutation() async throws {
        let fixture = try await PlanningFixture()
        let intent = try fixture.intent(
            .containerRemove(
                fixture.baseline.containers[0].identity,
                force: true,
                removeVolumes: true
            )
        )

        let plan = try await fixture.coordinator.prepare(
            intent: intent,
            sampledAt: Date(timeIntervalSince1970: 800)
        )

        XCTAssertEqual(plan.request.id, intent.id)
        XCTAssertEqual(
            plan.request.baselineSampledAt,
            Date(timeIntervalSince1970: 800)
        )
        XCTAssertEqual(plan.impact.targets.map(\.id), ["container1"])
        XCTAssertEqual(plan.impact.dependencies.map(\.id), [
            "demo", "sha256:image", "volume-data"
        ])
        let mutationCount = await fixture.executor.mutationCount()
        let state = await fixture.coordinator.state(for: fixture.host.id)
        XCTAssertEqual(mutationCount, 0)
        XCTAssertEqual(
            state.lastSuccess?.sampledAt,
            Date(timeIntervalSince1970: 800)
        )
    }

    func testConfirmedPlanDispatchesExactPreparedRequest() async throws {
        let fixture = try await PlanningFixture()
        let plan = try await fixture.coordinator.prepare(
            intent: try fixture.intent(
                .containerStart(fixture.baseline.containers[0].identity)
            ),
            sampledAt: Date(timeIntervalSince1970: 810)
        )
        let confirmation = RemoteDockerMutationConfirmation(
            plan: plan,
            previewConfirmed: true,
            elevatedConfirmed: false
        )

        let outcome = try await fixture.coordinator.mutate(
            plan: plan,
            confirmation: confirmation,
            revalidationSampledAt: Date(timeIntervalSince1970: 811),
            verificationSampledAt: Date(timeIntervalSince1970: 812)
        )

        let lastMutation = await fixture.executor.lastMutation()
        XCTAssertEqual(lastMutation, plan.request)
        XCTAssertEqual(outcome.remoteResult?.exitStatus, 0)
        guard case .verified(let snapshot) = outcome.verification else {
            return XCTFail("Expected verified outcome")
        }
        XCTAssertEqual(snapshot.sampledAt, Date(timeIntervalSince1970: 812))
    }

    func testConfirmationMismatchBlocksBeforeRemoteDispatch() async throws {
        let fixture = try await PlanningFixture()
        let plan = try await fixture.coordinator.prepare(
            intent: try fixture.intent(
                .containerStart(fixture.baseline.containers[0].identity)
            ),
            sampledAt: Date(timeIntervalSince1970: 820)
        )
        let wrongPlan = RemoteDockerMutationPlan(
            id: UUID(),
            request: plan.request,
            impact: plan.impact
        )
        let confirmation = RemoteDockerMutationConfirmation(
            plan: wrongPlan,
            previewConfirmed: true,
            elevatedConfirmed: false
        )

        await assertRemoteDockerFailure(.confirmationMismatch) {
            _ = try await fixture.coordinator.mutate(
                plan: plan,
                confirmation: confirmation
            )
        }
        let mutationCount = await fixture.executor.mutationCount()
        XCTAssertEqual(mutationCount, 0)
    }

    func testDependencyDriftBlocksConfirmedDestructivePlan() async throws {
        let fixture = try await PlanningFixture()
        let plan = try await fixture.coordinator.prepare(
            intent: try fixture.intent(
                .containerRemove(
                    fixture.baseline.containers[0].identity,
                    force: true,
                    removeVolumes: true
                )
            ),
            sampledAt: Date(timeIntervalSince1970: 830)
        )
        let confirmation = RemoteDockerMutationConfirmation(
            plan: plan,
            previewConfirmed: true,
            elevatedConfirmed: true
        )
        await fixture.executor.setMountSource("replacement-volume")

        await assertRemoteDockerFailure(.stateDrift) {
            _ = try await fixture.coordinator.mutate(
                plan: plan,
                confirmation: confirmation,
                revalidationSampledAt: Date(timeIntervalSince1970: 831),
                verificationSampledAt: Date(timeIntervalSince1970: 832)
            )
        }
        let mutationCount = await fixture.executor.mutationCount()
        XCTAssertEqual(mutationCount, 0)
    }

    func testStateCapabilityAndReplacementDriftBlockBeforeDispatch() async throws {
        let stateFixture = try await PlanningFixture()
        let statePlan = try await stateFixture.coordinator.prepare(
            intent: try stateFixture.intent(
                .containerRemove(
                    stateFixture.baseline.containers[0].identity,
                    force: true,
                    removeVolumes: false
                )
            ),
            sampledAt: Date(timeIntervalSince1970: 840)
        )
        await stateFixture.executor.setContainerState("exited")
        await assertStateDrift(stateFixture, statePlan, sampledAt: 841)

        let capabilityFixture = try await PlanningFixture()
        let capabilityPlan = try await capabilityFixture.coordinator.prepare(
            intent: try capabilityFixture.intent(
                .containerStart(capabilityFixture.baseline.containers[0].identity)
            ),
            sampledAt: Date(timeIntervalSince1970: 850)
        )
        await capabilityFixture.executor.removeContainerMutationCapability()
        await assertStateDrift(
            capabilityFixture,
            capabilityPlan,
            sampledAt: 851
        )

        let replacementFixture = try await PlanningFixture()
        let replacementPlan = try await replacementFixture.coordinator.prepare(
            intent: try replacementFixture.intent(
                .containerStart(replacementFixture.baseline.containers[0].identity)
            ),
            sampledAt: Date(timeIntervalSince1970: 860)
        )
        await replacementFixture.executor.setContainerID("replacement-id")
        await assertStateDrift(
            replacementFixture,
            replacementPlan,
            sampledAt: 861
        )
    }

    func testImageUseComposeAndCrossProjectDriftBlock() async throws {
        let imageFixture = try await PlanningFixture()
        let imagePlan = try await imageFixture.coordinator.prepare(
            intent: try imageFixture.intent(
                .imageRemove(
                    imageFixture.baseline.images[0].identity,
                    force: true,
                    pruneChildren: false
                )
            ),
            sampledAt: Date(timeIntervalSince1970: 870)
        )
        await imageFixture.executor.setImageID("sha256:replacement")
        await assertStateDrift(imageFixture, imagePlan, sampledAt: 871)

        let missingReference = RemoteDockerImageIdentity(
            hostID: imageFixture.host.id,
            sampledAt: imageFixture.baseline.sampledAt,
            capabilityVersion: imageFixture.baseline.capabilityVersion,
            id: imageFixture.baseline.images[0].id,
            reference: "capsule:missing-alias"
        )
        await assertRemoteDockerFailure(.requestStale) {
            _ = try await imageFixture.coordinator.prepare(
                intent: try imageFixture.intent(
                    .imageRemove(
                        missingReference,
                        force: false,
                        pruneChildren: true
                    )
                ),
                sampledAt: Date(timeIntervalSince1970: 872)
            )
        }

        let composeFixture = try await PlanningFixture()
        let composePlan = try await composeFixture.coordinator.prepare(
            intent: try composeFixture.intent(
                .composeDown(
                    composeFixture.baseline.composeProjects[0].identity,
                    removeVolumes: true,
                    removeOrphans: false
                )
            ),
            sampledAt: Date(timeIntervalSince1970: 880)
        )
        await composeFixture.executor.setComposeResources(
            services: ["web", "worker"],
            networks: ["default", "backend"],
            volumes: ["data", "cache"]
        )
        await assertStateDrift(composeFixture, composePlan, sampledAt: 881)

        let crossProject = RemoteDockerComposeProjectIdentity(
            hostID: composeFixture.host.id,
            sampledAt: composeFixture.baseline.sampledAt,
            capabilityVersion: composeFixture.baseline.capabilityVersion,
            name: "demo",
            configFiles: ["/srv/other/compose.yaml"]
        )
        await assertRemoteDockerFailure(.requestStale) {
            _ = try await composeFixture.coordinator.prepare(
                intent: try composeFixture.intent(
                    .composeStart(crossProject, services: ["web"])
                ),
                sampledAt: Date(timeIntervalSince1970: 882)
            )
        }
    }

    func testPlanningAuditContainsOnlyAllowlistedCountsAndFlags() async throws {
        let fixture = try await PlanningFixture()
        let plan = try await fixture.coordinator.prepare(
            intent: try fixture.intent(
                .containerRemove(
                    fixture.baseline.containers[0].identity,
                    force: true,
                    removeVolumes: true
                )
            ),
            sampledAt: Date(timeIntervalSince1970: 890)
        )
        await fixture.executor.setMountSource("secret-volume-name")
        await assertStateDrift(fixture, plan, sampledAt: 891)

        let document = await fixture.core.store.currentDocument()
        let audits = document.auditRecords.filter {
            $0.kind == .remoteDockerMutationPrepared
                || $0.kind == .remoteDockerMutationBlocked
        }
        XCTAssertEqual(audits.map(\.kind), [
            .remoteDockerMutationPrepared,
            .remoteDockerMutationBlocked
        ])
        XCTAssertEqual(audits.first?.details["targetCount"], "1")
        XCTAssertEqual(audits.first?.details["force"], "true")
        XCTAssertEqual(audits.last?.details["failureCode"], "state_drift")
        let encoded = try JSONEncoder.capsule.encode(audits)
        let text = String(decoding: encoded, as: UTF8.self)
        XCTAssertFalse(text.contains("secret-volume-name"))
        XCTAssertFalse(text.contains("volume-data"))
        XCTAssertFalse(text.contains("container1"))
    }

    private func assertStateDrift(
        _ fixture: PlanningFixture,
        _ plan: RemoteDockerMutationPlan,
        sampledAt: TimeInterval
    ) async {
        let confirmation = RemoteDockerMutationConfirmation(
            plan: plan,
            previewConfirmed: true,
            elevatedConfirmed: true
        )
        await assertRemoteDockerFailure(.stateDrift) {
            _ = try await fixture.coordinator.mutate(
                plan: plan,
                confirmation: confirmation,
                revalidationSampledAt: Date(timeIntervalSince1970: sampledAt),
                verificationSampledAt: Date(timeIntervalSince1970: sampledAt + 1)
            )
        }
        let mutationCount = await fixture.executor.mutationCount()
        XCTAssertEqual(mutationCount, 0)
    }
}
