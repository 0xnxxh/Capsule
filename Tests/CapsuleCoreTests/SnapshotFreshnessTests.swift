import Foundation
import XCTest
@testable import CapsuleCore

final class SnapshotFreshnessTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 10_000)

    func testFreshnessUsesTenMinuteBoundary() {
        let atBoundary = HostSnapshot(
            hostID: UUID(),
            sampledAt: now.addingTimeInterval(-HostRefreshPolicy.staleInterval),
            latencyMilliseconds: 10
        )
        let beyondBoundary = HostSnapshot(
            hostID: UUID(),
            sampledAt: now.addingTimeInterval(-HostRefreshPolicy.staleInterval - 1),
            latencyMilliseconds: 10
        )

        XCTAssertEqual(SnapshotFreshness(snapshot: atBoundary, now: now).state, .fresh)
        XCTAssertEqual(SnapshotFreshness(snapshot: beyondBoundary, now: now).state, .stale)
    }

    func testFutureSampleIsNotPresentedAsFresh() {
        let snapshot = HostSnapshot(
            hostID: UUID(),
            sampledAt: now.addingTimeInterval(1),
            latencyMilliseconds: 10
        )

        XCTAssertEqual(SnapshotFreshness(snapshot: snapshot, now: now).state, .stale)
    }

    func testFailedRefreshMarksSuccessfulSnapshotAsLastKnown() {
        let failure = ProbeFailure(stage: .tcp, code: "offline", message: "Offline")
        let snapshot = HostSnapshot(
            hostID: UUID(),
            sampledAt: now.addingTimeInterval(-30),
            lastAttemptedAt: now,
            latencyMilliseconds: 10,
            failure: failure
        )
        let freshness = SnapshotFreshness(snapshot: snapshot, now: now)

        XCTAssertEqual(freshness.state, .lastKnown)
        XCTAssertEqual(freshness.sampledAt, now.addingTimeInterval(-30))
        XCTAssertEqual(freshness.lastAttemptedAt, now)
    }

    func testFailureWithoutSuccessfulSampleIsUnavailable() {
        let snapshot = HostSnapshot(
            hostID: UUID(),
            sampledAt: nil,
            lastAttemptedAt: now,
            failure: ProbeFailure(stage: .tcp, code: "offline", message: "Offline")
        )

        XCTAssertEqual(SnapshotFreshness(snapshot: snapshot, now: now).state, .unavailable)
        XCTAssertEqual(SnapshotFreshness(snapshot: nil, now: now).state, .neverRefreshed)
    }
}
