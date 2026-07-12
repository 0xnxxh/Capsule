import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerImageActionTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")
    private var temporaryURLs: [URL] = []

    override func tearDown() {
        for url in temporaryURLs { try? FileManager.default.removeItem(at: url) }
        temporaryURLs = []
        super.tearDown()
    }

    func testExactImageArgvAndTopLevelBuild() throws {
        let binding = try makeBinding()
        let image = try makeImage(binding: binding)
        let loopbackImage = try LocalImageIdentity(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            reference: LocalImageReference("capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"),
            digest: "sha256:abc"
        )
        let registry = try LocalRuntimeRegistryAuthorization.controlledAnonymousLoopback(
            host: "capsule-g6-run-123.localhost",
            port: 55000,
            runID: "capsule-g6-run-123"
        )
        let context = try buildContext()
        let adapter = AppleContainerImageActionAdapter()
        let pull = try request(
            .pull(
                reference: LocalImageReference("capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"),
                platform: LocalImagePlatform("linux/arm64"),
                registry: registry
            ),
            binding: binding
        )
        let build = try request(
            .build(
                context: context,
                tag: LocalImageReference("capsule-g6/image:built"),
                platform: LocalImagePlatform("linux/arm64"),
                noCache: true
            ),
            binding: binding
        )

        XCTAssertEqual(
            try adapter.renderStreaming(pull).arguments,
            [
                "image", "pull", "--scheme", "http", "--progress", "plain",
                "--platform", "linux/arm64",
                "capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"
            ]
        )
        XCTAssertEqual(
            try adapter.renderStreaming(build).arguments,
            [
                "build", "--file", context.dockerfileURL.path,
                "--tag", "capsule-g6/image:built", "--platform", "linux/arm64",
                "--progress", "plain", "--no-cache", context.contextURL.path
            ]
        )
        XCTAssertEqual(
            try adapter.renderOneShot(
                request(
                    .tag(image, target: LocalImageReference("capsule-g6/image:tagged")),
                    binding: binding
                )
            ).arguments,
            ["image", "tag", "capsule-g6/image:one", "capsule-g6/image:tagged"]
        )
        XCTAssertEqual(
            try adapter.renderStreaming(
                request(.push(loopbackImage, registry: registry), binding: binding)
            ).arguments,
            [
                "image", "push", "--scheme", "http", "--progress", "plain",
                "capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"
            ]
        )
        XCTAssertEqual(
            try adapter.renderOneShot(
                request(.delete(image, force: true), binding: binding)
            ).arguments,
            ["image", "delete", "--force", "capsule-g6/image:one"]
        )
        XCTAssertEqual(
            try adapter.renderOneShot(
                request(.prune(allUnused: true), binding: binding)
            ).arguments,
            ["image", "prune", "--all"]
        )
    }

    func testRegistryPolicyBlocksProductionAuthenticatedAndUnclassifiedTargets() throws {
        XCTAssertThrowsError(
            try LocalRuntimeRegistryAuthorization.controlledAnonymousLoopback(
                host: "registry.example.com",
                port: 443,
                runID: "capsule-g6-run-123"
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .registryNotAuthorized)
        }
        XCTAssertThrowsError(
            try LocalRuntimeRegistryAuthorization.controlledAnonymousLoopback(
                host: "capsule-g6-run-123.localhost",
                port: 55000,
                runID: "bad\nrun"
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .registryNotAuthorized)
        }

        let binding = try makeBinding()
        XCTAssertThrowsError(
            try LocalRuntimeImageActionRequest(
                executableURL: binaryURL,
                binding: binding,
                action: .pull(
                    reference: LocalImageReference("ghcr.io/private/image:latest"),
                    platform: nil,
                    registry: .blocked
                ),
                baselineSampledAt: Date(timeIntervalSince1970: 100),
                timeoutSeconds: 30
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .registryNotAuthorized)
        }
    }

    func testAuthenticatedLoopbackBindsCredentialIdentityAndReference() throws {
        let binding = try makeBinding()
        let identity = try LocalRegistryIdentity(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 10),
            endpoint: LocalRegistryEndpoint("capsule-g7-run.localhost:5000"),
            account: LocalRegistryAccount("capsule-user"),
            modifiedAt: Date(timeIntervalSince1970: 20)
        )
        let authorization = try LocalRuntimeRegistryAuthorization
            .controlledAuthenticatedLoopback(
                identity: identity,
                runID: "capsule-g7-run"
            )
        XCTAssertNoThrow(
            try authorization.validate(
                reference: LocalImageReference(
                    "capsule-g7-run.localhost:5000/capsule-g7-run/image:one"
                )
            )
        )
        XCTAssertThrowsError(
            try authorization.validate(
                reference: LocalImageReference("registry.example/image:one")
            )
        )
        XCTAssertThrowsError(
            try authorization.validate(
                reference: LocalImageReference(
                    "capsule-g7-run.localhost:5000/capsule-g7-run-escape/image:one"
                )
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .registryNotAuthorized)
        }
    }

    func testBuildContextRejectsEscapeSymlinkSecretAndOversize() throws {
        let root = try temporaryDirectory("build-guards")
        defer { try? FileManager.default.removeItem(at: root) }
        let context = root.appendingPathComponent("context")
        try FileManager.default.createDirectory(at: context, withIntermediateDirectories: true)
        let dockerfile = context.appendingPathComponent("Containerfile")
        try Data("FROM scratch\n".utf8).write(to: dockerfile)
        XCTAssertNoThrow(
            try LocalImageBuildContext(
                contextURL: context,
                dockerfileURL: dockerfile,
                maximumBytes: 1_024
            )
        )

        let outside = root.appendingPathComponent("outside")
        try Data("secret".utf8).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: context.appendingPathComponent("escape"),
            withDestinationURL: outside
        )
        XCTAssertThrowsError(
            try LocalImageBuildContext(
                contextURL: context,
                dockerfileURL: dockerfile,
                maximumBytes: 1_024
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .unsafeBuildContext)
        }
        try FileManager.default.removeItem(at: context.appendingPathComponent("escape"))

        try Data("token".utf8).write(to: context.appendingPathComponent(".env"))
        XCTAssertThrowsError(
            try LocalImageBuildContext(
                contextURL: context,
                dockerfileURL: dockerfile,
                maximumBytes: 1_024
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .unsafeBuildContext)
        }
        try FileManager.default.removeItem(at: context.appendingPathComponent(".env"))

        try Data(repeating: 0x41, count: 2_048).write(
            to: context.appendingPathComponent("large.bin")
        )
        XCTAssertThrowsError(
            try LocalImageBuildContext(
                contextURL: context,
                dockerfileURL: dockerfile,
                maximumBytes: 1_024
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .unsafeBuildContext)
        }
    }

    func testBuildContextIdentityChangesWhenFileContentDrifts() throws {
        let root = try temporaryDirectory("build-drift")
        defer { try? FileManager.default.removeItem(at: root) }
        let dockerfile = root.appendingPathComponent("Containerfile")
        try Data("FROM scratch\n".utf8).write(to: dockerfile)
        let source = root.appendingPathComponent("payload.txt")
        try Data("one".utf8).write(to: source)
        let first = try LocalImageBuildContext(
            contextURL: root,
            dockerfileURL: dockerfile,
            maximumBytes: 1_024
        )

        try Data("two".utf8).write(to: source)
        let second = try LocalImageBuildContext(
            contextURL: root,
            dockerfileURL: dockerfile,
            maximumBytes: 1_024
        )

        XCTAssertNotEqual(first.identity, second.identity)
    }

    func testBuildContextBindsStaticBaseImagesAndRejectsDynamicSources() throws {
        let root = try temporaryDirectory("build-base-images")
        defer { try? FileManager.default.removeItem(at: root) }
        let dockerfile = root.appendingPathComponent("Containerfile")
        try Data(
            """
            FROM --platform=linux/arm64 alpine:3.22 AS base
            FROM base AS next
            FROM scratch
            """.utf8
        ).write(to: dockerfile)

        let context = try LocalImageBuildContext(
            contextURL: root,
            dockerfileURL: dockerfile,
            maximumBytes: 1_024
        )
        XCTAssertEqual(context.baseImages.count, 1)
        XCTAssertEqual(context.baseImages.first?.reference.rawValue, "alpine:3.22")
        XCTAssertEqual(context.baseImages.first?.platform?.rawValue, "linux/arm64")

        try Data("ARG BASE\nFROM $BASE\n".utf8).write(to: dockerfile)
        XCTAssertThrowsError(
            try LocalImageBuildContext(
                contextURL: root,
                dockerfileURL: dockerfile,
                maximumBytes: 1_024
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .unsafeBuildContext)
        }

        try Data("# syntax=docker/dockerfile:1\nFROM scratch\n".utf8).write(to: dockerfile)
        XCTAssertThrowsError(
            try LocalImageBuildContext(
                contextURL: root,
                dockerfileURL: dockerfile,
                maximumBytes: 1_024
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .unsafeBuildContext)
        }
    }

    private func request(
        _ action: LocalRuntimeImageAction,
        binding: AppleContainerRuntimeBinding
    ) throws -> LocalRuntimeImageActionRequest {
        try LocalRuntimeImageActionRequest(
            executableURL: binaryURL,
            binding: binding,
            action: action,
            baselineSampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 30
        )
    }

    private func buildContext() throws -> LocalImageBuildContext {
        let root = try temporaryDirectory("build-render")
        let dockerfile = root.appendingPathComponent("Containerfile")
        try Data("FROM scratch\n".utf8).write(to: dockerfile)
        return try LocalImageBuildContext(
            contextURL: root,
            dockerfileURL: dockerfile,
            maximumBytes: 1_024
        )
    }

    private func temporaryDirectory(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-g6-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        temporaryURLs.append(root)
        return root
    }

    private func makeImage(
        binding: AppleContainerRuntimeBinding
    ) throws -> LocalImageIdentity {
        try LocalImageIdentity(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            reference: LocalImageReference("capsule-g6/image:one"),
            digest: "sha256:abc"
        )
    }

    private func makeBinding() throws -> AppleContainerRuntimeBinding {
        AppleContainerRuntimeBinding(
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
            surface: try AppleContainerCLISurface.proven(
                version: AppleContainerVersionInfo(
                    version: AppleContainerVersion.parse("1.1.0"),
                    buildType: "release",
                    commit: "5973b9c"
                )
            ),
            service: AppleContainerServiceInfo(
                state: .running,
                apiServerVersion: "1.1.0",
                buildType: "release",
                commit: "server"
            )
        )
    }
}
