import XCTest
@testable import CapsuleCore

final class SSHTerminalStateMachineTests: XCTestCase {
    func testTrustResumeReusesTheSameStateMachinePath() throws {
        var machine = SSHTerminalStateMachine()

        XCTAssertEqual(try machine.apply(.start), .connecting)
        XCTAssertEqual(try machine.apply(.trustRequired), .awaitingTrust)
        XCTAssertEqual(try machine.apply(.resume), .connecting)
        XCTAssertEqual(try machine.apply(.transportConnected), .allocatingPTY)
        XCTAssertEqual(try machine.apply(.activated), .active)
        XCTAssertEqual(try machine.apply(.closeRequested), .closing)
        XCTAssertEqual(try machine.apply(.cleanupSucceeded), .closed)
    }

    func testCredentialResumeUsesTheExplicitAwaitingState() throws {
        var machine = SSHTerminalStateMachine()

        _ = try machine.apply(.start)
        XCTAssertEqual(
            try machine.apply(.credentialRequired),
            .awaitingCredential
        )
        XCTAssertEqual(try machine.apply(.resume), .connecting)
    }

    func testFailureIsTypedAndTerminalOnlyAfterCleanupPathWins() throws {
        var machine = SSHTerminalStateMachine()

        _ = try machine.apply(.start)
        _ = try machine.apply(.transportConnected)
        XCTAssertEqual(
            try machine.apply(.fail(.ptyAllocation)),
            .failed(.ptyAllocation)
        )
    }

    func testInvalidTransitionsFailExplicitlyWithoutChangingState() throws {
        var machine = SSHTerminalStateMachine()

        XCTAssertThrowsError(try machine.apply(.activated)) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidTerminalStateTransition)
        }
        XCTAssertEqual(machine.state, .idle)

        _ = try machine.apply(.start)
        XCTAssertThrowsError(try machine.apply(.resume)) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidTerminalStateTransition)
        }
        XCTAssertEqual(machine.state, .connecting)

        _ = try machine.apply(.transportConnected)
        _ = try machine.apply(.activated)
        _ = try machine.apply(.closeRequested)
        _ = try machine.apply(.cleanupSucceeded)
        XCTAssertThrowsError(try machine.apply(.start)) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidTerminalStateTransition)
        }
        XCTAssertEqual(machine.state, .closed)
    }

    func testFailureTaxonomyRemainsStable() {
        XCTAssertEqual(SSHTerminalFailure.trust.rawValue, "trust")
        XCTAssertEqual(SSHTerminalFailure.authentication.rawValue, "authentication")
        XCTAssertEqual(SSHTerminalFailure.ptyAllocation.rawValue, "pty_allocation")
        XCTAssertEqual(SSHTerminalFailure.shellStartup.rawValue, "shell_startup")
        XCTAssertEqual(
            SSHTerminalFailure.networkDisconnected.rawValue,
            "network_disconnected"
        )
        XCTAssertEqual(
            SSHTerminalFailure.streamBackpressure.rawValue,
            "stream_backpressure"
        )
        XCTAssertEqual(SSHTerminalFailure.cleanup.rawValue, "cleanup")
    }
}
