import Crypto
import Foundation
import XCTest
@testable import CapsuleCore

actor AppleRuntimeFixtureEnvironment: RuntimeUpdateEnvironmentProviding {
    private let paths: AppleRuntimeFixturePaths
    private let coordinator: AppleContainerCoordinator
    private let downloader: AppleRuntimeArtifactDownloader
    private let identityProvider = RuntimeUpdateToolIdentityProvider()
    private var signatureValid = true
    private var handoffBehavior: AppleRuntimeFixtureHandoffBehavior = .verified
    private var downloadBehavior: AppleRuntimeFixtureDownloadBehavior = .normal

    init(paths: AppleRuntimeFixturePaths, coordinator: AppleContainerCoordinator) {
        self.paths = paths
        self.coordinator = coordinator
        downloader = AppleRuntimeArtifactDownloader(
            transport: AppleRuntimeFixtureArtifactTransport(packageURL: paths.packageURL),
            temporaryRootURL: paths.downloadsURL
        )
    }

    func captureEnvironment() async throws -> RuntimeUpdateEnvironmentEvidence {
        RuntimeUpdateEnvironmentEvidence(
            discovery: await coordinator.discover(),
            receipt: try readReceipt(),
            tools: try RuntimeUpdateToolset(
                packageVerifier: identityProvider.identity(for: paths.packageVerifierURL),
                installerPresenter: identityProvider.identity(for: paths.installerPresenterURL),
                installerApplication: identityProvider.identity(for: paths.installerApplicationURL)
            )
        )
    }

    func download(_ asset: AppleOfficialInstallerAsset) async throws -> RuntimeDownloadedArtifact {
        if downloadBehavior == .cancelled { throw RuntimeUpdateFailure.cancelled }
        let artifact = try await downloader.download(asset)
        if downloadBehavior == .mutateHelperAfterDownload {
            try Data("helper-drift".utf8).append(to: paths.packageVerifierURL)
        }
        return artifact
    }

    func verifyPackageSignature(at fileURL: URL) async throws -> Bool { signatureValid }

    func handoffToInstaller(
        artifactURL: URL,
        installerApplicationURL: URL
    ) async throws -> RuntimeInstallerHandoff {
        guard handoffBehavior != .reject else {
            throw RuntimeUpdateFailure.installerHandoffFailed
        }
        let record = [
            "artifact": artifactURL.lastPathComponent,
            "installer": installerApplicationURL.lastPathComponent
        ]
        try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
            .write(to: paths.presentationURL, options: .atomic)
        switch handoffBehavior {
        case .verified, .cancelVerification, .failVerification:
            try writeVersion("1.1.0")
            try writeReceipt("1.1.0")
        case .partialReceipt:
            try writeVersion("1.1.0")
        case .unchanged, .reject:
            break
        }
        return RuntimeInstallerHandoff(acceptedAt: Date())
    }

    func observePostUpdate(target: AppleContainerVersion) async throws -> RuntimePostUpdateObservation {
        if handoffBehavior == .cancelVerification { throw RuntimeUpdateFailure.cancelled }
        if handoffBehavior == .failVerification { throw RuntimeUpdateFailure.verificationFailed }
        let evidence = try await captureEnvironment()
        let smoke = RuntimePostUpdateSmoke.evaluate(
            discovery: evidence.discovery,
            target: target
        )
        return RuntimePostUpdateObservation(environment: evidence, cliSmokeSucceeded: smoke)
    }

    func cleanup(artifact: RuntimeDownloadedArtifact) async {
        await downloader.cleanup(artifact)
    }

    func setSignatureValid(_ value: Bool) { signatureValid = value }
    func setHandoffBehavior(_ value: AppleRuntimeFixtureHandoffBehavior) {
        handoffBehavior = value
    }
    func setDownloadBehavior(_ value: AppleRuntimeFixtureDownloadBehavior) {
        downloadBehavior = value
    }

    private func readReceipt() throws -> RuntimePackageReceipt? {
        guard FileManager.default.fileExists(atPath: paths.receiptURL.path) else { return nil }
        return try RuntimePackageReceiptParser.parse(
            Data(contentsOf: paths.receiptURL)
        )
    }

    private func writeVersion(_ value: String) throws {
        try AppleRuntimeControlledFixture.writeVersion(value, to: paths.versionURL)
    }

    private func writeReceipt(_ value: String) throws {
        try AppleRuntimeControlledFixture.writeReceipt(value, to: paths.receiptURL)
    }
}

struct AppleRuntimeControlledFixture {
    let paths: AppleRuntimeFixturePaths
    let hostProvider: AppleRuntimeMutableHostProvider
    let coordinator: AppleContainerCoordinator
    let environment: AppleRuntimeFixtureEnvironment
    let metadata: AppleOfficialReleaseClient

    static func make(
        configuration: AppleRuntimeIntegrationConfiguration,
        currentVersion: String? = "1.0.0",
        service: AppleContainerServiceStateValue = .stopped,
        runningCount: Int = 0
    ) async throws -> Self {
        let paths = AppleRuntimeFixturePaths(
            rootURL: configuration.baseRootURL.appendingPathComponent(UUID().uuidString)
        )
        try AppleRuntimeFixtureGuard.validate(paths: paths, baseRootURL: configuration.baseRootURL)
        try createDirectories(paths)
        try FileManager.default.copyItem(
            at: configuration.fixtureBinaryURL,
            to: paths.binaryURL
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: paths.binaryURL.path
        )
        try Data("fixture-pkgutil".utf8).write(to: paths.packageVerifierURL)
        try Data("fixture-open".utf8).write(to: paths.installerPresenterURL)
        try Data("controlled-apple-runtime-package".utf8).write(
            to: paths.packageURL,
            options: .atomic
        )
        try writeStatus(service, version: currentVersion, to: paths.statusURL)
        try writeContainers(runningCount, to: paths.containersURL)
        if let currentVersion {
            try writeVersion(currentVersion, to: paths.versionURL)
            try writeReceipt(currentVersion, to: paths.receiptURL)
        }
        try writeMetadata(target: "1.1.0", packageURL: paths.packageURL, to: paths.metadataURL)

        let hostProvider = AppleRuntimeMutableHostProvider()
        let coordinator = AppleContainerCoordinator(
            hostProvider: hostProvider,
            binaryLocator: AppleRuntimeFixtureBinaryLocator(binaryURL: paths.binaryURL),
            reader: AppleContainerService()
        )
        let environment = AppleRuntimeFixtureEnvironment(
            paths: paths,
            coordinator: coordinator
        )
        let metadata = AppleOfficialReleaseClient(
            transport: AppleRuntimeFixtureMetadataTransport(metadataURL: paths.metadataURL)
        )
        return Self(
            paths: paths,
            hostProvider: hostProvider,
            coordinator: coordinator,
            environment: environment,
            metadata: metadata
        )
    }

    func manager() -> AppleContainerVersionManager {
        AppleContainerVersionManager(metadata: metadata, environment: environment)
    }

    func confirmation(_ plan: RuntimeUpdatePlan) -> RuntimeUpdateConfirmation {
        RuntimeUpdateConfirmation(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: true,
            administratorAuthorizationAcknowledged: true
        )
    }

    func setVersion(_ value: String?) throws {
        if let value {
            try Self.writeVersion(value, to: paths.versionURL)
        } else {
            try? FileManager.default.removeItem(at: paths.versionURL)
        }
    }

    func setReceipt(_ value: String?) throws {
        if let value {
            try Self.writeReceipt(value, to: paths.receiptURL)
        } else {
            try? FileManager.default.removeItem(at: paths.receiptURL)
        }
    }

    func setStatus(_ state: AppleContainerServiceStateValue, runningCount: Int = 0) throws {
        let version = try? directVersion()
        try Self.writeStatus(state, version: version, to: paths.statusURL)
        try Self.writeContainers(runningCount, to: paths.containersURL)
    }

    func setMetadataTarget(_ version: String) throws {
        try Self.writeMetadata(target: version, packageURL: paths.packageURL, to: paths.metadataURL)
    }

    func corruptPackage() throws {
        let size = try Data(contentsOf: paths.packageURL).count
        try Data(repeating: 0x58, count: size).write(to: paths.packageURL, options: .atomic)
    }

    func mutateHelper() throws {
        try Data("external-helper-drift".utf8).append(to: paths.installerPresenterURL)
    }

    func removeBinary() throws {
        try FileManager.default.removeItem(at: paths.binaryURL)
    }

    func directVersion() throws -> String {
        let result = try directRun(["system", "version", "--format", "json"])
        guard let values = try JSONSerialization.jsonObject(with: Data(result.utf8)) as? [[String: Any]],
              let value = values.first?["version"] as? String else {
            throw AppleRuntimeFixtureFailure.invalidState
        }
        return value
    }

    func directStatus() throws -> AppleContainerServiceStateValue {
        let result = try directRun(
            ["system", "status", "--format", "json"],
            allowedStatuses: [0, 1]
        )
        guard let value = try JSONSerialization.jsonObject(
            with: Data(result.utf8)
        ) as? [String: Any], let status = value["status"] as? String else {
            throw AppleRuntimeFixtureFailure.invalidState
        }
        return switch status {
        case "running": .running
        case "stopped": .stopped
        case "unregistered": .unregistered
        default: .unknown
        }
    }

    func assertClean() throws {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: paths.downloadsURL,
            includingPropertiesForKeys: nil
        )) ?? []
        XCTAssertTrue(contents.isEmpty)
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: paths.rootURL)
    }

    private func directRun(
        _ arguments: [String],
        allowedStatuses: Set<Int32> = [0]
    ) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = paths.binaryURL
        process.arguments = arguments
        process.environment = [:]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard allowedStatuses.contains(process.terminationStatus) else {
            throw AppleRuntimeFixtureFailure.invalidState
        }
        return String(
            decoding: output.fileHandleForReading.readDataToEndOfFile(),
            as: UTF8.self
        )
    }

    private static func createDirectories(_ paths: AppleRuntimeFixturePaths) throws {
        for directory in [
            paths.rootURL,
            paths.binaryURL.deletingLastPathComponent(),
            paths.packageURL.deletingLastPathComponent(),
            paths.packageVerifierURL.deletingLastPathComponent(),
            paths.installerApplicationURL,
            paths.downloadsURL
        ] {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
    }

    static func writeVersion(_ value: String, to url: URL) throws {
        let object: [[String: Any]] = [[
            "appName": "container",
            "buildType": "release",
            "commit": "fixture-\(value)",
            "version": value
        ]]
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            .write(to: url, options: .atomic)
    }

    static func writeReceipt(_ value: String, to url: URL) throws {
        let values: [String: Any] = [
            "install-time": 1_783_664_014,
            "pkg-version": value,
            "pkgid": "com.apple.container-installer"
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: values,
            format: .xml,
            options: 0
        )
        try data.write(to: url, options: .atomic)
    }

    static func writeStatus(
        _ state: AppleContainerServiceStateValue,
        version: String?,
        to url: URL
    ) throws {
        let running = state == .running
        let values: [String: Any] = [
            "apiServerAppName": running ? "container-apiserver" : "",
            "apiServerBuild": running ? "release" : "",
            "apiServerCommit": running ? "fixture" : "",
            "apiServerVersion": running ? (version ?? "") : "",
            "appRoot": "",
            "installRoot": "",
            "status": state.rawValue
        ]
        try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
            .write(to: url, options: .atomic)
    }

    static func writeContainers(_ count: Int, to url: URL) throws {
        let values = (0..<count).map { ["id": "fixture-\($0)"] }
        try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
            .write(to: url, options: .atomic)
    }

    static func writeMetadata(target: String, packageURL: URL, to url: URL) throws {
        let package = try Data(contentsOf: packageURL)
        let digest = SHA256.hash(data: package)
            .map { String(format: "%02x", $0) }
            .joined()
        let name = "container-\(target)-installer-signed.pkg"
        let payload: [String: Any] = [
            "id": 349_799_048,
            "tag_name": target,
            "draft": false,
            "prerelease": false,
            "published_at": "2026-07-06T01:00:00Z",
            "html_url": "https://github.com/apple/container/releases/tag/\(target)",
            "assets": [[
                "id": 468_443_218,
                "name": name,
                "size": package.count,
                "digest": "sha256:\(digest)",
                "browser_download_url": "https://github.com/apple/container/releases/download/\(target)/\(name)"
            ]]
        ]
        try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            .write(to: url, options: .atomic)
    }
}

private extension Data {
    func append(to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: self)
    }
}
