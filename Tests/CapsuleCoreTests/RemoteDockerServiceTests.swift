import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerServiceTests: XCTestCase {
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
