import Foundation
import XCTest
@testable import CapsuleCore

final class SSHTerminalResilienceIntegrationTests: XCTestCase {
    func testHandshakeTimeoutCoversBlackholeAndCleansUp() async throws {
        let environment = try SSHTerminalIntegrationEnvironment.load()
        guard let blackholePort = environment.blackholePort else {
            throw XCTSkip("SSH blackhole is not active")
        }
        let service = SSHTerminalService()
        let request = try SSHTerminalSessionRequest(
            host: environment.host(port: blackholePort),
            connectionTimeoutSeconds: 1
        )
        let startedAt = ContinuousClock.now
        let stream = try await service.start(
            request: request,
            credential: .password(environment.password),
            knownHost: nil
        )

        let collected = try await collectTerminalSession(
            stream: stream,
            service: service,
            requestID: nil
        )

        guard case .failed(let failure) = collected.outcome else {
            XCTFail("Expected handshake timeout failure")
            return
        }
        XCTAssertEqual(failure.failure, .transport)
        XCTAssertEqual(failure.error, .operationTimedOut)
        XCTAssertLessThan(startedAt.duration(to: .now), .seconds(3))
        await assertNoActiveResources(service)
        print("PASS terminal-handshake-timeout")
    }

    func testLargeOutputBackpressureAndCleanup() async throws {
        let environment = try SSHTerminalIntegrationEnvironment.load()
        let service = SSHTerminalService()
        let host = environment.host()
        let knownHost = try await trustedHost(
            service: service,
            host: host,
            password: environment.password
        )
        let request = try SSHTerminalSessionRequest(host: host)
        let stream = try await service.start(
            request: request,
            credential: .password(environment.password),
            knownHost: knownHost
        )
        let recorder = TerminalOutputRecorder()
        let collector = Task {
            try await collectTerminalSession(
                stream: stream,
                service: service,
                requestID: request.id,
                outputRecorder: recorder,
                firstAcknowledgementDelay: .milliseconds(500)
            )
        }

        try await waitForBufferedOutput(recorder: recorder)
        let paused = await service.activity()
        XCTAssertEqual(paused.pendingReads, 0)
        try await service.sendInput(
            requestID: request.id,
            bytes: Data(
                "i=0; while [ \"$i\" -lt 20000 ]; do printf '0123456789abcdef'; i=$((i+1)); done; printf '__LARGE_DONE__'; exit 0\r".utf8
            )
        )

        let collected = try await collector.value
        XCTAssertGreaterThan(collected.output.utf8.count, 300_000)
        XCTAssertTrue(collected.output.contains("__LARGE_DONE__"))
        guard case .completed(let result) = collected.outcome else {
            XCTFail("Expected large-output remote exit")
            return
        }
        XCTAssertEqual(result.exitStatus, 0)
        XCTAssertEqual(result.terminationReason, .remoteExit)
        await assertNoActiveResources(service)
        print("PASS terminal-large-output-backpressure")
    }

    func testInactivityWatchdogFailsAndCleansUp() async throws {
        let environment = try SSHTerminalIntegrationEnvironment.load()
        let service = SSHTerminalService()
        let host = environment.host()
        let knownHost = try await trustedHost(
            service: service,
            host: host,
            password: environment.password
        )
        let keepalive = try TerminalKeepalivePolicy(
            tcpEnabled: true,
            idleSeconds: 1,
            intervalSeconds: 1,
            probeCount: 1,
            inactivityTimeoutSeconds: 10
        )
        let request = try SSHTerminalSessionRequest(
            host: host,
            keepalivePolicy: keepalive
        )
        let stream = try await service.start(
            request: request,
            credential: .password(environment.password),
            knownHost: knownHost
        )
        let collector = Task {
            try await collectTerminalSession(
                stream: stream,
                service: service,
                requestID: request.id
            )
        }
        try await waitForActive(service)
        let startedAt = ContinuousClock.now

        let collected = try await collector.value

        guard case .failed(let failure) = collected.outcome else {
            XCTFail("Expected keepalive watchdog failure")
            return
        }
        XCTAssertEqual(failure.failure, .keepalive)
        XCTAssertEqual(failure.error, .terminalKeepaliveTimedOut)
        XCTAssertEqual(failure.terminationReason, .keepaliveFailure)
        XCTAssertLessThan(startedAt.duration(to: .now), .seconds(13))
        await assertNoActiveResources(service)
        print("PASS terminal-inactivity-watchdog")
    }

    func testPTYRejectionNeverPublishesActiveSession() async throws {
        let environment = try SSHTerminalIntegrationEnvironment.load()
        guard let rejectedPTYPort = environment.rejectedPTYPort else {
            throw XCTSkip("PTY rejection fixture is not active")
        }
        let service = SSHTerminalService()
        let host = environment.host(port: rejectedPTYPort)
        let knownHost = try await trustedHost(
            service: service,
            host: host,
            password: environment.password
        )
        let request = try SSHTerminalSessionRequest(host: host)
        let stream = try await service.start(
            request: request,
            credential: .password(environment.password),
            knownHost: knownHost
        )

        let collected = try await collectTerminalSession(
            stream: stream,
            service: service,
            requestID: nil
        )

        guard case .failed(let failure) = collected.outcome else {
            XCTFail("Expected PTY allocation failure")
            return
        }
        XCTAssertEqual(failure.failure, .ptyAllocation)
        XCTAssertEqual(failure.error, .terminalPTYAllocationFailed)
        XCTAssertFalse(collected.states.contains(.active))
        await assertNoActiveResources(service)
        print("PASS terminal-pty-rejection")
    }

    func testControlledNetworkDisconnectIsDistinctAndCleansUp() async throws {
        let environment = try SSHTerminalIntegrationEnvironment.load()
        guard let containerName = environment.containerName else {
            throw XCTSkip("Controlled SSH container name is unavailable")
        }
        let service = SSHTerminalService()
        let host = environment.host()
        let knownHost = try await trustedHost(
            service: service,
            host: host,
            password: environment.password
        )
        let request = try SSHTerminalSessionRequest(host: host)
        let stream = try await service.start(
            request: request,
            credential: .password(environment.password),
            knownHost: knownHost
        )
        let collector = Task {
            try await collectTerminalSession(
                stream: stream,
                service: service,
                requestID: request.id
            )
        }
        try await waitForActive(service)
        let startedAt = ContinuousClock.now

        try deleteControlledContainer(named: containerName)
        let collected = try await collector.value

        guard case .failed(let failure) = collected.outcome else {
            XCTFail("Expected network disconnect failure")
            return
        }
        XCTAssertEqual(failure.failure, .networkDisconnected)
        XCTAssertEqual(failure.terminationReason, .networkDisconnect)
        XCTAssertLessThan(startedAt.duration(to: .now), .seconds(3))
        await assertNoActiveResources(service)
        print("PASS terminal-network-disconnect")
    }

    private func trustedHost(
        service: SSHTerminalService,
        host: CapsuleCore.Host,
        password: Data
    ) async throws -> KnownHostRecord {
        let request = try SSHTerminalSessionRequest(host: host)
        let stream = try await service.start(
            request: request,
            credential: .password(password),
            knownHost: nil
        )
        let collected = try await collectTerminalSession(
            stream: stream,
            service: service,
            requestID: nil
        )
        guard case .failed(let failure) = collected.outcome,
              case .trustRequired(let presentation) = failure.error else {
            throw CapsuleError.connectionFailed(.knownHost)
        }
        await assertNoActiveResources(service)
        return KnownHostRecord(
            hostID: host.id,
            algorithm: presentation.algorithm,
            openSSHKey: presentation.openSSHKey,
            fingerprint: presentation.fingerprint
        )
    }

    private func waitForActive(_ service: SSHTerminalService) async throws {
        for _ in 0..<200 {
            let activity = await service.activity()
            if activity.sessionChannels == 1, activity.pendingReads == 1 { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CapsuleError.terminalSessionNotActive
    }

    private func waitForBufferedOutput(
        recorder: TerminalOutputRecorder
    ) async throws {
        for _ in 0..<200 {
            if await recorder.byteCount() > 0 { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CapsuleError.operationTimedOut
    }

    private func deleteControlledContainer(named name: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["container", "delete", "--force", name]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CapsuleError.connectionFailed(.transport)
        }
    }

    private func assertNoActiveResources(
        _ service: SSHTerminalService,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 0, file: file, line: line)
        XCTAssertEqual(activity.transportChannels, 0, file: file, line: line)
        XCTAssertEqual(activity.sessionChannels, 0, file: file, line: line)
        XCTAssertEqual(activity.pendingReads, 0, file: file, line: line)
        XCTAssertEqual(activity.pendingWrites, 0, file: file, line: line)
    }
}
