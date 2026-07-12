import Crypto
import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerImageBuildReadinessTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")
    private var temporaryURLs: [URL] = []

    override func tearDown() {
        for url in temporaryURLs { try? FileManager.default.removeItem(at: url) }
        temporaryURLs = []
        super.tearDown()
    }

    func testReadinessBindsConfiguredBuilderAndEveryLocalBaseImage() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeStoredImage(
            root: root,
            reference: "ghcr.io/apple/container-builder-shim/builder:0.12.0",
            seed: "builder"
        )
        try makeStoredImage(
            root: root,
            reference: "docker.io/library/alpine:3.22",
            seed: "base"
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("kernels"),
            withIntermediateDirectories: true
        )
        try Data("kernel".utf8).write(
            to: root.appendingPathComponent("kernels/default.kernel-arm64")
        )
        let provider = SystemLocalRuntimeImageBuildReadinessProvider(
            runner: BuildReadinessRunner(
                output: #"{"build":{"image":"ghcr.io/apple/container-builder-shim/builder:0.12.0"}}"#
            )
        )

        let readiness = try await provider.capture(
            binding: try binding(appRoot: root),
            context: try context(base: "alpine:3.22"),
            platform: try LocalImagePlatform("linux/arm64"),
            timeoutSeconds: 30
        )

        XCTAssertEqual(
            readiness.builder.storedReference.rawValue,
            "ghcr.io/apple/container-builder-shim/builder:0.12.0"
        )
        XCTAssertEqual(
            readiness.baseImages.map(\.storedReference.rawValue),
            ["docker.io/library/alpine:3.22"]
        )
        XCTAssertTrue(readiness.defaultKernelURL.path.hasSuffix("default.kernel-arm64"))
    }

    func testMissingBaseImageFailsClosedBeforeBuild() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try makeStoredImage(
            root: root,
            reference: "ghcr.io/apple/container-builder-shim/builder:0.12.0",
            seed: "builder"
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("kernels"),
            withIntermediateDirectories: true
        )
        try Data("kernel".utf8).write(
            to: root.appendingPathComponent("kernels/default.kernel-arm64")
        )
        let provider = SystemLocalRuntimeImageBuildReadinessProvider(
            runner: BuildReadinessRunner(
                output: #"{"build":{"image":"ghcr.io/apple/container-builder-shim/builder:0.12.0"}}"#
            )
        )

        do {
            _ = try await provider.capture(
                binding: try binding(appRoot: root),
                context: try context(base: "alpine:3.22"),
                platform: nil,
                timeoutSeconds: 30
            )
            XCTFail("Expected fail-closed readiness")
        } catch {
            XCTAssertEqual(
                error as? LocalRuntimeActionFailure,
                .buildReadinessUnavailable
            )
        }
    }

    private func context(base: String) throws -> LocalImageBuildContext {
        let root = try temporaryDirectory()
        let dockerfile = root.appendingPathComponent("Containerfile")
        try Data("FROM \(base)\n".utf8).write(to: dockerfile)
        return try LocalImageBuildContext(
            contextURL: root,
            dockerfileURL: dockerfile,
            maximumBytes: 1_024
        )
    }

    private func makeStoredImage(
        root: URL,
        reference: String,
        seed: String
    ) throws {
        let blobs = root.appendingPathComponent("content/blobs/sha256")
        try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
        let config = Data("{\"seed\":\"\(seed)\"}".utf8)
        let layer = Data("layer-\(seed)".utf8)
        let configDigest = digest(config)
        let layerDigest = digest(layer)
        let manifest = try JSONSerialization.data(withJSONObject: [
            "config": ["digest": configDigest, "size": config.count],
            "layers": [["digest": layerDigest, "size": layer.count]]
        ])
        let manifestDigest = digest(manifest)
        let index = try JSONSerialization.data(withJSONObject: [
            "manifests": [[
                "digest": manifestDigest,
                "size": manifest.count,
                "platform": ["os": "linux", "architecture": "arm64"]
            ]]
        ])
        let indexDigest = digest(index)
        for (value, data) in [
            (configDigest, config),
            (layerDigest, layer),
            (manifestDigest, manifest),
            (indexDigest, index)
        ] {
            try data.write(to: blobs.appendingPathComponent(String(value.dropFirst(7))))
        }
        let stateURL = root.appendingPathComponent("state.json")
        var state = ((try? Data(contentsOf: stateURL)).flatMap {
            try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
        }) ?? [:]
        state[reference] = [
            "digest": indexDigest,
            "size": index.count,
            "mediaType": "application/vnd.oci.image.index.v1+json"
        ]
        try JSONSerialization.data(withJSONObject: state).write(to: stateURL)
    }

    private func digest(_ data: Data) -> String {
        "sha256:" + SHA256.hash(data: data).map {
            String(format: "%02x", $0)
        }.joined()
    }

    private func binding(appRoot: URL) throws -> AppleContainerRuntimeBinding {
        AppleContainerRuntimeBinding(
            host: .init(
                operatingSystemVersion: .init(majorVersion: 27, minorVersion: 0, patchVersion: 0),
                buildVersion: "fixture",
                architecture: "arm64"
            ),
            binary: .init(
                executableURL: binaryURL,
                fileSystemIdentifier: "1:2",
                sizeBytes: 100,
                modificationDate: Date(timeIntervalSince1970: 10)
            ),
            surface: try .proven(
                version: .init(
                    version: AppleContainerVersion.parse("1.1.0"),
                    buildType: "release",
                    commit: "5973b9c"
                )
            ),
            service: .init(
                state: .running,
                apiServerVersion: "1.1.0",
                buildType: "release",
                commit: "server",
                appRoot: appRoot,
                installRoot: URL(fileURLWithPath: "/tmp/install")
            )
        )
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-g6-build-ready-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        temporaryURLs.append(url)
        return url
    }
}

private actor BuildReadinessRunner: LocalProcessRunning {
    let output: String
    init(output: String) { self.output = output }

    func execute(_ request: LocalProcessRequest) async throws -> LocalProcessResult {
        LocalProcessResult(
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
