import Foundation
import XCTest
@testable import CapsuleCore

final class RuntimeUpdateAuditTests: XCTestCase {
    func testPreparedProjectionContainsOnlyAllowlistedFacts() throws {
        let fixture = makeUpdateFixture(current: "1.0.0", target: "1.1.0")
        let request = try RuntimeUpdateRequest(
            id: fixture.requestID,
            operation: .update,
            environment: fixture.environment,
            release: fixture.release,
            requestedAt: fixture.now
        )
        let plan = try RuntimeUpdatePlan(
            id: fixture.planID,
            request: request,
            preparedAt: fixture.now,
            expiresAt: fixture.now.addingTimeInterval(300)
        )

        let record = RuntimeUpdateAudit.prepared(plan)

        XCTAssertEqual(record.kind, .runtimeUpdatePrepared)
        XCTAssertEqual(Set(record.details.keys), [
            "assetID", "operation", "planID", "releaseID", "requestID",
            "runningContainerCount", "serviceInterruptionRequired", "targetVersion"
        ])
        XCTAssertFalse(record.details.values.contains { value in
            value.contains("/") || value.contains("https:") || value.contains("sha256")
        })
    }

    func testOutcomeProjectionKeepsPartialAndUnknownDistinct() {
        let planID = UUID()
        let observation = RuntimePostUpdateObservation(
            environment: makeUpdateFixture(current: "1.0.0", target: "1.1.0").environment,
            cliSmokeSucceeded: false
        )
        let partial = RuntimeUpdateAudit.outcome(
            RuntimeUpdateOutcome(
                planID: planID,
                handoff: RuntimeInstallerHandoff(acceptedAt: Date()),
                verification: .partialUpdate(observation)
            ),
            at: Date()
        )
        let unknown = RuntimeUpdateAudit.outcome(
            RuntimeUpdateOutcome(
                planID: planID,
                handoff: RuntimeInstallerHandoff(acceptedAt: Date()),
                verification: .outcomeUnknown(.verificationFailed)
            ),
            at: Date()
        )

        XCTAssertEqual(partial.kind, .runtimeUpdatePartial)
        XCTAssertEqual(partial.details["result"], "partialUpdate")
        XCTAssertEqual(unknown.kind, .runtimeUpdateOutcomeUnknown)
        XCTAssertEqual(unknown.details["result"], "outcomeUnknown")
    }
}
