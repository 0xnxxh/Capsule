import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteCommandRequestFactoryTests: XCTestCase {
    func testSnippetRequestUsesOneRenderedValueAndConfirmationPolicy() throws {
        let host = makeHost(environment: .production)
        let snippet = try CommandSnippet(
            id: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!,
            name: "Restart",
            summary: "Restart one service",
            commandTemplate: "restart {{service}} {{token}}",
            variables: [
                CommandSnippetVariable(
                    key: "service",
                    label: "Service",
                    kind: .text,
                    required: true
                ),
                CommandSnippetVariable(
                    key: "token",
                    label: "Token",
                    kind: .secret,
                    required: true
                )
            ],
            riskLevel: .medium,
            allowedEnvironments: [.production]
        )

        let request = try RemoteCommandRequestFactory.makeSnippetRequest(
            host: host,
            snippet: snippet,
            values: ["service": "api", "token": "SECRET-CANARY"],
            timeoutSeconds: 90,
            outputPolicy: .standard
        )

        XCTAssertEqual(request.host, host)
        XCTAssertEqual(request.command, "restart 'api' 'SECRET-CANARY'")
        XCTAssertEqual(request.displayCommand, "restart 'api' '[REDACTED]'")
        XCTAssertEqual(request.source, .snippet(snippet.id))
        XCTAssertEqual(request.riskLevel, .medium)
        XCTAssertTrue(request.requiresElevatedConfirmation)
    }

    func testManualRequestIsAlwaysHighRiskAndBoundToCurrentEnvironment() throws {
        let host = makeHost(environment: .development)

        let request = try RemoteCommandRequestFactory.makeManualRequest(
            host: host,
            command: "uptime",
            timeoutSeconds: 30,
            outputPolicy: .standard
        )

        XCTAssertEqual(request.riskLevel, .high)
        XCTAssertEqual(request.allowedEnvironments, [.development])
        XCTAssertTrue(request.requiresElevatedConfirmation)
    }

    func testConfirmationRequiresPreviewAndElevatedDecision() throws {
        let request = try RemoteCommandRequestFactory.makeManualRequest(
            host: makeHost(environment: .development),
            command: "true",
            timeoutSeconds: 30,
            outputPolicy: .standard
        )

        XCTAssertThrowsError(
            try RemoteCommandConfirmation.validate(
                request: request,
                confirmation: RemoteCommandConfirmation(
                    previewConfirmed: false,
                    elevatedConfirmed: false
                )
            )
        ) { error in
            XCTAssertEqual(error as? CapsuleError, .remoteCommandConfirmationRequired)
        }
        XCTAssertThrowsError(
            try RemoteCommandConfirmation.validate(
                request: request,
                confirmation: RemoteCommandConfirmation(
                    previewConfirmed: true,
                    elevatedConfirmed: false
                )
            )
        ) { error in
            XCTAssertEqual(error as? CapsuleError, .remoteCommandConfirmationRequired)
        }
        XCTAssertNoThrow(
            try RemoteCommandConfirmation.validate(
                request: request,
                confirmation: RemoteCommandConfirmation(
                    previewConfirmed: true,
                    elevatedConfirmed: true
                )
            )
        )
    }

    private func makeHost(environment: HostEnvironment) -> CapsuleCore.Host {
        CapsuleCore.Host(
            name: "Request Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: UUID(),
            environment: environment
        )
    }
}
