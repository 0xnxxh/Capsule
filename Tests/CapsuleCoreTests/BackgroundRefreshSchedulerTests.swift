import Foundation
import XCTest
@testable import CapsuleCore

final class BackgroundRefreshSchedulerTests: XCTestCase {
    func testRoundsNeverOverlapAndRepeatedStartIsIgnored() async throws {
        let recorder = RefreshRoundRecorder(delay: .milliseconds(30))
        let scheduler = BackgroundRefreshScheduler(cadence: .milliseconds(5))

        await scheduler.start { await recorder.run() }
        await scheduler.start { await recorder.run() }
        try await Task.sleep(for: .milliseconds(90))
        await scheduler.stop()

        let state = await recorder.state()
        XCTAssertGreaterThanOrEqual(state.rounds, 2)
        XCTAssertEqual(state.peak, 1)
        XCTAssertEqual(state.active, 0)
        let isRunning = await scheduler.isRunning()
        XCTAssertFalse(isRunning)
    }

    func testStopCancelsAndWaitsForCurrentRound() async throws {
        let recorder = RefreshRoundRecorder(delay: .seconds(30))
        let scheduler = BackgroundRefreshScheduler(cadence: .seconds(30))

        await scheduler.start { await recorder.run() }
        await recorder.waitUntilStarted()
        await scheduler.stop()

        let state = await recorder.state()
        XCTAssertEqual(state.active, 0)
        let isRunning = await scheduler.isRunning()
        XCTAssertFalse(isRunning)
    }

    func testStartDuringStopRestartsAfterCancelledRoundFinishes() async throws {
        let recorder = RefreshRoundRecorder(
            delay: .seconds(30),
            blocksFirstCancellationCleanup: true
        )
        let scheduler = BackgroundRefreshScheduler(cadence: .seconds(30))

        await scheduler.start { await recorder.run() }
        await recorder.waitUntilStarted()
        let stopping = Task { await scheduler.stop() }
        await recorder.waitUntilCancellationCleanupStarted()

        await scheduler.start { await recorder.run() }
        await recorder.releaseCancellationCleanup()
        await stopping.value
        await recorder.waitUntilStarted(count: 2)

        let state = await recorder.state()
        XCTAssertEqual(state.rounds, 2)
        XCTAssertEqual(state.peak, 1)
        await scheduler.stop()
    }

    func testStartDuringStopWaitsForExternalCleanupBeforeRestarting() async throws {
        let recorder = RefreshRoundRecorder(delay: .seconds(30))
        let cleanup = RefreshCleanupGate()
        let scheduler = BackgroundRefreshScheduler(cadence: .seconds(30))

        await scheduler.start { await recorder.run() }
        await recorder.waitUntilStarted()
        let stopping = Task {
            await scheduler.stop { await cleanup.run() }
        }
        await cleanup.waitUntilStarted()

        await scheduler.start { await recorder.run() }
        await Task.yield()
        var state = await recorder.state()
        XCTAssertEqual(state.rounds, 1)

        await cleanup.release()
        await stopping.value
        await recorder.waitUntilStarted(count: 2)
        state = await recorder.state()
        XCTAssertEqual(state.rounds, 2)
        await scheduler.stop()
    }

    func testLaterStopCancelsRestartRequestedDuringCleanup() async throws {
        let recorder = RefreshRoundRecorder(delay: .seconds(30))
        let cleanup = RefreshCleanupGate()
        let scheduler = BackgroundRefreshScheduler(cadence: .seconds(30))

        await scheduler.start { await recorder.run() }
        await recorder.waitUntilStarted()
        let firstStop = Task {
            await scheduler.stop { await cleanup.run() }
        }
        await cleanup.waitUntilStarted()

        await scheduler.start { await recorder.run() }
        let finalStop = Task { await scheduler.stop() }
        while await scheduler.stopRequestCount() < 2 {
            await Task.yield()
        }
        await cleanup.release()
        await firstStop.value
        await finalStop.value

        let state = await recorder.state()
        XCTAssertEqual(state.rounds, 1)
        let isRunning = await scheduler.isRunning()
        XCTAssertFalse(isRunning)
    }
}

private actor RefreshCleanupGate {
    private var started = false
    private var continuation: CheckedContinuation<Void, Never>?

    func run() async {
        started = true
        await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilStarted() async {
        while !started { await Task.yield() }
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }
}

private actor RefreshRoundRecorder {
    private let delay: Duration
    private let blocksFirstCancellationCleanup: Bool
    private var active = 0
    private var peak = 0
    private var rounds = 0
    private var cancellationCleanupStarted = false
    private var cleanupWaiter: CheckedContinuation<Void, Never>?

    init(
        delay: Duration,
        blocksFirstCancellationCleanup: Bool = false
    ) {
        self.delay = delay
        self.blocksFirstCancellationCleanup = blocksFirstCancellationCleanup
    }

    func run() async {
        active += 1
        rounds += 1
        peak = max(peak, active)
        defer { active -= 1 }
        do {
            try await Task.sleep(for: delay)
        } catch {
            if blocksFirstCancellationCleanup, rounds == 1 {
                cancellationCleanupStarted = true
                await withCheckedContinuation { cleanupWaiter = $0 }
            }
        }
    }

    func waitUntilStarted(count: Int = 1) async {
        while rounds < count {
            await Task.yield()
        }
    }

    func waitUntilCancellationCleanupStarted() async {
        while !cancellationCleanupStarted {
            await Task.yield()
        }
    }

    func releaseCancellationCleanup() {
        cleanupWaiter?.resume()
        cleanupWaiter = nil
    }

    func state() -> (active: Int, peak: Int, rounds: Int) {
        (active, peak, rounds)
    }
}
