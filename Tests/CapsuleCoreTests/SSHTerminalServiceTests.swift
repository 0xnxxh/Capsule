import Foundation
import NIOCore
import XCTest
@testable import CapsuleCore

final class SSHTerminalServiceTests: XCTestCase {
    func testCredentialValidationFailureAllocatesNoResources() async throws {
        let service = makeService()
        let request = try makeRequest()

        do {
            _ = try await service.start(
                request: request,
                credential: .password(Data()),
                knownHost: nil
            )
            XCTFail("Expected credential validation failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .authenticationFailed)
        }

        let activity = await service.activity()
        XCTAssertEqual(
            activity,
            SSHTerminalActivity(
                activeOperations: 0,
                transportChannels: 0,
                sessionChannels: 0,
                pendingReads: 0,
                pendingWrites: 0,
                peakOperations: 0
            )
        )
    }

    func testOnlyOneForegroundSessionCanBeRegistered() async throws {
        let service = makeService()
        let request = try makeRequest()
        let stream = try await service.start(
            request: request,
            credential: .password(Data("unused".utf8)),
            knownHost: nil
        )

        do {
            _ = try await service.start(
                request: try makeRequest(),
                credential: .password(Data("unused".utf8)),
                knownHost: nil
            )
            XCTFail("Expected the single-session guard")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .terminalSessionAlreadyActive)
        }

        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 1)
        XCTAssertEqual(activity.peakOperations, 1)

        await service.cancel(requestID: request.id)
        let outcome = try await terminalOutcome(from: stream)
        guard case .completed(let result) = outcome else {
            XCTFail("Expected local cancellation result")
            return
        }
        XCTAssertEqual(result.requestID, request.id)
        XCTAssertEqual(result.terminationReason, .localCancel)
        await assertNoActiveResources(service)
    }

    func testCloseBeforeConnectionCompletesIsStructuredAndCleansUp() async throws {
        let service = makeService()
        let request = try makeRequest()
        let stream = try await service.start(
            request: request,
            credential: .password(Data("unused".utf8)),
            knownHost: nil
        )

        await service.close(requestID: request.id)

        let outcome = try await terminalOutcome(from: stream)
        guard case .completed(let result) = outcome else {
            XCTFail("Expected local close result")
            return
        }
        XCTAssertEqual(result.terminationReason, .localClose)
        XCTAssertNil(result.exitStatus)
        await assertNoActiveResources(service)
    }

    func testInputAndSessionIdentityFailBeforeAnyWrite() async throws {
        let service = makeService()
        let request = try makeRequest()
        let stream = try await service.start(
            request: request,
            credential: .password(Data("unused".utf8)),
            knownHost: nil
        )

        do {
            try await service.sendInput(
                requestID: UUID(),
                bytes: Data("x".utf8)
            )
            XCTFail("Expected session identity failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .terminalSessionNotFound)
        }

        do {
            try await service.sendInput(
                requestID: request.id,
                bytes: Data(repeating: 0x61, count: 64 * 1_024 + 1)
            )
            XCTFail("Expected input bound failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .terminalInputTooLarge)
        }

        do {
            try await service.sendInput(
                requestID: request.id,
                bytes: Data("x".utf8)
            )
            XCTFail("Expected active-state failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .terminalSessionNotActive)
        }

        await service.cancel(requestID: request.id)
        _ = try await terminalOutcome(from: stream)
        await assertNoActiveResources(service)
    }

    func testImmediateTaskCancellationAllocatesNoResources() async throws {
        let service = makeService()
        let request = try makeRequest()
        let task = Task {
            try await service.start(
                request: request,
                credential: .password(Data("unused".utf8)),
                knownHost: nil
            )
        }
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .operationCancelled)
        }
        await assertNoActiveResources(service)
    }

    func testConnectionTimeoutCoversSuspendedHandshakeAndCleansUp() async throws {
        let service = makeService()
        let request = try makeRequest(connectionTimeoutSeconds: 1)
        let startedAt = ContinuousClock.now
        let stream = try await service.start(
            request: request,
            credential: .password(Data("unused".utf8)),
            knownHost: nil
        )

        let outcome = try await terminalOutcome(from: stream)

        guard case .failed(let failure) = outcome else {
            XCTFail("Expected connection timeout failure")
            return
        }
        XCTAssertEqual(failure.failure, .transport)
        XCTAssertEqual(failure.error, .operationTimedOut)
        XCTAssertLessThan(startedAt.duration(to: .now), .seconds(3))
        await assertNoActiveResources(service)
    }

    func testResizeBeforeActivationIsCoalescedWithoutMutatingRequest() async throws {
        let service = makeService()
        let initialSize = try TerminalSize(columns: 80, rows: 24)
        let request = try makeRequest(initialSize: initialSize)
        let pendingSize = try TerminalSize(columns: 120, rows: 40)
        let stream = try await service.start(
            request: request,
            credential: .password(Data("unused".utf8)),
            knownHost: nil
        )

        try await service.resize(requestID: request.id, size: pendingSize)

        XCTAssertEqual(request.initialSize, initialSize)
        await service.close(requestID: request.id)
        let outcome = try await terminalOutcome(from: stream)
        guard case .completed(let result) = outcome else {
            XCTFail("Expected local close result")
            return
        }
        XCTAssertEqual(result.terminationReason, .localClose)
        await assertNoActiveResources(service)
    }

    private func makeRequest(
        initialSize: TerminalSize = .standard,
        connectionTimeoutSeconds: Int = 5
    ) throws -> SSHTerminalSessionRequest {
        try SSHTerminalSessionRequest(
            host: CapsuleCore.Host(
                name: "Terminal Test",
                hostname: "192.0.2.1",
                username: "capsule",
                credentialReferenceID: UUID()
            ),
            initialSize: initialSize,
            connectionTimeoutSeconds: connectionTimeoutSeconds
        )
    }

    private func makeService() -> SSHTerminalService {
        SSHTerminalService { _, _, _, _, _, _, connection in
            while connection.cancellationReason == nil {
                try await Task.sleep(for: .milliseconds(10))
            }
            throw CancellationError()
        }
    }

    private func terminalOutcome(
        from stream: AsyncStream<SSHTerminalEvent>
    ) async throws -> SSHTerminalOutcome {
        for await event in stream {
            if case .terminated(let outcome) = event { return outcome }
        }
        throw CapsuleError.connectionFailed(.transport)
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
