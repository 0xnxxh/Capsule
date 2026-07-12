import Foundation
import XCTest
@testable import CapsuleCore

final class RuntimeUpdatePlanTests: XCTestCase {
    func testVersionStateSeparatesMissingUnsupportedOutdatedCurrentAndUnknown() throws {
        let release = makeOfficialRelease(version: "1.1.0")
        XCTAssertEqual(
            RuntimeVersionState.evaluate(discovery: makeDiscovery(version: nil), release: release),
            .missing(target: release.version)
        )
        XCTAssertEqual(
            RuntimeVersionState.evaluate(
                discovery: makeDiscovery(version: "0.12.3", versionState: .unsupported),
                release: release
            ),
            .unsupported
        )
        XCTAssertEqual(
            RuntimeVersionState.evaluate(discovery: makeDiscovery(version: "1.0.0"), release: release),
            .outdated(current: try .parse("1.0.0"), target: release.version)
        )
        XCTAssertEqual(
            RuntimeVersionState.evaluate(discovery: makeDiscovery(version: "1.1.0"), release: release),
            .current(version: release.version)
        )
        XCTAssertEqual(
            RuntimeVersionState.evaluate(
                discovery: makeDiscovery(version: nil, versionState: .unknown),
                release: release
            ),
            .unknown
        )
    }

    func testPlanAndConfirmationBindCompleteRequestEnvironmentAndMetadata() throws {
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
        let confirmation = RuntimeUpdateConfirmation(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: true,
            administratorAuthorizationAcknowledged: true
        )

        XCTAssertNoThrow(try RuntimeUpdateConfirmation.validate(plan: plan, confirmation: confirmation))
        XCTAssertEqual(plan.impact.runningContainerCount, 0)
        XCTAssertEqual(plan.permission, .administratorAuthorization)
        XCTAssertEqual(plan.releaseSource.repository, "apple/container")

        let changedEnvironment = RuntimeUpdateEnvironmentEvidence(
            discovery: makeDiscovery(version: "1.0.1"),
            receipt: fixture.environment.receipt,
            tools: fixture.environment.tools
        )
        XCTAssertThrowsError(try request.validate(environment: changedEnvironment, release: fixture.release)) {
            XCTAssertEqual($0 as? RuntimeUpdateFailure, .stateDrift)
        }

        let resampled = RuntimeUpdateEnvironmentEvidence(
            discovery: makeDiscovery(
                version: "1.0.0",
                sampledAt: fixture.now.addingTimeInterval(1)
            ),
            receipt: fixture.environment.receipt,
            tools: fixture.environment.tools
        )
        let refetched = AppleOfficialRelease(
            id: fixture.release.id,
            repository: fixture.release.repository,
            version: fixture.release.version,
            publishedAt: fixture.release.publishedAt,
            releaseURL: fixture.release.releaseURL,
            asset: fixture.release.asset,
            fetchedAt: fixture.release.fetchedAt.addingTimeInterval(1)
        )
        XCTAssertNoThrow(try request.validate(environment: resampled, release: refetched))
    }

    func testConfirmationMismatchMissingAcknowledgementAndExpiredPlanFailClosed() throws {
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
        let unconfirmed = RuntimeUpdateConfirmation(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: false,
            administratorAuthorizationAcknowledged: true
        )
        XCTAssertThrowsError(try RuntimeUpdateConfirmation.validate(plan: plan, confirmation: unconfirmed)) {
            XCTAssertEqual($0 as? RuntimeUpdateFailure, .confirmationRequired)
        }
        let otherPlan = try RuntimeUpdatePlan(
            id: UUID(),
            request: request,
            preparedAt: fixture.now,
            expiresAt: fixture.now.addingTimeInterval(300)
        )
        let wrong = RuntimeUpdateConfirmation(
            plan: otherPlan,
            previewConfirmed: true,
            interruptionConfirmed: true,
            administratorAuthorizationAcknowledged: true
        )
        XCTAssertThrowsError(try RuntimeUpdateConfirmation.validate(plan: plan, confirmation: wrong)) {
            XCTAssertEqual($0 as? RuntimeUpdateFailure, .confirmationMismatch)
        }
        XCTAssertThrowsError(try plan.validateExecutionTime(fixture.now.addingTimeInterval(301))) {
            XCTAssertEqual($0 as? RuntimeUpdateFailure, .planExpired)
        }
    }

    func testExecutionAllowsOnlyExplicitRunningToStoppedServiceTransition() throws {
        let fixture = makeUpdateFixture(current: "1.0.0", target: "1.1.0")
        let runningEnvironment = RuntimeUpdateEnvironmentEvidence(
            discovery: makeDiscovery(
                version: "1.0.0",
                service: .running,
                runningCount: 2
            ),
            receipt: fixture.environment.receipt,
            tools: fixture.environment.tools
        )
        let request = try RuntimeUpdateRequest(
            operation: .update,
            environment: runningEnvironment,
            release: fixture.release,
            requestedAt: fixture.now
        )
        let stoppedEnvironment = RuntimeUpdateEnvironmentEvidence(
            discovery: makeDiscovery(version: "1.0.0", service: .stopped),
            receipt: fixture.environment.receipt,
            tools: fixture.environment.tools
        )

        XCTAssertNoThrow(
            try request.validateForExecution(
                environment: stoppedEnvironment,
                release: fixture.release
            )
        )
        XCTAssertThrowsError(
            try request.validateForExecution(
                environment: runningEnvironment,
                release: fixture.release
            )
        ) {
            XCTAssertEqual($0 as? RuntimeUpdateFailure, .serviceMustBeStopped)
        }

        let changedVersion = RuntimeUpdateEnvironmentEvidence(
            discovery: makeDiscovery(version: "1.0.1", service: .stopped),
            receipt: fixture.environment.receipt,
            tools: fixture.environment.tools
        )
        XCTAssertThrowsError(
            try request.validateForExecution(
                environment: changedVersion,
                release: fixture.release
            )
        ) {
            XCTAssertEqual($0 as? RuntimeUpdateFailure, .stateDrift)
        }
    }

    func testUpdateRequestRequiresMatchingOfficialPackageReceipt() throws {
        let fixture = makeUpdateFixture(current: "1.0.0", target: "1.1.0")
        let missingReceipt = RuntimeUpdateEnvironmentEvidence(
            discovery: fixture.environment.discovery,
            receipt: nil,
            tools: fixture.environment.tools
        )
        XCTAssertThrowsError(
            try RuntimeUpdateRequest(
                operation: .update,
                environment: missingReceipt,
                release: fixture.release
            )
        ) {
            XCTAssertEqual($0 as? RuntimeUpdateFailure, .invalidRequest)
        }

        let mismatchedReceipt = RuntimeUpdateEnvironmentEvidence(
            discovery: fixture.environment.discovery,
            receipt: RuntimePackageReceipt(
                identifier: "com.apple.container-installer",
                version: try .parse("0.9.0"),
                installTime: fixture.now
            ),
            tools: fixture.environment.tools
        )
        XCTAssertThrowsError(
            try RuntimeUpdateRequest(
                operation: .update,
                environment: mismatchedReceipt,
                release: fixture.release
            )
        ) {
            XCTAssertEqual($0 as? RuntimeUpdateFailure, .invalidRequest)
        }
    }

    func testUpdateRequestRequiresKnownServiceCapabilitiesAndRunningImpact() throws {
        let fixture = makeUpdateFixture(current: "1.0.0", target: "1.1.0")
        for discovery in [
            makeDiscovery(version: "1.0.0", service: .unknown),
            makeDiscovery(version: "1.0.0", service: .running),
            LocalRuntimeDiscoverySnapshot(
                platform: fixture.environment.discovery.platform,
                hostSupport: .supported,
                binaryState: fixture.environment.discovery.binaryState,
                versionState: fixture.environment.discovery.versionState,
                serviceState: fixture.environment.discovery.serviceState,
                capabilities: .empty,
                runningResources: .notAvailable(.serviceNotRunning),
                sampledAt: fixture.now,
                issues: [.capabilityUnavailable]
            )
        ] {
            let environment = RuntimeUpdateEnvironmentEvidence(
                discovery: discovery,
                receipt: fixture.environment.receipt,
                tools: fixture.environment.tools
            )
            XCTAssertThrowsError(
                try RuntimeUpdateRequest(
                    operation: .update,
                    environment: environment,
                    release: fixture.release
                )
            ) {
                XCTAssertEqual($0 as? RuntimeUpdateFailure, .invalidRequest)
            }
        }
    }
}
