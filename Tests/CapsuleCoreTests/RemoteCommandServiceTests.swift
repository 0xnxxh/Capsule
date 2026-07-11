import Foundation
import NIOCore
import NIOEmbedded
@preconcurrency import NIOSSH
import XCTest
@testable import CapsuleCore

final class RemoteCommandServiceTests: XCTestCase {
    func testOutputLimitDefersFailureUntilChannelRemoval() throws {
        let loop = EmbeddedEventLoop()
        let channel = EmbeddedChannel(loop: loop)
        let handler = RemoteCommandOutputHandler(
            eventLoop: loop,
            policy: try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 1,
                maximumStandardErrorBytes: 1,
                maximumCombinedOutputBytes: 2
            )
        )
        try channel.pipeline.syncOperations.addHandler(handler)

        XCTAssertNoThrow(
            try channel.writeInbound(
                SSHChannelData(
                    type: .channel,
                    data: .byteBuffer(ByteBuffer(bytes: Data("too large".utf8)))
                )
            )
        )
        channel.close(promise: nil)
        loop.run()
        XCTAssertThrowsError(try handler.result.wait()) {
            XCTAssertEqual(
                $0 as? CapsuleError,
                .remoteCommandOutputLimitExceeded(.standardOutput)
            )
        }

        XCTAssertFalse(channel.isActive)
        _ = try? channel.finish()
    }

    func testHandshakeHandlerRemovalFailsPendingAuthentication() throws {
        let channel = EmbeddedChannel()
        let handler = SSHHandshakeHandler(eventLoop: channel.eventLoop)
        try channel.pipeline.syncOperations.addHandler(handler)

        _ = channel.pipeline.syncOperations.removeHandler(handler)

        XCTAssertThrowsError(try handler.authenticated.wait()) { error in
            XCTAssertEqual(error as? ChannelError, .eof)
        }
        XCTAssertNoThrow(try channel.finish())
    }

    func testImmediateCancellationCannotRegisterLateResources() async throws {
        let service = RemoteCommandService()
        let request = try makeRequest()

        for _ in 0..<20 {
            let operation = Task {
                try await service.execute(
                    request: request,
                    credential: .password(Data("unused".utf8)),
                    knownHost: nil
                )
            }
            operation.cancel()
            do {
                _ = try await operation.value
                XCTFail("Expected cancellation")
            } catch {
                XCTAssertEqual(error as? CapsuleError, .operationCancelled)
            }
            for _ in 0..<5 { await Task.yield() }
            let activity = await service.activity()
            XCTAssertEqual(activity.activeOperations, 0)
            XCTAssertEqual(activity.transportChannels, 0)
            XCTAssertEqual(activity.sessionChannels, 0)
        }
    }

    func testCredentialValidationFailureAllocatesNoResources() async throws {
        let service = RemoteCommandService()
        let host = CapsuleCore.Host(
            name: "Command Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: UUID()
        )
        let request = try RemoteCommandExecutionRequest(
            host: host,
            command: "true",
            displayCommand: "true",
            timeoutSeconds: 30,
            outputPolicy: .standard,
            riskLevel: .low,
            allowedEnvironments: [.development],
            source: .manual,
            operationSummary: "Test command",
            requiresElevatedConfirmation: false
        )

        do {
            _ = try await service.execute(
                request: request,
                credential: .password(Data()),
                knownHost: nil
            )
            XCTFail("Expected authentication validation failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .authenticationFailed)
        }

        let activity = await service.activity()
        XCTAssertEqual(
            activity,
            RemoteCommandActivity(
                activeOperations: 0,
                transportChannels: 0,
                sessionChannels: 0,
                peakOperations: 0
            )
        )
    }

    func testKnownHostMismatchAllocatesNoResources() async throws {
        let service = RemoteCommandService()
        let host = CapsuleCore.Host(
            name: "Command Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: UUID()
        )
        let request = try RemoteCommandExecutionRequest(
            host: host,
            command: "true",
            displayCommand: "true",
            timeoutSeconds: 30,
            outputPolicy: .standard,
            riskLevel: .low,
            allowedEnvironments: [.development],
            source: .manual,
            operationSummary: "Test command",
            requiresElevatedConfirmation: false
        )
        let knownHost = KnownHostRecord(
            hostID: UUID(),
            algorithm: "ssh-ed25519",
            openSSHKey: "ssh-ed25519 invalid",
            fingerprint: "SHA256:invalid"
        )

        do {
            _ = try await service.execute(
                request: request,
                credential: .password(Data("password".utf8)),
                knownHost: knownHost
            )
            XCTFail("Expected known-host mismatch")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .knownHostMismatch)
        }

        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 0)
        XCTAssertEqual(activity.transportChannels, 0)
        XCTAssertEqual(activity.sessionChannels, 0)
        XCTAssertEqual(activity.peakOperations, 0)
    }

    private func makeRequest() throws -> RemoteCommandExecutionRequest {
        try RemoteCommandExecutionRequest(
            host: CapsuleCore.Host(
                name: "Cancelled Command",
                hostname: "192.0.2.1",
                username: "capsule",
                credentialReferenceID: UUID()
            ),
            command: "true",
            displayCommand: "true",
            timeoutSeconds: 5,
            outputPolicy: .standard,
            riskLevel: .low,
            allowedEnvironments: [.development],
            source: .manual,
            operationSummary: "Test command",
            requiresElevatedConfirmation: false
        )
    }
}
