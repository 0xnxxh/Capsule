import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

final class LocalRuntimePresentationTests: XCTestCase {
    func testResourceAvailabilityMatrixIsExplicit() {
        let values: [LocalRuntimeResourceAvailability] = [
            .available,
            .partial,
            .unavailable(.serviceNotRunning),
            .stale(.commandFailed),
            .lastKnown(.parserFailure),
            .unknown
        ]

        XCTAssertEqual(values.map(\.localRuntimeTitle), [
            "Current", "Partial parse", "Unavailable", "Stale", "Last known", "Unknown"
        ])
        XCTAssertTrue(values[2].localRuntimeMessage.contains("service is not running"))
        XCTAssertTrue(values[4].localRuntimeMessage.contains("retained last-known"))
    }

    func testActionOutcomeMatrixNeverClaimsRollback() throws {
        let inventory = try presentationInventory()
        let values: [LocalRuntimeActionVerification] = [
            .notDispatched(.stateDrift),
            .verified(inventory),
            .executedUnconfirmed(inventory, .postActionVerificationFailed),
            .partialApplication(inventory, .commandFailed(exitStatus: 9)),
            .outcomeUnknown(nil, .localProcess(.cancelled))
        ]

        XCTAssertEqual(values.map(\.localRuntimeTitle), [
            "Not dispatched", "Verified", "Executed, unconfirmed",
            "Partial application", "Outcome unknown"
        ])
        XCTAssertTrue(values[3].localRuntimeMessage.contains("No rollback is claimed"))
        XCTAssertTrue(values[4].localRuntimeMessage.contains("No rollback is claimed"))
    }

    func testRegistryFailureExplainsGateSevenFailClosedBoundary() {
        let message = LocalRuntimeActionFailure.registryNotAuthorized.localRuntimeMessage
        XCTAssertTrue(message.contains("Gate 7"))
        XCTAssertTrue(message.contains("did not read, import, or save"))
    }

    func testCancellationAndOutputFailuresAreUserVisible() {
        XCTAssertTrue(
            LocalProcessFailure.cancelled.localRuntimeMessage.contains("does not imply rollback")
        )
        XCTAssertTrue(
            LocalProcessFailure.outputLimitExceeded(.combined)
                .localRuntimeMessage.contains("bounded output")
        )
    }
}

private func presentationInventory() throws -> LocalRuntimeResourceInventory {
    let version = AppleContainerVersionInfo(
        version: try AppleContainerVersion.parse("1.1.0"),
        buildType: "release",
        commit: "fixture"
    )
    let binding = AppleContainerRuntimeBinding(
        host: .init(
            operatingSystemVersion: .init(majorVersion: 27, minorVersion: 0, patchVersion: 0),
            buildVersion: "fixture",
            architecture: "arm64"
        ),
        binary: .init(
            executableURL: URL(fileURLWithPath: "/tmp/container"),
            fileSystemIdentifier: "1:2",
            sizeBytes: 1,
            modificationDate: Date(timeIntervalSince1970: 1)
        ),
        surface: try .proven(version: version),
        service: .init(
            state: .running,
            apiServerVersion: "1.1.0",
            buildType: "release",
            commit: "fixture"
        )
    )
    let provenance = LocalRuntimeResourceProvenance(
        binding: binding,
        sampledAt: Date(timeIntervalSince1970: 2)
    )
    return LocalRuntimeResourceInventory(
        binding: binding,
        attemptedAt: provenance.sampledAt,
        containers: .available([], provenance: provenance),
        images: .available([], provenance: provenance)
    )
}
