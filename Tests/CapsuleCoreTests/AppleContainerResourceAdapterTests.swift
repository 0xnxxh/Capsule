import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerResourceAdapterTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")
    private let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000602")!

    func testRendererUsesExactOfficialResourceReadArgv() throws {
        let adapter = AppleContainerResourceAdapter()
        let binding = try makeBinding()
        let container = try LocalContainerIdentity(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            id: LocalContainerResourceID("capsule-g6-one")
        )
        let image = try LocalImageIdentity(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            reference: LocalImageReference("capsule-g6/image:one"),
            digest: "sha256:abc"
        )

        XCTAssertEqual(
            try adapter.render(request(.listContainers, binding: binding)).arguments,
            ["list", "--all", "--format", "json"]
        )
        XCTAssertEqual(
            try adapter.render(request(.inspectContainer(container), binding: binding)).arguments,
            ["inspect", "capsule-g6-one"]
        )
        XCTAssertEqual(
            try adapter.render(request(.listImages, binding: binding)).arguments,
            ["image", "list", "--format", "json", "--verbose"]
        )
        XCTAssertEqual(
            try adapter.render(request(.inspectImage(image), binding: binding)).arguments,
            ["image", "inspect", "capsule-g6/image:one"]
        )
    }

    func testParserReturnsEmptySuccessAndIgnoresUnknownFields() throws {
        let adapter = AppleContainerResourceAdapter()
        let binding = try makeBinding()
        let emptyRequest = request(.listContainers, binding: binding)
        let empty = try adapter.parse(result("[]"), for: emptyRequest)
        guard case .containers(let emptySnapshot) = empty else {
            return XCTFail("Expected container snapshot")
        }
        XCTAssertTrue(emptySnapshot.isEmptySuccess)

        let output = #"[{"id":"capsule-g6-one","configuration":{"id":"capsule-g6-one","image":{"reference":"docker.io/library/alpine:latest"},"labels":{"owner":"capsule"},"mounts":[{}],"networks":[{}],"creationDate":0,"future":{"value":1}},"status":{"state":"running","networks":[{}],"startedDate":null},"unknown":"kept-upstream"}]"#
        let parsed = try adapter.parse(result(output), for: emptyRequest)
        guard case .containers(let snapshot) = parsed else {
            return XCTFail("Expected container snapshot")
        }
        XCTAssertEqual(snapshot.values.first?.id.rawValue, "capsule-g6-one")
        XCTAssertEqual(snapshot.values.first?.imageReference, "docker.io/library/alpine:latest")
        XCTAssertEqual(snapshot.values.first?.state, .running)
        XCTAssertEqual(snapshot.values.first?.mountCount, 1)
        XCTAssertEqual(snapshot.values.first?.networkCount, 1)
        XCTAssertTrue(snapshot.issues.isEmpty)
    }

    func testParserKeepsValidItemsWhenOneItemIsMalformed() throws {
        let adapter = AppleContainerResourceAdapter()
        let binding = try makeBinding()
        let containerOutput = #"[{"id":"capsule-g6-one","configuration":{"id":"capsule-g6-one","image":{"reference":"alpine:latest"}},"status":{"state":"stopped","networks":[]}},{"configuration":{"id":""},"status":{"state":"running","networks":[]}}]"#
        let containers = try adapter.parse(
            result(containerOutput),
            for: request(.listContainers, binding: binding)
        )
        guard case .containers(let containerSnapshot) = containers else {
            return XCTFail("Expected containers")
        }
        XCTAssertEqual(containerSnapshot.values.count, 1)
        XCTAssertEqual(containerSnapshot.issues, [.item(index: 1, reason: .missingIdentity)])
        XCTAssertEqual(containerSnapshot.availability, .partial)

        let imageOutput = #"[{"configuration":{"name":"capsule-g6/image:one","descriptor":{"digest":"sha256:abc"}},"variants":[{"platform":{"os":"linux","architecture":"arm64"},"digest":"sha256:def","size":42}]},{"configuration":{"name":"bad","descriptor":{}},"variants":[]}]"#
        let images = try adapter.parse(
            result(
                imageOutput,
                arguments: ["image", "list", "--format", "json", "--verbose"]
            ),
            for: request(.listImages, binding: binding)
        )
        guard case .images(let imageSnapshot) = images else {
            return XCTFail("Expected images")
        }
        XCTAssertEqual(imageSnapshot.values.first?.reference.rawValue, "capsule-g6/image:one")
        XCTAssertEqual(imageSnapshot.values.first?.digest, "sha256:abc")
        XCTAssertEqual(imageSnapshot.values.first?.variants.first?.sizeBytes, 42)
        XCTAssertEqual(imageSnapshot.issues, [.item(index: 1, reason: .missingDigest)])
    }

    func testParserRejectsMalformedTopLevelAndRequestMismatch() throws {
        let adapter = AppleContainerResourceAdapter()
        let binding = try makeBinding()
        let request = request(.listImages, binding: binding)

        XCTAssertThrowsError(
            try adapter.parse(
                result(
                    "not-json",
                    arguments: ["image", "list", "--format", "json", "--verbose"]
                ),
                for: request
            )
        ) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .parserFailure(.imageList))
        }

        let mismatched = LocalProcessResult(
            requestID: UUID(),
            executableURL: binaryURL,
            arguments: ["image", "list", "--format", "json", "--verbose"],
            standardOutput: "[]",
            standardError: "",
            terminationReason: .exit,
            terminationStatus: 0,
            durationMilliseconds: 1
        )
        XCTAssertThrowsError(try adapter.parse(mismatched, for: request)) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }

        let wrongArguments = LocalProcessResult(
            requestID: request.id,
            executableURL: binaryURL,
            arguments: ["registry", "list"],
            standardOutput: "[]",
            standardError: "",
            terminationReason: .exit,
            terminationStatus: 0,
            durationMilliseconds: 1
        )
        XCTAssertThrowsError(try adapter.parse(wrongArguments, for: request)) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }
    }

    func testServiceUsesTypedResourceAdapterAndMapsLocalProcessFailure() async throws {
        let binding = try makeBinding()
        let request = request(.listContainers, binding: binding)
        let runner = ResourceRecordingProcessRunner(
            result: LocalProcessResult(
                requestID: request.id,
                executableURL: binaryURL,
                arguments: [],
                standardOutput: "[]",
                standardError: "",
                terminationReason: .exit,
                terminationStatus: 0,
                durationMilliseconds: 1
            )
        )
        let service = AppleContainerService(runner: runner)

        let payload = try await service.execute(request)

        guard case .containers(let snapshot) = payload else {
            return XCTFail("Expected containers")
        }
        XCTAssertTrue(snapshot.isEmptySuccess)
        let recorded = await runner.lastRequest()
        XCTAssertEqual(recorded?.arguments, ["list", "--all", "--format", "json"])

        await runner.setFailure(.timedOut)
        do {
            _ = try await service.execute(request)
            XCTFail("Expected mapped process failure")
        } catch {
            XCTAssertEqual(
                error as? AppleContainerFailure,
                .localProcess(.timedOut)
            )
        }
    }

    private func request(
        _ operation: AppleContainerResourceReadOperation,
        binding: AppleContainerRuntimeBinding
    ) -> AppleContainerResourceReadRequest {
        try! AppleContainerResourceReadRequest(
            id: requestID,
            executableURL: binaryURL,
            binding: binding,
            operation: operation,
            sampledAt: Date(timeIntervalSince1970: 200),
            timeoutSeconds: 10
        )
    }

    private func result(
        _ output: String,
        arguments: [String] = ["list", "--all", "--format", "json"],
        error: String = "",
        status: Int32 = 0
    ) -> LocalProcessResult {
        LocalProcessResult(
            requestID: requestID,
            executableURL: binaryURL,
            arguments: arguments,
            standardOutput: output,
            standardError: error,
            terminationReason: .exit,
            terminationStatus: status,
            durationMilliseconds: 1
        )
    }

    private func makeBinding() throws -> AppleContainerRuntimeBinding {
        let info = AppleContainerVersionInfo(
            version: try AppleContainerVersion.parse("1.1.0"),
            buildType: "release",
            commit: "5973b9c"
        )
        return AppleContainerRuntimeBinding(
            host: AppleContainerHostPlatform(
                operatingSystemVersion: OperatingSystemVersion(
                    majorVersion: 27,
                    minorVersion: 0,
                    patchVersion: 0
                ),
                buildVersion: "fixture",
                architecture: "arm64"
            ),
            binary: AppleContainerBinaryIdentity(
                executableURL: binaryURL,
                fileSystemIdentifier: "1:2",
                sizeBytes: 100,
                modificationDate: Date(timeIntervalSince1970: 10)
            ),
            surface: try AppleContainerCLISurface.proven(version: info),
            service: AppleContainerServiceInfo(
                state: .running,
                apiServerVersion: "1.1.0",
                buildType: "release",
                commit: "server"
            )
        )
    }
}

private actor ResourceRecordingProcessRunner: LocalProcessRunning {
    private var result: LocalProcessResult
    private var failure: LocalProcessFailure?
    private var recordedRequest: LocalProcessRequest?

    init(result: LocalProcessResult) {
        self.result = result
    }

    func execute(_ request: LocalProcessRequest) async throws -> LocalProcessResult {
        recordedRequest = request
        if let failure { throw failure }
        return LocalProcessResult(
            requestID: request.id,
            executableURL: request.executableURL,
            arguments: request.arguments,
            standardOutput: result.standardOutput,
            standardError: result.standardError,
            terminationReason: result.terminationReason,
            terminationStatus: result.terminationStatus,
            durationMilliseconds: result.durationMilliseconds
        )
    }

    func cancel(requestID: UUID) async {}
    func cancelAll() async {}

    func lastRequest() -> LocalProcessRequest? { recordedRequest }
    func setFailure(_ failure: LocalProcessFailure?) { self.failure = failure }
}
