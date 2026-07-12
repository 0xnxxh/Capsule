import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerImageReferenceResolverTests: XCTestCase {
    func testTagTargetUsesBoundDefaultRegistryNormalization() async throws {
        let resolver = SystemLocalRuntimeImageReferenceResolver(
            runner: ImageReferenceResolverRunner(
                output: #"{"registry":{"domain":"docker.io"}}"#
            )
        )

        let resolved = try await resolver.resolveTagTarget(
            LocalImageReference("capsule-g6/image:tagged"),
            binding: try imageReferenceBinding(),
            timeoutSeconds: 30
        )

        XCTAssertEqual(
            resolved.rawValue,
            "docker.io/capsule-g6/image:tagged"
        )
    }

    func testExplicitRegistryAndImplicitLatestRemainTyped() async throws {
        let resolver = SystemLocalRuntimeImageReferenceResolver(
            runner: ImageReferenceResolverRunner(
                output: #"{"registry":{"domain":"registry-1.docker.io"}}"#
            )
        )
        let binding = try imageReferenceBinding()

        let explicit = try await resolver.resolveTagTarget(
            LocalImageReference("capsule-g6-run.localhost:5000/repo/image:one"),
            binding: binding,
            timeoutSeconds: 30
        )
        let library = try await resolver.resolveTagTarget(
            LocalImageReference("alpine"),
            binding: binding,
            timeoutSeconds: 30
        )

        XCTAssertEqual(
            explicit.rawValue,
            "capsule-g6-run.localhost:5000/repo/image:one"
        )
        XCTAssertEqual(library.rawValue, "registry-1.docker.io/library/alpine:latest")
    }
}

private actor ImageReferenceResolverRunner: LocalProcessRunning {
    let output: String

    init(output: String) { self.output = output }

    func execute(_ request: LocalProcessRequest) async throws -> LocalProcessResult {
        XCTAssertEqual(
            request.arguments,
            ["system", "property", "list", "--format", "json"]
        )
        return LocalProcessResult(
            requestID: request.id,
            executableURL: request.executableURL,
            arguments: request.arguments,
            standardOutput: output,
            standardError: "",
            terminationReason: .exit,
            terminationStatus: 0,
            durationMilliseconds: 1
        )
    }

    func cancel(requestID: UUID) async {}
    func cancelAll() async {}
}

private func imageReferenceBinding() throws -> AppleContainerRuntimeBinding {
    let version = AppleContainerVersionInfo(
        version: try AppleContainerVersion.parse("1.1.0"),
        buildType: "release",
        commit: "fixture"
    )
    return AppleContainerRuntimeBinding(
        host: .init(
            operatingSystemVersion: .init(
                majorVersion: 27,
                minorVersion: 0,
                patchVersion: 0
            ),
            buildVersion: "fixture",
            architecture: "arm64"
        ),
        binary: .init(
            executableURL: URL(fileURLWithPath: "/tmp/container"),
            fileSystemIdentifier: "1:2",
            sizeBytes: 1,
            modificationDate: Date(timeIntervalSince1970: 1)
        ),
        surface: try .proven(version: version),
        service: .init(
            state: .running,
            apiServerVersion: "1.1.0",
            buildType: "release",
            commit: "fixture"
        )
    )
}
