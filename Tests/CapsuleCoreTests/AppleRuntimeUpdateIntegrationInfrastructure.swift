import Foundation
import XCTest
@testable import CapsuleCore

struct AppleRuntimeIntegrationConfiguration {
    let baseRootURL: URL
    let fixtureBinaryURL: URL

    static func load() throws -> Self {
        let environment = ProcessInfo.processInfo.environment
        guard environment["CAPSULE_APPLE_RUNTIME_INTEGRATION"] == "1" else {
            throw XCTSkip("Controlled Apple runtime integration environment is not active")
        }
        guard let root = environment["CAPSULE_APPLE_RUNTIME_ROOT"],
              let binary = environment["CAPSULE_APPLE_RUNTIME_FIXTURE_BINARY"] else {
            throw AppleRuntimeFixtureFailure.invalidConfiguration
        }
        let configuration = Self(
            baseRootURL: URL(fileURLWithPath: root).standardizedFileURL,
            fixtureBinaryURL: URL(fileURLWithPath: binary).standardizedFileURL
        )
        try configuration.validate()
        return configuration
    }

    func validate() throws {
        let root = baseRootURL.resolvingSymlinksInPath().path
        let temporary = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath().path
        guard root.hasPrefix(temporary),
              !baseRootURL.path.hasPrefix("/usr/local"),
              FileManager.default.isExecutableFile(atPath: fixtureBinaryURL.path),
              !AppleRuntimeFixtureGuard.forbiddenExecutableNames.contains(
                fixtureBinaryURL.lastPathComponent
              ) else {
            throw AppleRuntimeFixtureFailure.invalidConfiguration
        }
    }
}

enum AppleRuntimeFixtureGuard {
    static let forbiddenExecutableNames: Set<String> = [
        "bash", "csh", "dash", "env", "fish", "ksh", "sh", "sudo", "tcsh", "zsh"
    ]

    static func validate(paths: AppleRuntimeFixturePaths, baseRootURL: URL) throws {
        let root = paths.rootURL.standardizedFileURL.path
        let resolvedRoot = paths.rootURL.resolvingSymlinksInPath().path
        let base = baseRootURL.standardizedFileURL.path + "/"
        let resolvedBase = baseRootURL.resolvingSymlinksInPath().path + "/"
        let scopedPaths = [
            paths.binaryURL,
            paths.packageVerifierURL,
            paths.installerPresenterURL,
            paths.installerApplicationURL,
            paths.receiptURL,
            paths.packageURL,
            paths.presentationURL
        ]
        guard root.hasPrefix(base),
              resolvedRoot.hasPrefix(resolvedBase),
              !root.hasPrefix("/usr/local"),
              !root.hasPrefix("/System"),
              !root.hasPrefix("/var/db/receipts"),
              scopedPaths.allSatisfy({ url in
                  url.standardizedFileURL.path.hasPrefix(root + "/")
                    && url.resolvingSymlinksInPath().path.hasPrefix(resolvedRoot + "/")
              }),
              paths.binaryURL.path != "/usr/local/bin/container",
              paths.packageVerifierURL.path != "/usr/sbin/pkgutil",
              paths.installerPresenterURL.path != "/usr/bin/open",
              paths.installerApplicationURL.path
                != "/System/Library/CoreServices/Installer.app",
              !forbiddenExecutableNames.contains(paths.binaryURL.lastPathComponent) else {
            throw AppleRuntimeFixtureFailure.unsafeTarget
        }
    }
}

struct AppleRuntimeFixturePaths {
    let rootURL: URL
    let binaryURL: URL
    let versionURL: URL
    let statusURL: URL
    let containersURL: URL
    let metadataURL: URL
    let receiptURL: URL
    let packageURL: URL
    let packageVerifierURL: URL
    let installerPresenterURL: URL
    let installerApplicationURL: URL
    let presentationURL: URL
    let downloadsURL: URL

    init(rootURL: URL) {
        self.rootURL = rootURL
        binaryURL = rootURL.appendingPathComponent("bin/container")
        versionURL = rootURL.appendingPathComponent("version.json")
        statusURL = rootURL.appendingPathComponent("status.json")
        containersURL = rootURL.appendingPathComponent("containers.json")
        metadataURL = rootURL.appendingPathComponent("metadata.json")
        receiptURL = rootURL.appendingPathComponent("receipt.plist")
        packageURL = rootURL.appendingPathComponent("package/container.pkg")
        packageVerifierURL = rootURL.appendingPathComponent("tools/pkgutil")
        installerPresenterURL = rootURL.appendingPathComponent("tools/open")
        installerApplicationURL = rootURL.appendingPathComponent("tools/Installer.app")
        presentationURL = rootURL.appendingPathComponent("presentation.json")
        downloadsURL = rootURL.appendingPathComponent("downloads")
    }
}

enum AppleRuntimeFixtureHandoffBehavior {
    case verified
    case partialReceipt
    case unchanged
    case reject
    case cancelVerification
    case failVerification
}

enum AppleRuntimeFixtureDownloadBehavior {
    case normal
    case cancelled
    case mutateHelperAfterDownload
}

final class AppleRuntimeMutableHostProvider: AppleContainerHostProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var platform = AppleContainerHostPlatform(
        operatingSystemVersion: OperatingSystemVersion(
            majorVersion: 27,
            minorVersion: 0,
            patchVersion: 0
        ),
        buildVersion: "fixture-build-1",
        architecture: "arm64"
    )

    func currentPlatform() -> AppleContainerHostPlatform {
        lock.withLock { platform }
    }

    func update(buildVersion: String? = nil, architecture: String? = nil) {
        lock.withLock {
            platform = AppleContainerHostPlatform(
                operatingSystemVersion: platform.operatingSystemVersion,
                buildVersion: buildVersion ?? platform.buildVersion,
                architecture: architecture ?? platform.architecture
            )
        }
    }
}

struct AppleRuntimeFixtureBinaryLocator: AppleContainerBinaryLocating {
    let binaryURL: URL

    func locate() -> URL? {
        FileManager.default.isExecutableFile(atPath: binaryURL.path) ? binaryURL : nil
    }
}

actor AppleRuntimeFixtureMetadataTransport: AppleOfficialMetadataTransporting {
    private let metadataURL: URL

    init(metadataURL: URL) { self.metadataURL = metadataURL }

    func fetch(url: URL, maximumBytes: Int) async throws -> AppleOfficialMetadataResponse {
        let data = try Data(contentsOf: metadataURL)
        guard data.count <= maximumBytes else { throw RuntimeUpdateFailure.metadataTooLarge }
        return AppleOfficialMetadataResponse(data: data, finalURL: url)
    }
}

actor AppleRuntimeFixtureArtifactTransport: RuntimeArtifactDownloadTransporting {
    private let packageURL: URL

    init(packageURL: URL) { self.packageURL = packageURL }

    func download(url: URL, maximumBytes: Int64) async throws -> RuntimeArtifactDownloadResponse {
        let data = try Data(contentsOf: packageURL)
        guard data.count <= maximumBytes else { throw RuntimeUpdateFailure.downloadFailed }
        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-apple-runtime-transport-\(UUID().uuidString)")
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

enum AppleRuntimeFixtureFailure: Error {
    case invalidConfiguration
    case unsafeTarget
    case invalidState
}
