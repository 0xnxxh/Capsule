import Foundation
import XCTest
@testable import CapsuleCore

final class LocalStreamingProcessTests: XCTestCase {
    func testRequestReusesFixedExecutableAndValidatesStreamPolicy() throws {
        let base = try LocalProcessRequest(
            executableURL: URL(fileURLWithPath: "/usr/bin/printf"),
            arguments: ["%s", "capsule"],
            timeoutSeconds: 2
        )
        let policy = try LocalStreamingProcessPolicy(
            chunkBytes: 64,
            maximumBufferedEvents: 2,
            maximumStandardOutputBytes: 1_024,
            maximumStandardErrorBytes: 1_024,
            maximumCombinedOutputBytes: 2_048
        )

        let request = LocalStreamingProcessRequest(base: base, policy: policy)

        XCTAssertEqual(request.id, base.id)
        XCTAssertEqual(request.executableURL, base.executableURL)
        XCTAssertEqual(request.arguments, base.arguments)
        XCTAssertThrowsError(
            try LocalStreamingProcessPolicy(
                chunkBytes: 0,
                maximumBufferedEvents: 1,
                maximumStandardOutputBytes: 1,
                maximumStandardErrorBytes: 1,
                maximumCombinedOutputBytes: 2
            )
        ) { error in
            XCTAssertEqual(error as? LocalProcessFailure, .invalidOutputPolicy)
        }
    }

    func testRunnerStreamsSeparateOutputsAndPreservesNonZeroTermination() async throws {
        let runner = LocalStreamingProcessRunner()
        let request = try makeRequest(
            executable: "/usr/bin/awk",
            arguments: [
                "BEGIN { printf \"out-one\\nout-two\\n\"; printf \"err-one\\n\" > \"/dev/stderr\"; exit 7 }"
            ]
        )
        let session = try await runner.start(request)

        let events = await collect(session)
        let result = await session.result()

        let output = data(events, stream: .standardOutput)
        let error = data(events, stream: .standardError)
        XCTAssertEqual(String(decoding: output, as: UTF8.self), "out-one\nout-two\n")
        XCTAssertEqual(String(decoding: error, as: UTF8.self), "err-one\n")
        XCTAssertEqual(events.compactMap(\.sequence), Array(0..<events.count))
        XCTAssertNil(result.failure)
        XCTAssertEqual(result.terminationReason, .exit)
        XCTAssertEqual(result.terminationStatus, 7)
        XCTAssertEqual(result.standardOutputBytes, output.count)
        XCTAssertEqual(result.standardErrorBytes, error.count)
        let finishedActivity = await runner.activity()
        XCTAssertEqual(finishedActivity.activeOperations, 0)
    }

    func testSlowConsumerAppliesBoundedBackpressureThenCancellationCleansUp() async throws {
        let runner = LocalStreamingProcessRunner()
        let policy = try LocalStreamingProcessPolicy(
            chunkBytes: 32,
            maximumBufferedEvents: 1,
            maximumStandardOutputBytes: 1_024 * 1_024,
            maximumStandardErrorBytes: 1_024,
            maximumCombinedOutputBytes: 1_025 * 1_024
        )
        let request = try makeRequest(
            executable: "/usr/bin/yes",
            arguments: ["capsule"],
            timeout: 5,
            policy: policy
        )
        let session = try await runner.start(request)
        try await Task.sleep(for: .milliseconds(100))

        let pendingEvents = await session.pendingEventCount()
        let activeActivity = await runner.activity()
        XCTAssertEqual(pendingEvents, 1)
        XCTAssertEqual(activeActivity.activeOperations, 1)

        await session.cancel()
        _ = await collect(session)
        let result = await session.result()

        XCTAssertEqual(result.failure, .cancelled)
        XCTAssertEqual(result.terminationReason, .signal)
        XCTAssertNotEqual(result.terminationStatus, 0)
        let cancelledActivity = await runner.activity()
        XCTAssertEqual(cancelledActivity.activeOperations, 0)
        XCTAssertEqual(cancelledActivity.cleanupCompletions, 1)
    }

    func testOutputLimitEmitsTruncationAndStillReturnsTermination() async throws {
        let runner = LocalStreamingProcessRunner()
        let policy = try LocalStreamingProcessPolicy(
            chunkBytes: 16,
            maximumBufferedEvents: 8,
            maximumStandardOutputBytes: 32,
            maximumStandardErrorBytes: 32,
            maximumCombinedOutputBytes: 48
        )
        let request = try makeRequest(
            executable: "/usr/bin/awk",
            arguments: ["BEGIN { for (i = 0; i < 100; i++) printf \"x\" }"],
            policy: policy
        )
        let session = try await runner.start(request)

        let events = await collect(session)
        let result = await session.result()

        XCTAssertEqual(data(events, stream: .standardOutput).count, 32)
        XCTAssertEqual(
            events.filter { $0.truncatedStream == .standardOutput }.count,
            1
        )
        XCTAssertEqual(result.truncatedStreams, [.standardOutput])
        XCTAssertEqual(result.terminationReason, .exit)
        XCTAssertEqual(result.terminationStatus, 0)
        XCTAssertNil(result.failure)
    }

    func testConcurrentStreamsCannotOversubscribeCombinedLimit() async throws {
        let runner = LocalStreamingProcessRunner()
        let policy = try LocalStreamingProcessPolicy(
            chunkBytes: 32,
            maximumBufferedEvents: 1,
            maximumStandardOutputBytes: 64,
            maximumStandardErrorBytes: 64,
            maximumCombinedOutputBytes: 64
        )
        let request = try makeRequest(
            executable: "/usr/bin/awk",
            arguments: [
                "BEGIN { printf \"1234567890123456789012345678901234567890\"; printf \"1234567890123456789012345678901234567890\" > \"/dev/stderr\" }"
            ],
            policy: policy
        )
        let session = try await runner.start(request)

        let events = await collect(session)
        let result = await session.result()
        let admitted = data(events, stream: .standardOutput).count
            + data(events, stream: .standardError).count

        XCTAssertEqual(admitted, 64)
        XCTAssertEqual(
            result.standardOutputBytes + result.standardErrorBytes,
            64
        )
        XCTAssertFalse(result.truncatedStreams.isEmpty)
    }

    func testTimeoutAndParentCancellationReturnAfterCleanup() async throws {
        let runner = LocalStreamingProcessRunner()
        let timed = try makeRequest(
            executable: "/bin/sleep",
            arguments: ["5"],
            timeout: 0.1
        )
        let timedSession = try await runner.start(timed)
        let timedResult = await timedSession.result()
        XCTAssertEqual(timedResult.failure, .timedOut)
        let timedActivity = await runner.activity()
        XCTAssertEqual(timedActivity.activeOperations, 0)

        let cancelled = try makeRequest(
            executable: "/bin/sleep",
            arguments: ["5"],
            timeout: 5
        )
        let cancelledSession = try await runner.start(cancelled)
        let waiter = Task { await cancelledSession.result() }
        try await Task.sleep(for: .milliseconds(50))
        waiter.cancel()
        let cancelledResult = await waiter.value

        XCTAssertEqual(cancelledResult.failure, .cancelled)
        let finalActivity = await runner.activity()
        XCTAssertEqual(finalActivity.activeOperations, 0)
        XCTAssertEqual(finalActivity.cleanupCompletions, 2)
    }

    func testCancellingEventConsumerTerminatesOwnedProcess() async throws {
        let runner = LocalStreamingProcessRunner()
        let request = try makeRequest(
            executable: "/bin/sleep",
            arguments: ["5"],
            timeout: 5
        )
        let session = try await runner.start(request)
        let consumer = Task { await session.nextEvent() }
        try await Task.sleep(for: .milliseconds(50))

        consumer.cancel()
        let event = await consumer.value
        XCTAssertNil(event)
        let result = await session.result()
        let activity = await runner.activity()

        XCTAssertEqual(result.failure, .cancelled)
        XCTAssertEqual(activity.activeOperations, 0)
        XCTAssertEqual(activity.cleanupCompletions, 1)
    }

    private func makeRequest(
        executable: String,
        arguments: [String],
        timeout: Double = 2,
        policy: LocalStreamingProcessPolicy = .standard
    ) throws -> LocalStreamingProcessRequest {
        LocalStreamingProcessRequest(
            base: try LocalProcessRequest(
                executableURL: URL(fileURLWithPath: executable),
                arguments: arguments,
                timeoutSeconds: timeout
            ),
            policy: policy
        )
    }

    private func collect(
        _ session: LocalStreamingProcessSession
    ) async -> [LocalProcessStreamEvent] {
        var events: [LocalProcessStreamEvent] = []
        while let event = await session.nextEvent() {
            events.append(event)
        }
        return events
    }

    private func data(
        _ events: [LocalProcessStreamEvent],
        stream: LocalProcessOutputStream
    ) -> Data {
        events.reduce(into: Data()) { result, event in
            if event.stream == stream, let bytes = event.bytes {
                result.append(bytes)
            }
        }
    }
}

private extension LocalProcessStreamEvent {
    var sequence: Int? {
        if case .chunk(let value) = self { return value.sequence }
        if case .truncated(let value) = self { return value.sequence }
        return nil
    }

    var stream: LocalProcessOutputStream? {
        if case .chunk(let value) = self { return value.stream }
        return nil
    }

    var bytes: Data? {
        if case .chunk(let value) = self { return value.bytes }
        return nil
    }

    var truncatedStream: LocalProcessOutputStream? {
        if case .truncated(let value) = self { return value.stream }
        return nil
    }
}
