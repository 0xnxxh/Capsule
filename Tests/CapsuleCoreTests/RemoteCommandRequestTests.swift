import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteCommandRequestTests: XCTestCase {
    func testFailureCategoriesRemainExactForUIAndAuditProjection() {
        let result = RemoteCommandResult(
            requestID: UUID(),
            standardOutput: "",
            standardError: "denied",
            exitStatus: 7,
            durationMilliseconds: 1
        )
        XCTAssertEqual(
            CapsuleError.remoteCommandRemoteExit(result)
                .remoteCommandFailureCategory,
            .nonZeroExit
        )
        XCTAssertEqual(
            CapsuleError.operationTimedOut.remoteCommandFailureCategory,
            .timeout
        )
        XCTAssertEqual(
            CapsuleError.operationCancelled.remoteCommandFailureCategory,
            .cancellation
        )
        XCTAssertEqual(
            CapsuleError.authenticationFailed.remoteCommandFailureCategory,
            .authentication
        )
        XCTAssertEqual(
            CapsuleError.remoteCommandOutputLimitExceeded(.combined)
                .remoteCommandFailureCategory,
            .outputLimit
        )
    }

    func testPreviewKeepsTheExactImmutableRequest() throws {
        let request = try RemoteCommandExecutionRequest(
            id: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!,
            host: makeHost(),
            command: "printf '%s' 'hello'",
            displayCommand: "printf '%s' 'hello'",
            timeoutSeconds: 45,
            outputPolicy: try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 32_768,
                maximumStandardErrorBytes: 16_384,
                maximumCombinedOutputBytes: 49_152
            ),
            riskLevel: .medium,
            allowedEnvironments: [.development, .staging],
            source: .manual,
            operationSummary: "Print a test value",
            requiresElevatedConfirmation: false
        )

        let preview = RemoteCommandPreview(request: request)

        XCTAssertEqual(preview.request, request)
        XCTAssertEqual(preview.request.host, request.host)
        XCTAssertEqual(preview.request.command, request.command)
        XCTAssertEqual(preview.request.timeoutSeconds, request.timeoutSeconds)
        XCTAssertEqual(preview.request.outputPolicy, request.outputPolicy)
    }

    func testRequestRejectsEmptyOversizedOrControlCharacterCommands() throws {
        XCTAssertThrowsError(try makeRequest(command: "")) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidRemoteCommand)
        }
        XCTAssertThrowsError(
            try makeRequest(command: String(repeating: "x", count: 16 * 1_024 + 1))
        ) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidRemoteCommand)
        }
        for command in ["echo one\necho two", "echo\tvalue", "printf '\0'"] {
            XCTAssertThrowsError(try makeRequest(command: command)) { error in
                XCTAssertEqual(error as? CapsuleError, .invalidRemoteCommand)
            }
        }
    }

    func testRequestRejectsInvalidTimeoutEnvironmentAndOutputPolicy() throws {
        XCTAssertThrowsError(try makeRequest(timeoutSeconds: 0)) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidRemoteCommandTimeout)
        }
        XCTAssertThrowsError(try makeRequest(timeoutSeconds: 901)) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidRemoteCommandTimeout)
        }
        XCTAssertThrowsError(try makeRequest(allowedEnvironments: [.production])) { error in
            XCTAssertEqual(error as? CapsuleError, .remoteCommandEnvironmentBlocked)
        }
        XCTAssertThrowsError(
            try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 0,
                maximumStandardErrorBytes: 1,
                maximumCombinedOutputBytes: 1
            )
        ) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidRemoteCommandOutputPolicy)
        }
        XCTAssertThrowsError(
            try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 8 * 1_024 * 1_024 + 1,
                maximumStandardErrorBytes: 1,
                maximumCombinedOutputBytes: 8 * 1_024 * 1_024 + 2
            )
        ) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidRemoteCommandOutputPolicy)
        }
        XCTAssertThrowsError(
            try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 2,
                maximumStandardErrorBytes: 2,
                maximumCombinedOutputBytes: 1
            )
        ) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidRemoteCommandOutputPolicy)
        }
    }

    private func makeRequest(
        command: String = "true",
        timeoutSeconds: Int = 30,
        allowedEnvironments: Set<HostEnvironment> = [.development]
    ) throws -> RemoteCommandExecutionRequest {
        try RemoteCommandExecutionRequest(
            host: makeHost(),
            command: command,
            displayCommand: command,
            timeoutSeconds: timeoutSeconds,
            outputPolicy: .standard,
            riskLevel: .low,
            allowedEnvironments: allowedEnvironments,
            source: .manual,
            operationSummary: "Test command",
            requiresElevatedConfirmation: false
        )
    }

    private func makeHost() -> CapsuleCore.Host {
        CapsuleCore.Host(
            name: "Command Host",
            hostname: "127.0.0.1",
            port: 22,
            username: "capsule",
            credentialReferenceID: UUID(),
            environment: .development
        )
    }
}
