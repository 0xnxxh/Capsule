import CapsuleCore
import Foundation

extension LocalRuntimeDependencies {
    static func current(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> Self {
        guard environment["CAPSULE_APPLE_RUNTIME_UI_FIXTURE"] == "1" else {
            return .production()
        }
        guard let rootPath = environment["CAPSULE_APPLE_RUNTIME_UI_ROOT"],
              let outputPath = environment["CAPSULE_APPLE_RUNTIME_UI_OUTPUT"] else {
            throw LocalRuntimeFixtureFailure.invalidConfiguration
        }
        let paths = PackagedLocalRuntimeFixturePaths(
            rootURL: URL(fileURLWithPath: rootPath).standardizedFileURL
        )
        try paths.validate()
        let coordinator = AppleContainerCoordinator(
            binaryLocator: PackagedLocalRuntimeBinaryLocator(binaryURL: paths.binaryURL),
            reader: AppleContainerService()
        )
        let resources = AppleContainerResourceCoordinator()
        let metadata = AppleOfficialReleaseClient(
            transport: PackagedLocalRuntimeMetadataTransport(
                metadataURL: paths.metadataURL
            )
        )
        let fixtureEnvironment = PackagedLocalRuntimeEnvironment(
            paths: paths,
            coordinator: coordinator
        )
        return Self(
            coordinator: coordinator,
            versionManager: AppleContainerVersionManager(
                metadata: metadata,
                environment: fixtureEnvironment
            ),
            isFixture: true,
            fixtureRootURL: paths.rootURL,
            uiSmokeOutputURL: URL(fileURLWithPath: outputPath).standardizedFileURL,
            runsUISmoke: true,
            prepareUISmokeUpdate: {
                try paths.writeServiceState(.stopped)
            },
            coreFactory: { store in
                .production(
                    store: store,
                    discovery: coordinator,
                    resources: resources
                )
            }
        )
    }

}

private struct PackagedLocalRuntimeFixturePaths: Sendable {
    let rootURL: URL
    let binaryURL: URL
    let metadataURL: URL
    let receiptURL: URL
    let packageURL: URL
    let packageVerifierURL: URL
    let installerPresenterURL: URL
    let installerApplicationURL: URL
    let presentationURL: URL
    let downloadsURL: URL
    let targetURL: URL

    init(rootURL: URL) {
        self.rootURL = rootURL
        binaryURL = rootURL.appendingPathComponent("bin/container")
        metadataURL = rootURL.appendingPathComponent("metadata.json")
        receiptURL = rootURL.appendingPathComponent("receipt.plist")
        packageURL = rootURL.appendingPathComponent("package/container.pkg")
        packageVerifierURL = rootURL.appendingPathComponent("tools/pkgutil")
        installerPresenterURL = rootURL.appendingPathComponent("tools/open")
        installerApplicationURL = rootURL.appendingPathComponent("tools/Installer.app")
        presentationURL = rootURL.appendingPathComponent("presentation.json")
        downloadsURL = rootURL.appendingPathComponent("downloads")
        targetURL = rootURL.appendingPathComponent("target.txt")
    }

    func validate() throws {
        let temporaryRoot = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath().path
        let root = rootURL.path
        let resolvedRoot = rootURL.resolvingSymlinksInPath().path
        let scoped = [
            binaryURL, metadataURL, receiptURL, packageURL, packageVerifierURL,
            installerPresenterURL, installerApplicationURL, presentationURL,
            downloadsURL, targetURL
        ]
        guard resolvedRoot.hasPrefix(temporaryRoot),
              !root.hasPrefix("/usr/local"),
              !root.hasPrefix("/System"),
              scoped.allSatisfy({ url in
                  url.path.hasPrefix(root + "/")
                    && url.resolvingSymlinksInPath().path.hasPrefix(resolvedRoot + "/")
              }),
              FileManager.default.isExecutableFile(atPath: binaryURL.path),
              !["bash", "csh", "dash", "env", "fish", "ksh", "sh", "sudo", "tcsh", "zsh"]
                .contains(binaryURL.lastPathComponent),
              FileManager.default.fileExists(atPath: metadataURL.path),
              FileManager.default.fileExists(atPath: receiptURL.path),
              FileManager.default.fileExists(atPath: packageURL.path),
              FileManager.default.fileExists(atPath: packageVerifierURL.path),
              FileManager.default.fileExists(atPath: installerPresenterURL.path),
              FileManager.default.fileExists(atPath: installerApplicationURL.path),
              FileManager.default.fileExists(atPath: targetURL.path) else {
            throw LocalRuntimeFixtureFailure.unsafeTarget
        }
    }

    func writeServiceState(_ state: AppleContainerServiceStateValue) throws {
        let running = state == .running
        let payload: [String: Any] = [
            "apiServerAppName": running ? "container-apiserver" : "",
            "apiServerBuild": running ? "release" : "",
            "apiServerCommit": running ? "ui-server" : "",
            "apiServerVersion": running ? "1.1.0" : "",
            "appRoot": running ? "/private/tmp/capsule-ui" : "",
            "installRoot": running ? "/usr/local" : "",
            "status": state.rawValue,
        ]
        try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            .write(to: rootURL.appendingPathComponent("status.json"), options: .atomic)
    }
}

private struct PackagedLocalRuntimeBinaryLocator: AppleContainerBinaryLocating {
    let binaryURL: URL
    func locate() -> URL? { binaryURL }
}

private actor PackagedLocalRuntimeMetadataTransport: AppleOfficialMetadataTransporting {
    let metadataURL: URL

    init(metadataURL: URL) { self.metadataURL = metadataURL }

    func fetch(url: URL, maximumBytes: Int) async throws -> AppleOfficialMetadataResponse {
        let data = try Data(contentsOf: metadataURL)
        guard data.count <= maximumBytes else {
            throw RuntimeUpdateFailure.metadataTooLarge
        }
        return AppleOfficialMetadataResponse(data: data, finalURL: url)
    }
}

private actor PackagedLocalRuntimeArtifactTransport: RuntimeArtifactDownloadTransporting {
    let packageURL: URL

    init(packageURL: URL) { self.packageURL = packageURL }

    func download(
        url: URL,
        maximumBytes: Int64
    ) async throws -> RuntimeArtifactDownloadResponse {
        let data = try Data(contentsOf: packageURL)
        guard data.count <= maximumBytes else {
            throw RuntimeUpdateFailure.downloadFailed
        }
        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-ui-runtime-\(UUID().uuidString)")
        try data.write(to: temporaryURL, options: .atomic)
        return RuntimeArtifactDownloadResponse(
            temporaryFileURL: temporaryURL,
            finalURL: URL(
                string: "https://release-assets.githubusercontent.com/github-production-release-asset/container.pkg"
            )!,
            statusCode: 200,
            expectedContentLength: Int64(data.count)
        )
    }
}

private actor PackagedLocalRuntimeEnvironment: RuntimeUpdateEnvironmentProviding {
    private let paths: PackagedLocalRuntimeFixturePaths
    private let coordinator: AppleContainerCoordinator
    private let downloader: AppleRuntimeArtifactDownloader
    private let identities = RuntimeUpdateToolIdentityProvider()

    init(
        paths: PackagedLocalRuntimeFixturePaths,
        coordinator: AppleContainerCoordinator
    ) {
        self.paths = paths
        self.coordinator = coordinator
        downloader = AppleRuntimeArtifactDownloader(
            transport: PackagedLocalRuntimeArtifactTransport(
                packageURL: paths.packageURL
            ),
            temporaryRootURL: paths.downloadsURL
        )
    }

    func captureEnvironment() async throws -> RuntimeUpdateEnvironmentEvidence {
        RuntimeUpdateEnvironmentEvidence(
            discovery: await coordinator.discover(),
            receipt: try RuntimePackageReceiptParser.parse(
                Data(contentsOf: paths.receiptURL)
            ),
            tools: try RuntimeUpdateToolset(
                packageVerifier: identities.identity(for: paths.packageVerifierURL),
                installerPresenter: identities.identity(for: paths.installerPresenterURL),
                installerApplication: identities.identity(for: paths.installerApplicationURL)
            )
        )
    }

    func download(_ asset: AppleOfficialInstallerAsset) async throws -> RuntimeDownloadedArtifact {
        try await downloader.download(asset)
    }

    func verifyPackageSignature(at fileURL: URL) async throws -> Bool { true }

    func handoffToInstaller(
        artifactURL: URL,
        installerApplicationURL: URL
    ) async throws -> RuntimeInstallerHandoff {
        let target = try String(contentsOf: paths.targetURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        try writeVersion(target)
        try writeReceipt(target)
        let record = [
            "artifact": artifactURL.lastPathComponent,
            "installer": installerApplicationURL.lastPathComponent
        ]
        try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
            .write(to: paths.presentationURL, options: .atomic)
        return RuntimeInstallerHandoff(acceptedAt: Date())
    }

    func observePostUpdate(
        target: AppleContainerVersion
    ) async throws -> RuntimePostUpdateObservation {
        let environment = try await captureEnvironment()
        return RuntimePostUpdateObservation(
            environment: environment,
            cliSmokeSucceeded: RuntimePostUpdateSmoke.evaluate(
                discovery: environment.discovery,
                target: target
            )
        )
    }

    func cleanup(artifact: RuntimeDownloadedArtifact) async {
        await downloader.cleanup(artifact)
    }

    private func writeVersion(_ value: String) throws {
        let payload: [[String: Any]] = [[
            "appName": "container",
            "buildType": "release",
            "commit": "ui-fixture-\(value)",
            "version": value
        ]]
        try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            .write(
                to: paths.rootURL.appendingPathComponent("version.json"),
                options: .atomic
            )
    }

    private func writeReceipt(_ value: String) throws {
        let payload: [String: Any] = [
            "install-time": Date().timeIntervalSince1970,
            "pkg-version": value,
            "pkgid": "com.apple.container-installer"
        ]
        try PropertyListSerialization.data(
            fromPropertyList: payload,
            format: .xml,
            options: 0
        ).write(to: paths.receiptURL, options: .atomic)
    }
}

private enum LocalRuntimeFixtureFailure: Error {
    case invalidConfiguration
    case unsafeTarget
}
