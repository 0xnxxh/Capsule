import Foundation
import XCTest
@testable import CapsuleCore

final class SSHProbeContractTests: XCTestCase {
    func testOutputRequiresExplicitZeroExitStatus() throws {
        var output = ProbeOutputAccumulator(maximumBytes: 16)
        try output.appendStdout(Data("ok".utf8))

        XCTAssertThrowsError(try output.finish()) { error in
            XCTAssertEqual(error as? CapsuleError, .probeMissingExitStatus)
        }
    }

    func testOutputRejectsNonZeroExitAndStandardError() throws {
        var nonZero = ProbeOutputAccumulator(maximumBytes: 16)
        XCTAssertThrowsError(try nonZero.receiveExitStatus(7)) { error in
            XCTAssertEqual(error as? CapsuleError, .probeRemoteExit(7))
        }

        var standardError = ProbeOutputAccumulator(maximumBytes: 16)
        XCTAssertThrowsError(try standardError.receiveStderr(Data("failed".utf8))) { error in
            XCTAssertEqual(error as? CapsuleError, .probeStandardError)
        }
    }

    func testOutputLimitIsEnforcedBeforeAppend() throws {
        var output = ProbeOutputAccumulator(maximumBytes: 4)
        try output.appendStdout(Data("1234".utf8))

        XCTAssertThrowsError(try output.appendStdout(Data("5".utf8))) { error in
            XCTAssertEqual(error as? CapsuleError, .probeOutputTooLarge)
        }
    }

    func testInvalidInputFailsBeforeOpeningAConnection() async throws {
        let service = SSHProbeService()
        let validHost = CapsuleCore.Host(
            name: "Contract Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: UUID()
        )

        var invalidHostname = validHost
        invalidHostname.hostname = "bad host"
        await assertProbeError(.invalidHostname, service: service, host: invalidHostname)

        var invalidPort = validHost
        invalidPort.port = 0
        await assertProbeError(.invalidPort, service: service, host: invalidPort)

        var invalidUsername = validHost
        invalidUsername.username = " "
        await assertProbeError(.invalidUsername, service: service, host: invalidUsername)

        var controlUsername = validHost
        controlUsername.username = "capsule\nroot"
        await assertProbeError(.invalidUsername, service: service, host: controlUsername)

        var oversizedUsername = validHost
        oversizedUsername.username = String(repeating: "u", count: 256)
        await assertProbeError(.invalidUsername, service: service, host: oversizedUsername)

        await assertProbeError(
            .invalidProbeTimeout,
            service: service,
            host: validHost,
            timeoutSeconds: 0
        )
        await assertProbeError(
            .knownHostMismatch,
            service: service,
            host: validHost,
            knownHost: KnownHostRecord(
                hostID: UUID(),
                algorithm: "ssh-ed25519",
                openSSHKey: "ssh-ed25519 test",
                fingerprint: "SHA256:test"
            )
        )
        await assertProbeError(
            .authenticationFailed,
            service: service,
            host: validHost,
            credential: .password(Data())
        )
        await assertProbeError(
            .authenticationFailed,
            service: service,
            host: validHost,
            credential: .password(Data(repeating: 0x61, count: 4_097))
        )
        await assertProbeError(
            .authenticationFailed,
            service: service,
            host: validHost,
            credential: .password(Data("unused".utf8)),
            unsavedPassphrase: Data("not-allowed".utf8)
        )
        await assertProbeError(
            .unsupportedPrivateKey,
            service: service,
            host: validHost,
            credential: .privateKey(Data(repeating: 0x61, count: 1_048_577), savedPassphrase: nil)
        )

        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 0)
        XCTAssertEqual(activity.transportChannels, 0)
        XCTAssertEqual(activity.sessionChannels, 0)
        XCTAssertEqual(activity.peakOperations, 0)
    }

    func testImmediateCancellationCannotRegisterLateResources() async {
        let service = SSHProbeService()
        let host = CapsuleCore.Host(
            name: "Immediate cancellation",
            hostname: "192.0.2.1",
            username: "capsule",
            credentialReferenceID: UUID()
        )

        for _ in 0..<20 {
            let operation = Task {
                try await service.probe(
                    host: host,
                    credential: .password(Data("unused".utf8)),
                    knownHost: nil,
                    timeoutSeconds: 5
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

    private func assertProbeError(
        _ expected: CapsuleError,
        service: SSHProbeService,
        host: CapsuleCore.Host,
        credential: CredentialSecret = .password(Data("unused".utf8)),
        unsavedPassphrase: Data? = nil,
        knownHost: KnownHostRecord? = nil,
        timeoutSeconds: Int = 1
    ) async {
        do {
            _ = try await service.probe(
                host: host,
                credential: credential,
                unsavedPassphrase: unsavedPassphrase,
                knownHost: knownHost,
                timeoutSeconds: timeoutSeconds
            )
            XCTFail("Expected \(expected)")
        } catch {
            XCTAssertEqual(error as? CapsuleError, expected)
        }
    }
}
