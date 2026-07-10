import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteCommandOutputTests: XCTestCase {
    func testAccumulatorReturnsSeparateUTF8StreamsAndExitStatus() throws {
        var accumulator = RemoteCommandOutputAccumulator(
            policy: try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 32,
                maximumStandardErrorBytes: 32,
                maximumCombinedOutputBytes: 64
            )
        )

        try accumulator.appendStandardOutput(Data("out".utf8))
        try accumulator.appendStandardError(Data("warn".utf8))
        try accumulator.receiveExitStatus(7)
        let output = try accumulator.finish()

        XCTAssertEqual(output.standardOutput, "out")
        XCTAssertEqual(output.standardError, "warn")
        XCTAssertEqual(output.exitStatus, 7)
    }

    func testAccumulatorRequiresExactlyOneExitStatus() throws {
        let missing = RemoteCommandOutputAccumulator(policy: .standard)
        XCTAssertThrowsError(try missing.finish()) { error in
            XCTAssertEqual(error as? CapsuleError, .remoteCommandMissingExitStatus)
        }

        var duplicate = RemoteCommandOutputAccumulator(policy: .standard)
        try duplicate.receiveExitStatus(0)
        XCTAssertThrowsError(try duplicate.receiveExitStatus(1)) { error in
            XCTAssertEqual(error as? CapsuleError, .connectionFailed(.transport))
        }
    }

    func testAccumulatorEnforcesIndependentAndCombinedBounds() throws {
        let policy = try RemoteCommandOutputPolicy(
            maximumStandardOutputBytes: 3,
            maximumStandardErrorBytes: 4,
            maximumCombinedOutputBytes: 5
        )
        var stdout = RemoteCommandOutputAccumulator(policy: policy)
        XCTAssertThrowsError(try stdout.appendStandardOutput(Data("four".utf8))) { error in
            XCTAssertEqual(
                error as? CapsuleError,
                .remoteCommandOutputLimitExceeded(.standardOutput)
            )
        }

        var stderr = RemoteCommandOutputAccumulator(policy: policy)
        XCTAssertThrowsError(try stderr.appendStandardError(Data("error".utf8))) { error in
            XCTAssertEqual(
                error as? CapsuleError,
                .remoteCommandOutputLimitExceeded(.standardError)
            )
        }

        var combined = RemoteCommandOutputAccumulator(policy: policy)
        try combined.appendStandardOutput(Data("abc".utf8))
        XCTAssertThrowsError(try combined.appendStandardError(Data("def".utf8))) { error in
            XCTAssertEqual(
                error as? CapsuleError,
                .remoteCommandOutputLimitExceeded(.combined)
            )
        }
    }

    func testAccumulatorRejectsInvalidUTF8PerStream() throws {
        var stdout = RemoteCommandOutputAccumulator(policy: .standard)
        try stdout.appendStandardOutput(Data([0xFF]))
        try stdout.receiveExitStatus(0)
        XCTAssertThrowsError(try stdout.finish()) { error in
            XCTAssertEqual(
                error as? CapsuleError,
                .remoteCommandInvalidEncoding(.standardOutput)
            )
        }

        var stderr = RemoteCommandOutputAccumulator(policy: .standard)
        try stderr.appendStandardError(Data([0xFF]))
        try stderr.receiveExitStatus(0)
        XCTAssertThrowsError(try stderr.finish()) { error in
            XCTAssertEqual(
                error as? CapsuleError,
                .remoteCommandInvalidEncoding(.standardError)
            )
        }
    }

    func testNonZeroExitErrorPreservesStructuredResult() throws {
        let result = RemoteCommandResult(
            requestID: UUID(),
            standardOutput: "partial output",
            standardError: "permission denied",
            exitStatus: 13,
            durationMilliseconds: 42
        )

        XCTAssertEqual(
            CapsuleError.remoteCommandRemoteExit(result),
            .remoteCommandRemoteExit(result)
        )
    }
}
