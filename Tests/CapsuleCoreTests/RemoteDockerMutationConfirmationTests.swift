import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerMutationConfirmationTests: XCTestCase {
    func testConfirmationBindsExactPlanRequestImpactAndRisk() throws {
        let fixture = try ImpactFixture()
        let request = try fixture.request(
            .containerRemove(
                fixture.container.identity,
                force: true,
                removeVolumes: true
            )
        )
        let impact = try RemoteDockerMutationImpactCalculator.calculate(
            request: request,
            snapshot: fixture.snapshot,
            containerInspects: [fixture.inspect],
            composeConfigs: [fixture.config]
        )
        let plan = RemoteDockerMutationPlan(request: request, impact: impact)
        let confirmation = RemoteDockerMutationConfirmation(
            plan: plan,
            previewConfirmed: true,
            elevatedConfirmed: true
        )

        XCTAssertNoThrow(
            try RemoteDockerMutationConfirmation.validate(
                plan: plan,
                confirmation: confirmation
            )
        )
        XCTAssertEqual(confirmation.binding, plan.binding)
        XCTAssertEqual(confirmation.requestID, request.id)
    }

    func testConfirmationRejectsMissingElevatedOrChangedBinding() throws {
        let fixture = try ImpactFixture()
        let request = try fixture.request(
            .containerKill(fixture.container.identity, signal: "SIGKILL")
        )
        let impact = try RemoteDockerMutationImpactCalculator.calculate(
            request: request,
            snapshot: fixture.snapshot,
            containerInspects: [fixture.inspect],
            composeConfigs: []
        )
        let plan = RemoteDockerMutationPlan(request: request, impact: impact)

        XCTAssertThrowsError(
            try RemoteDockerMutationConfirmation.validate(
                plan: plan,
                confirmation: RemoteDockerMutationConfirmation(
                    plan: plan,
                    previewConfirmed: true,
                    elevatedConfirmed: false
                )
            )
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .confirmationRequired) }

        var changedTargets = impact.targets
        changedTargets[0] = RemoteDockerMutationImpactObject(
            kind: .container,
            id: "replacement",
            name: "web-1",
            state: "running"
        )
        let changedImpact = impact.replacing(targets: changedTargets)
        let changedPlan = RemoteDockerMutationPlan(
            id: plan.id,
            request: request,
            impact: changedImpact
        )
        let originalConfirmation = RemoteDockerMutationConfirmation(
            plan: plan,
            previewConfirmed: true,
            elevatedConfirmed: true
        )
        XCTAssertThrowsError(
            try RemoteDockerMutationConfirmation.validate(
                plan: changedPlan,
                confirmation: originalConfirmation
            )
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .confirmationMismatch) }
    }

    func testConfirmationRejectsChangedOptionsAndBaseline() throws {
        let fixture = try ImpactFixture()
        let original = try fixture.request(
            .containerRemove(
                fixture.container.identity,
                force: false,
                removeVolumes: false
            )
        )
        let impact = try RemoteDockerMutationImpactCalculator.calculate(
            request: original,
            snapshot: fixture.snapshot,
            containerInspects: [fixture.inspect],
            composeConfigs: []
        )
        let plan = RemoteDockerMutationPlan(request: original, impact: impact)
        let confirmation = RemoteDockerMutationConfirmation(
            plan: plan,
            previewConfirmed: true,
            elevatedConfirmed: true
        )
        let changed = try fixture.request(
            .containerRemove(
                fixture.container.identity,
                force: true,
                removeVolumes: false
            )
        )
        let changedPlan = RemoteDockerMutationPlan(
            id: plan.id,
            request: changed,
            impact: impact
        )
        XCTAssertThrowsError(
            try RemoteDockerMutationConfirmation.validate(
                plan: changedPlan,
                confirmation: confirmation
            )
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .confirmationMismatch) }

        var capabilities = fixture.capability
        capabilities.apiVersion = "1.99"
        let changedIdentity = RemoteDockerContainerIdentity(
            hostID: fixture.host.id,
            sampledAt: fixture.sampledAt.addingTimeInterval(1),
            capabilityVersion: capabilities,
            id: fixture.container.id,
            name: fixture.container.name
        )
        let changedBaseline = try RemoteDockerMutationRequest(
            id: original.id,
            host: fixture.host,
            action: .containerStart(changedIdentity),
            capabilityVersion: capabilities,
            baselineSampledAt: changedIdentity.sampledAt,
            timeoutSeconds: 30
        )
        let baselinePlan = RemoteDockerMutationPlan(
            id: plan.id,
            request: changedBaseline,
            impact: impact
        )
        XCTAssertThrowsError(
            try RemoteDockerMutationConfirmation.validate(
                plan: baselinePlan,
                confirmation: confirmation
            )
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .confirmationMismatch) }
    }
}
