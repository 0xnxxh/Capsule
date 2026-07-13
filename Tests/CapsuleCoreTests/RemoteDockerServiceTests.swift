import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerServiceTests: XCTestCase {
    func testMutationServiceUsesAdapterCommandAndPreservesRemoteResult() async throws {
        let executor = RecordingRemoteCommandExecutor()
        let service = RemoteDockerService(executor: executor)
        let fixture = try MutationServiceFixture()
        let request = try fixture.request(.containerStart(fixture.container))
        await executor.setResult(
            RemoteCommandResult(
                requestID: request.id,
                standardOutput: "abc123\n",
                standardError: "warning",
                exitStatus: 0,
                durationMilliseconds: 3
            )
        )

        let result = try await service.execute(
            request: request,
            credential: .password(Data("password".utf8)),
            knownHost: nil
        )

        XCTAssertEqual(result.requestID, request.id)
        XCTAssertEqual(result.hostID, fixture.host.id)
        XCTAssertEqual(result.exitStatus, 0)
        XCTAssertEqual(result.standardOutput, "abc123\n")
        let recorded = await executor.lastRequest()
        let executed = try XCTUnwrap(recorded)
        XCTAssertEqual(executed.command, "docker container start 'abc123'")
        XCTAssertEqual(executed.displayCommand, executed.command)
        XCTAssertEqual(executed.outputPolicy, request.outputPolicy)
    }

    func testMutationServicePreservesNonZeroAndMapsNoResultFailure() async throws {
        let executor = RecordingRemoteCommandExecutor()
        let service = RemoteDockerService(executor: executor)
        let fixture = try MutationServiceFixture()
        let request = try fixture.request(.containerStart(fixture.container))
        await executor.setError(
            .remoteCommandRemoteExit(
                RemoteCommandResult(
                    requestID: request.id,
                    standardOutput: "partial",
                    standardError: "failed",
                    exitStatus: 1,
                    durationMilliseconds: 4
                )
            )
        )

        let result = try await service.execute(
            request: request,
            credential: .password(Data("password".utf8)),
            knownHost: nil
        )
        XCTAssertEqual(result.exitStatus, 1)
        XCTAssertEqual(result.standardOutput, "partial")
        XCTAssertEqual(result.standardError, "failed")

        await executor.setError(.operationTimedOut)
        do {
            _ = try await service.execute(
                request: request,
                credential: .password(Data("password".utf8)),
                knownHost: nil
            )
            XCTFail("Expected mutation execution failure")
        } catch let error as RemoteDockerMutationExecutionFailure {
            XCTAssertEqual(error.failure, .ssh(.operationTimedOut))
            XCTAssertEqual(error.dispatchState, .outcomeUnknown)
        }
    }

    func testMutationServiceCancelledBeforeExecutorIsNotDispatched() async throws {
        let executor = RecordingRemoteCommandExecutor()
        let service = RemoteDockerService(executor: executor)
        let fixture = try MutationServiceFixture()
        let request = try fixture.request(.containerStart(fixture.container))

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.execute(
                request: request,
                credential: .password(Data("password".utf8)),
                knownHost: nil
            )
        }
        do {
            _ = try await task.value
            XCTFail("Expected pre-dispatch cancellation")
        } catch let error as RemoteDockerMutationExecutionFailure {
            XCTAssertEqual(error.failure, .ssh(.operationCancelled))
            XCTAssertEqual(error.dispatchState, .notDispatched)
        }
        let recorded = await executor.lastRequest()
        XCTAssertNil(recorded)
    }

    func testMutationServiceMapsExecutorCancellationToUnknownOutcome() async throws {
        let executor = CancellationRemoteCommandExecutor()
        let service = RemoteDockerService(executor: executor)
        let fixture = try MutationServiceFixture()
        let request = try fixture.request(.containerStart(fixture.container))

        do {
            _ = try await service.execute(
                request: request,
                credential: .password(Data("password".utf8)),
                knownHost: nil
            )
            XCTFail("Expected cancellation after dispatch")
        } catch let error as RemoteDockerMutationExecutionFailure {
            XCTAssertEqual(error.failure, .ssh(.operationCancelled))
            XCTAssertEqual(error.dispatchState, .outcomeUnknown)
        }
    }

    func testServiceUsesAdapterRenderedRequestAndProjectsActivity() async throws {
        let executor = RecordingRemoteCommandExecutor()
        let service = RemoteDockerService(executor: executor)
        let host = makeHost()
        let request = try RemoteDockerReadRequest(
            host: host,
            operation: .listImages,
            timeoutSeconds: 30
        )
        await executor.setResult(
            RemoteCommandResult(
                requestID: request.id,
                standardOutput: #"{"ID":"sha256:image","Repository":"nginx","Tag":"latest","Digest":"<none>","CreatedAt":"now","Size":"1MB"}"#,
                standardError: "",
                exitStatus: 0,
                durationMilliseconds: 2
            )
        )

        let result = try await service.execute(
            request: request,
            credential: .password(Data("password".utf8)),
            knownHost: nil
        )

        guard case .images(let images) = result.payload else {
            return XCTFail("Expected images")
        }
        XCTAssertEqual(images.count, 1)
        let recordedRequest = await executor.lastRequest()
        let executed = try XCTUnwrap(recordedRequest)
        XCTAssertEqual(executed.id, request.id)
        XCTAssertEqual(executed.host.id, host.id)
        XCTAssertTrue(executed.command.contains("docker image ls"))
        let activity = await service.activity()
        XCTAssertEqual(
            activity,
            RemoteDockerActivity(
                activeOperations: 0,
                transportChannels: 0,
                sessionChannels: 0,
                peakOperations: 1
            )
        )
    }

    func testServiceMapsDockerAndSSHFailuresWithoutFallback() async throws {
        let executor = RecordingRemoteCommandExecutor()
        let service = RemoteDockerService(executor: executor)
        let host = makeHost()

        let binaryRequest = try RemoteDockerReadRequest(
            host: host,
            operation: .dockerClientVersion,
            timeoutSeconds: 30
        )
        await executor.setError(
            .remoteCommandRemoteExit(
                RemoteCommandResult(
                    requestID: binaryRequest.id,
                    standardOutput: "",
                    standardError: "sh: docker: not found",
                    exitStatus: 127,
                    durationMilliseconds: 1
                )
            )
        )
        await XCTAssertThrowsRemoteDocker(
            .binaryMissing,
            try await service.execute(
                request: binaryRequest,
                credential: .password(Data("password".utf8)),
                knownHost: nil
            )
        )

        let serverRequest = try RemoteDockerReadRequest(
            host: host,
            operation: .dockerServerVersion,
            timeoutSeconds: 30
        )
        await executor.setError(.operationTimedOut)
        await XCTAssertThrowsRemoteDocker(
            .ssh(.operationTimedOut),
            try await service.execute(
                request: serverRequest,
                credential: .password(Data("password".utf8)),
                knownHost: nil
            )
        )
    }

    private func XCTAssertThrowsRemoteDocker<T>(
        _ expected: RemoteDockerFailure,
        _ expression: @autoclosure () async throws -> T,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await expression()
            XCTFail("Expected failure", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? RemoteDockerFailure, expected, file: file, line: line)
        }
    }

    private func makeHost() -> CapsuleCore.Host {
        CapsuleCore.Host(
            name: "Docker Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: UUID(),
            environment: .development
        )
    }
}

private struct MutationServiceFixture {
    let host: CapsuleCore.Host
    let sampledAt = Date(timeIntervalSince1970: 500)
    let capability: RemoteDockerCapabilityVersion
    let container: RemoteDockerContainerIdentity

    init() throws {
        host = CapsuleCore.Host(
            name: "Docker Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: UUID(),
            environment: .development
        )
        capability = RemoteDockerCapabilityVersion(
            dockerCLI: try .parse("24.0.9"),
            engine: try .parse("24.0.9"),
            apiVersion: "1.43",
            compose: try .parse("2.24.7"),
            capabilities: Set(RemoteDockerCapability.allCases)
        )
        container = RemoteDockerContainerIdentity(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "abc123",
            name: "web"
        )
    }

    func request(
        _ action: RemoteDockerMutationAction
    ) throws -> RemoteDockerMutationRequest {
        try RemoteDockerMutationRequest(
            host: host,
            action: action,
            capabilityVersion: capability,
            baselineSampledAt: sampledAt,
            timeoutSeconds: 30
        )
    }
}

private actor RecordingRemoteCommandExecutor: RemoteCommandExecuting {
    private var request: RemoteCommandExecutionRequest?
    private var result: RemoteCommandResult?
    private var error: CapsuleError?

    func setResult(_ result: RemoteCommandResult) {
        self.result = result
        error = nil
    }

    func setError(_ error: CapsuleError) {
        self.error = error
        result = nil
    }

    func lastRequest() -> RemoteCommandExecutionRequest? { request }

    func execute(
        request: RemoteCommandExecutionRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteCommandResult {
        self.request = request
        if let error { throw error }
        guard let result else { throw CapsuleError.connectionFailed(.transport) }
        return RemoteCommandResult(
            requestID: request.id,
            standardOutput: result.standardOutput,
            standardError: result.standardError,
            exitStatus: result.exitStatus,
            durationMilliseconds: result.durationMilliseconds
        )
    }

    func cancel(requestID: UUID) async {}
    func cancelAll() async {}

    func activity() async -> RemoteCommandActivity {
        RemoteCommandActivity(
            activeOperations: 0,
            transportChannels: 0,
            sessionChannels: 0,
            peakOperations: request == nil ? 0 : 1
        )
    }
}

private actor CancellationRemoteCommandExecutor: RemoteCommandExecuting {
    func execute(
        request: RemoteCommandExecutionRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteCommandResult {
        throw CancellationError()
    }

    func cancel(requestID: UUID) async {}
    func cancelAll() async {}

    func activity() async -> RemoteCommandActivity {
        RemoteCommandActivity(
            activeOperations: 0,
            transportChannels: 0,
            sessionChannels: 0,
            peakOperations: 1
        )
    }
}
