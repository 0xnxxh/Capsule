import Foundation
import XCTest
@testable import CapsuleCore

final class LocalProcessRunnerTests: XCTestCase {
    func testRunnerCapturesStandardOutputAndExitStatus() async throws {
        let runner = LocalProcessRunner()
        let request = try LocalProcessRequest(
            executableURL: URL(fileURLWithPath: "/usr/bin/printf"),
            arguments: ["%s", "capsule-output"],
            timeoutSeconds: 2
        )

        let result = try await runner.execute(request)

        XCTAssertEqual(result.requestID, request.id)
        XCTAssertEqual(result.standardOutput, "capsule-output")
        XCTAssertEqual(result.standardError, "")
        XCTAssertEqual(result.terminationReason, .exit)
        XCTAssertEqual(result.terminationStatus, 0)
        XCTAssertGreaterThanOrEqual(result.durationMilliseconds, 0)
        let activity = await runner.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testRunnerPreservesNonZeroExitAndStandardError() async throws {
        let runner = LocalProcessRunner()
        let request = try LocalProcessRequest(
            executableURL: URL(fileURLWithPath: "/bin/ls"),
            arguments: ["/capsule-path-that-does-not-exist"],
            timeoutSeconds: 2
        )

        let result = try await runner.execute(request)

        XCTAssertNotEqual(result.terminationStatus, 0)
        XCTAssertFalse(result.standardError.isEmpty)
        XCTAssertEqual(result.terminationReason, .exit)
        let activity = await runner.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testRunnerTimesOutAndCleansUp() async throws {
        let runner = LocalProcessRunner()
        let request = try LocalProcessRequest(
            executableURL: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["5"],
            timeoutSeconds: 0.1
        )

        await assertLocalProcessFailure(.timedOut) {
            _ = try await runner.execute(request)
        }
        let activity = await runner.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testRunnerCancellationIsExplicitAndCleansUp() async throws {
        let runner = LocalProcessRunner()
        let request = try LocalProcessRequest(
            executableURL: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["5"],
            timeoutSeconds: 5
        )
        let task = Task { try await runner.execute(request) }
        try await Task.sleep(for: .milliseconds(100))

        await runner.cancel(requestID: request.id)

        await assertLocalProcessFailure(.cancelled) {
            _ = try await task.value
        }
        let activity = await runner.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testRunnerFailsClosedWhenOutputLimitIsExceeded() async throws {
        let runner = LocalProcessRunner()
        let outputPolicy = try LocalProcessOutputPolicy(
            maximumStandardOutputBytes: 32,
            maximumStandardErrorBytes: 32,
            maximumCombinedOutputBytes: 64
        )
        let request = try LocalProcessRequest(
            executableURL: URL(fileURLWithPath: "/usr/bin/yes"),
            arguments: ["capsule"],
            timeoutSeconds: 2,
            outputPolicy: outputPolicy
        )

        await assertLocalProcessFailure(.outputLimitExceeded(.standardOutput)) {
            _ = try await runner.execute(request)
        }
        let activity = await runner.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testRunnerUsesOnlyExplicitEnvironment() async throws {
        let runner = LocalProcessRunner()
        let environment = try LocalProcessEnvironment(values: [
            "HOME": "/tmp/capsule-explicit-home",
            "LC_ALL": "C"
        ])
        let request = try LocalProcessRequest(
            executableURL: URL(fileURLWithPath: "/usr/bin/printenv"),
            arguments: ["HOME"],
            environment: environment,
            timeoutSeconds: 2
        )

        let result = try await runner.execute(request)

        XCTAssertEqual(result.standardOutput, "/tmp/capsule-explicit-home\n")
    }

    func testRunnerFailsClosedWhenCombinedOutputLimitIsExceeded() async throws {
        let runner = LocalProcessRunner()
        let outputPolicy = try LocalProcessOutputPolicy(
            maximumStandardOutputBytes: 64,
            maximumStandardErrorBytes: 64,
            maximumCombinedOutputBytes: 64
        )
        let request = try LocalProcessRequest(
            executableURL: URL(fileURLWithPath: "/usr/bin/awk"),
            arguments: [
                "BEGIN { printf \"1234567890123456789012345678901234567890\"; printf \"1234567890123456789012345678901234567890\" > \"/dev/stderr\" }"
            ],
            timeoutSeconds: 2,
            outputPolicy: outputPolicy
        )

        await assertLocalProcessFailure(.outputLimitExceeded(.combined)) {
            _ = try await runner.execute(request)
        }
        let activity = await runner.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }
}

private func assertLocalProcessFailure(
    _ expected: LocalProcessFailure,
    operation: () async throws -> Void
) async {
    do {
        try await operation()
        XCTFail("Expected \(expected)")
    } catch {
        XCTAssertEqual(error as? LocalProcessFailure, expected)
    }
}
