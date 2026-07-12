import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerSystemActionTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")

    func testSystemArgvDisablesKernelInstallAndHidesPrefixOverrides() throws {
        let stopped = try makeBinding(service: .unregistered)
        let running = try makeBinding(service: .running)
        let adapter = AppleContainerSystemActionAdapter()
        let start = try LocalRuntimeSystemActionRequest(
            executableURL: binaryURL,
            binding: stopped,
            action: .start(timeoutSeconds: 45, roots: .production),
            timeoutSeconds: 60
        )
        let stop = try LocalRuntimeSystemActionRequest(
            executableURL: binaryURL,
            binding: running,
            action: .stop,
            timeoutSeconds: 60
        )

        XCTAssertEqual(
            try adapter.render(start).arguments,
            ["system", "start", "--disable-kernel-install", "--timeout", "45"]
        )
        XCTAssertEqual(try adapter.render(stop).arguments, ["system", "stop"])
        XCTAssertFalse(try adapter.render(stop).arguments.contains("--prefix"))
    }

    func testFixtureRootsRequireExplicitControlledConfiguration() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-g6-run-123")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        XCTAssertThrowsError(
            try LocalRuntimeSystemRoots.controlledFixture(
                appRoot: root,
                logRoot: nil,
                runID: "not-authorized"
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .fixtureNotAuthorized)
        }

        let roots = try LocalRuntimeSystemRoots.controlledFixture(
            appRoot: root.appendingPathComponent("app"),
            installRoot: root.appendingPathComponent("install"),
            logRoot: root.appendingPathComponent("logs"),
            runID: "capsule-g6-run-123"
        )
        let binding = try makeBinding(service: .unregistered)
        let request = try LocalRuntimeSystemActionRequest(
            executableURL: binaryURL,
            binding: binding,
            action: .start(timeoutSeconds: 30, roots: roots),
            timeoutSeconds: 60
        )

        XCTAssertEqual(
            try AppleContainerSystemActionAdapter().render(request).arguments,
            [
                "system", "start", "--disable-kernel-install", "--timeout", "30",
                "--app-root", roots.appRoot!.path,
                "--install-root", roots.installRoot!.path,
                "--log-root", roots.logRoot!.path
            ]
        )

        XCTAssertThrowsError(
            try LocalRuntimeSystemRoots.controlledFixture(
                appRoot: URL(fileURLWithPath: "/usr/local"),
                logRoot: nil,
                runID: "capsule-g6-run-123"
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .fixtureNotAuthorized)
        }
    }

    func testGateSevenRunIDCanOwnControlledFixtureRoots() throws {
        let runID = "capsule-g7-run-123"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(runID)
        let roots = try LocalRuntimeSystemRoots.controlledFixture(
            appRoot: root.appendingPathComponent("app-root"),
            logRoot: root.appendingPathComponent("logs"),
            runID: runID
        )
        XCTAssertEqual(roots.fixtureRunID, runID)
    }

    func testSystemRequestBindsRequiredServiceState() throws {
        let running = try makeBinding(service: .running)
        XCTAssertThrowsError(
            try LocalRuntimeSystemActionRequest(
                executableURL: binaryURL,
                binding: running,
                action: .start(timeoutSeconds: 30, roots: .production),
                timeoutSeconds: 60
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .serviceUnavailable)
        }

        let stopped = try makeBinding(service: .stopped)
        XCTAssertThrowsError(
            try LocalRuntimeSystemActionRequest(
                executableURL: binaryURL,
                binding: stopped,
                action: .stop,
                timeoutSeconds: 60
            )
        ) { error in
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .serviceUnavailable)
        }
    }

    func testStartReadinessRequiresExactCLIDependencyAndSnapshot() throws {
        let outerRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-g6-readiness-\(UUID().uuidString)")
        let root = outerRoot
            .appendingPathComponent("capsule-g6-run-123")
        defer { try? FileManager.default.removeItem(at: outerRoot) }
        let manifest = String(repeating: "a", count: 64)
        let index = String(repeating: "b", count: 64)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("content/blobs/sha256"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("snapshots/\(manifest)"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("kernels"),
            withIntermediateDirectories: true
        )
        let state = [
            "ghcr.io/apple/containerization/vminit:0.35.0": [
                "digest": "sha256:\(index)",
                "size": 1,
                "mediaType": "application/vnd.oci.image.index.v1+json"
            ] as [String: Any]
        ]
        let indexJSON: [String: Any] = [
            "manifests": [[
                "digest": "sha256:\(manifest)",
                "platform": ["os": "linux", "architecture": "arm64"]
            ]]
        ]
        try JSONSerialization.data(withJSONObject: state).write(
            to: root.appendingPathComponent("state.json")
        )
        try JSONSerialization.data(withJSONObject: indexJSON).write(
            to: root.appendingPathComponent("content/blobs/sha256/\(index)")
        )
        try Data("snapshot".utf8).write(
            to: root.appendingPathComponent("snapshots/\(manifest)/snapshot")
        )
        try Data("{}".utf8).write(
            to: root.appendingPathComponent("snapshots/\(manifest)/snapshot-info")
        )
        try Data("kernel".utf8).write(
            to: root.appendingPathComponent("kernels/default.kernel-arm64")
        )
        let roots = try LocalRuntimeSystemRoots.controlledFixture(
            appRoot: root,
            installRoot: root.appendingPathComponent("install"),
            logRoot: nil,
            runID: "capsule-g6-run-123"
        )
        let provider = SystemLocalRuntimeStartReadinessProvider(
            applicationSupportRoot: root
        )

        let readiness = try provider.capture(
            binding: makeBinding(service: .unregistered),
            roots: roots
        )

        XCTAssertEqual(
            readiness.initImageReference.rawValue,
            "ghcr.io/apple/containerization/vminit:0.35.0"
        )
        XCTAssertEqual(readiness.manifestDigest, "sha256:\(manifest)")
        XCTAssertEqual(
            try provider.capture(
                binding: makeBinding(service: .unregistered),
                roots: .production
            ),
            readiness
        )

        try FileManager.default.removeItem(at: readiness.snapshotInfoURL)
        XCTAssertThrowsError(
            try provider.capture(
                binding: makeBinding(service: .unregistered),
                roots: roots
            )
        ) { error in
            XCTAssertEqual(
                error as? LocalRuntimeActionFailure,
                .serviceStartReadinessUnavailable
            )
        }
    }

    private func makeBinding(
        service: AppleContainerServiceStateValue
    ) throws -> AppleContainerRuntimeBinding {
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
                state: service,
                apiServerVersion: service == .running ? "1.1.0" : nil,
                buildType: service == .running ? "release" : nil,
                commit: service == .running ? "server" : nil
            )
        )
    }
}
