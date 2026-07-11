import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerFreshnessTests: XCTestCase {
    func testFreshStaleLastKnownUnavailableAndCancellationPreservation() throws {
        let hostID = UUID()
        let sampledAt = Date(timeIntervalSince1970: 1_000)
        let snapshot = RemoteDockerSnapshot.empty(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: .undetected
        )

        XCTAssertEqual(
            RemoteDockerSnapshotFreshness(
                state: .success(snapshot, lastAttemptedAt: sampledAt),
                now: sampledAt.addingTimeInterval(599)
            ).state,
            .fresh
        )
        XCTAssertEqual(
            RemoteDockerSnapshotFreshness(
                state: .success(snapshot, lastAttemptedAt: sampledAt),
                now: sampledAt.addingTimeInterval(601)
            ).state,
            .stale
        )
        XCTAssertEqual(
            RemoteDockerSnapshotFreshness(
                state: .failure(
                    lastSuccess: snapshot,
                    attemptedAt: sampledAt.addingTimeInterval(10),
                    capabilityVersion: .undetected,
                    failure: .daemonUnavailable
                ),
                now: sampledAt.addingTimeInterval(20)
            ).state,
            .lastKnown
        )
        XCTAssertEqual(
            RemoteDockerSnapshotFreshness(
                state: .failure(
                    lastSuccess: nil,
                    attemptedAt: sampledAt,
                    capabilityVersion: .undetected,
                    failure: .binaryMissing
                ),
                now: sampledAt
            ).state,
            .unavailable
        )

        let retained = RemoteDockerRuntimeState.success(
            snapshot,
            lastAttemptedAt: sampledAt
        )
        XCTAssertEqual(
            RemoteDockerRuntimeState.reducing(
                retained,
                event: .cancelled
            ),
            retained
        )
    }
}
