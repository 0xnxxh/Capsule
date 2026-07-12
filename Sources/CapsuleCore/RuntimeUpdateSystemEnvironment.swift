import Foundation

public struct RuntimeArtifactDownloadResponse: Equatable, Sendable {
    public let temporaryFileURL: URL
    public let finalURL: URL
    public let statusCode: Int
    public let expectedContentLength: Int64

    public init(
        temporaryFileURL: URL,
        finalURL: URL,
        statusCode: Int,
        expectedContentLength: Int64
    ) {
        self.temporaryFileURL = temporaryFileURL
        self.finalURL = finalURL
        self.statusCode = statusCode
        self.expectedContentLength = expectedContentLength
    }
}

public protocol RuntimeArtifactDownloadTransporting: Sendable {
    func download(url: URL, maximumBytes: Int64) async throws -> RuntimeArtifactDownloadResponse
}

public actor URLSessionRuntimeArtifactDownloadTransport: RuntimeArtifactDownloadTransporting {
    private let session: URLSession
    private let fileManager: FileManager

    public init(session: URLSession = .shared, fileManager: FileManager = .default) {
        self.session = session
        self.fileManager = fileManager
    }

    public func download(
        url: URL,
        maximumBytes: Int64
    ) async throws -> RuntimeArtifactDownloadResponse {
        var request = URLRequest(url: url)
        request.timeoutInterval = 300
        let downloadedURL: URL
        let response: URLResponse
        do {
            (downloadedURL, response) = try await session.download(for: request)
        } catch is CancellationError {
            throw RuntimeUpdateFailure.cancelled
        } catch {
            if Task.isCancelled { throw RuntimeUpdateFailure.cancelled }
            throw RuntimeUpdateFailure.downloadFailed
        }
        guard let http = response as? HTTPURLResponse,
              let finalURL = http.url,
              http.expectedContentLength <= maximumBytes || http.expectedContentLength < 0 else {
            throw RuntimeUpdateFailure.downloadFailed
        }
        let retainedURL = fileManager.temporaryDirectory
            .appendingPathComponent("capsule-download-\(UUID().uuidString)")
        do {
            try fileManager.moveItem(at: downloadedURL, to: retainedURL)
        } catch {
            throw RuntimeUpdateFailure.downloadFailed
        }
        return RuntimeArtifactDownloadResponse(
            temporaryFileURL: retainedURL,
            finalURL: finalURL,
            statusCode: http.statusCode,
            expectedContentLength: http.expectedContentLength
        )
    }
}

public actor AppleRuntimeArtifactDownloader {
    private let transport: any RuntimeArtifactDownloadTransporting
    private let fileManager: FileManager
    private let temporaryRootURL: URL

    public init(
        transport: any RuntimeArtifactDownloadTransporting = URLSessionRuntimeArtifactDownloadTransport(),
        fileManager: FileManager = .default,
        temporaryRootURL: URL? = nil
    ) {
        self.transport = transport
        self.fileManager = fileManager
        self.temporaryRootURL = temporaryRootURL
            ?? fileManager.temporaryDirectory.appendingPathComponent("CapsuleRuntimeUpdates")
    }

    public func download(_ asset: AppleOfficialInstallerAsset) async throws -> RuntimeDownloadedArtifact {
        try validateAssetSource(asset)
        let response = try await transport.download(
            url: asset.downloadURL,
            maximumBytes: AppleOfficialReleaseClient.maximumInstallerBytes
        )
        do {
            guard (200...299).contains(response.statusCode),
                  isOfficialFinalURL(response.finalURL) else {
                throw RuntimeUpdateFailure.invalidAssetSource
            }
            guard response.expectedContentLength < 0
                    || response.expectedContentLength == asset.sizeBytes else {
                throw RuntimeUpdateFailure.artifactSizeMismatch
            }
            let sizeBytes = try fileSize(response.temporaryFileURL)
            guard sizeBytes == asset.sizeBytes else {
                throw RuntimeUpdateFailure.artifactSizeMismatch
            }
            let directoryURL = try makePrivateRunDirectory()
            let artifactURL = directoryURL.appendingPathComponent(asset.name)
            do {
                try fileManager.moveItem(at: response.temporaryFileURL, to: artifactURL)
                try fileManager.setAttributes(
                    [.posixPermissions: 0o600],
                    ofItemAtPath: artifactURL.path
                )
            } catch {
                try? fileManager.removeItem(at: directoryURL)
                throw RuntimeUpdateFailure.downloadFailed
            }
            return RuntimeDownloadedArtifact(
                rootDirectoryURL: directoryURL,
                fileURL: artifactURL,
                sizeBytes: sizeBytes
            )
        } catch {
            try? fileManager.removeItem(at: response.temporaryFileURL)
            throw error
        }
    }

    public func cleanup(_ artifact: RuntimeDownloadedArtifact) {
        try? fileManager.removeItem(at: artifact.rootDirectoryURL)
    }

    private func validateAssetSource(_ asset: AppleOfficialInstallerAsset) throws {
        guard asset.sizeBytes > 0,
              asset.sizeBytes <= AppleOfficialReleaseClient.maximumInstallerBytes,
              asset.name == asset.fileSafeName,
              asset.downloadURL.scheme == "https",
              asset.downloadURL.host == "github.com",
              asset.downloadURL.pathComponents.suffix(2).last == asset.name,
              asset.downloadURL.path.hasPrefix("/apple/container/releases/download/") else {
            throw RuntimeUpdateFailure.invalidAssetSource
        }
    }

    private func isOfficialFinalURL(_ url: URL) -> Bool {
        url.scheme == "https"
            && ["github.com", "release-assets.githubusercontent.com"].contains(url.host)
    }

    private func makePrivateRunDirectory() throws -> URL {
        let directoryURL = temporaryRootURL.appendingPathComponent(UUID().uuidString)
        do {
            try fileManager.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try fileManager.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: directoryURL.path
            )
            return directoryURL
        } catch {
            throw RuntimeUpdateFailure.downloadFailed
        }
    }

    private func fileSize(_ url: URL) throws -> Int64 {
        let attributes = try fileManager.attributesOfItem(atPath: url.path)
        guard let size = attributes[.size] as? NSNumber else {
            throw RuntimeUpdateFailure.downloadFailed
        }
        return size.int64Value
    }
}

public actor RuntimeUpdateSystemCommandService {
    private static let receiptIdentifier = "com.apple.container-installer"
    private let runner: any LocalProcessRunning
    private let environment: LocalProcessEnvironment

    public init(
        runner: any LocalProcessRunning = LocalProcessRunner(),
        environment: LocalProcessEnvironment? = nil
    ) {
        self.runner = runner
        self.environment = environment ?? Self.systemEnvironment()
    }

    public func readContainerReceipt() async throws -> RuntimePackageReceipt? {
        let result = try await runner.execute(try request(
            executable: "/usr/sbin/pkgutil",
            arguments: ["--pkg-info-plist", Self.receiptIdentifier],
            timeout: 10
        ))
        if result.terminationStatus != 0 {
            if result.standardError.localizedCaseInsensitiveContains("No receipt for") {
                return nil
            }
            throw RuntimeUpdateFailure.receiptInvalid
        }
        return try parseReceipt(result.standardOutput)
    }

    public func verifyPackageSignature(at fileURL: URL) async throws -> Bool {
        let result = try await runner.execute(try request(
            executable: "/usr/sbin/pkgutil",
            arguments: ["--check-signature", fileURL.path],
            timeout: 30
        ))
        guard result.terminationStatus == 0 else { return false }
        let output = result.standardOutput + result.standardError
        return output.contains("Status: signed by a certificate trusted by Mac OS X")
            && output.contains("Apple Inc. - Containerization")
            && output.contains("UPBK2H6LZM")
    }

    public func handoffToInstaller(
        artifactURL: URL,
        installerApplicationURL: URL
    ) async throws -> RuntimeInstallerHandoff {
        let result = try await runner.execute(try request(
            executable: "/usr/bin/open",
            arguments: ["-a", installerApplicationURL.path, artifactURL.path],
            timeout: 10
        ))
        guard result.terminationStatus == 0 else {
            throw RuntimeUpdateFailure.installerHandoffFailed
        }
        return RuntimeInstallerHandoff(acceptedAt: Date())
    }

    private func parseReceipt(_ output: String) throws -> RuntimePackageReceipt {
        guard let data = output.data(using: .utf8) else {
            throw RuntimeUpdateFailure.receiptInvalid
        }
        return try RuntimePackageReceiptParser.parse(data)
    }

    private func request(
        executable: String,
        arguments: [String],
        timeout: Double
    ) throws -> LocalProcessRequest {
        try LocalProcessRequest(
            executableURL: URL(fileURLWithPath: executable),
            arguments: arguments,
            environment: environment,
            timeoutSeconds: timeout
        )
    }

    private static func systemEnvironment() -> LocalProcessEnvironment {
        let source = ProcessInfo.processInfo.environment
        let allowed = ["HOME", "LANG", "LC_ALL", "LC_CTYPE", "LOGNAME", "TMPDIR", "USER"]
        let values = allowed.reduce(into: [String: String]()) { result, key in
            if let value = source[key] { result[key] = value }
        }
        return (try? LocalProcessEnvironment(values: values))
            ?? (try! LocalProcessEnvironment())
    }
}

public struct RuntimeUpdateToolIdentityProvider: Sendable {
    public init() {}

    public func identity(for url: URL) throws -> RuntimeUpdateToolIdentity {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let systemNumber = attributes[.systemNumber] as? NSNumber,
              let fileNumber = attributes[.systemFileNumber] as? NSNumber,
              let size = attributes[.size] as? NSNumber,
              let modificationDate = attributes[.modificationDate] as? Date else {
            throw RuntimeUpdateFailure.invalidRequest
        }
        return RuntimeUpdateToolIdentity(
            executableURL: url,
            fileSystemIdentifier: "\(systemNumber):\(fileNumber)",
            sizeBytes: size.int64Value,
            modificationDate: modificationDate
        )
    }
}

public actor SystemRuntimeUpdateEnvironment: RuntimeUpdateEnvironmentProviding {
    private let coordinator: AppleContainerCoordinator
    private let commands: RuntimeUpdateSystemCommandService
    private let downloader: AppleRuntimeArtifactDownloader
    private let identities: RuntimeUpdateToolIdentityProvider
    private let postUpdatePolling: RuntimePostUpdatePollingPolicy

    public init(
        coordinator: AppleContainerCoordinator = AppleContainerCoordinator(),
        commands: RuntimeUpdateSystemCommandService = RuntimeUpdateSystemCommandService(),
        downloader: AppleRuntimeArtifactDownloader = AppleRuntimeArtifactDownloader(),
        identities: RuntimeUpdateToolIdentityProvider = RuntimeUpdateToolIdentityProvider(),
        postUpdatePolling: RuntimePostUpdatePollingPolicy = .production
    ) {
        self.coordinator = coordinator
        self.commands = commands
        self.downloader = downloader
        self.identities = identities
        self.postUpdatePolling = postUpdatePolling
    }

    public func captureEnvironment() async throws -> RuntimeUpdateEnvironmentEvidence {
        let discovery = await coordinator.discover()
        let receipt = try await commands.readContainerReceipt()
        return RuntimeUpdateEnvironmentEvidence(
            discovery: discovery,
            receipt: receipt,
            tools: try toolset()
        )
    }

    public func download(_ asset: AppleOfficialInstallerAsset) async throws -> RuntimeDownloadedArtifact {
        try await downloader.download(asset)
    }

    public func verifyPackageSignature(at fileURL: URL) async throws -> Bool {
        try await commands.verifyPackageSignature(at: fileURL)
    }

    public func handoffToInstaller(
        artifactURL: URL,
        installerApplicationURL: URL
    ) async throws -> RuntimeInstallerHandoff {
        try await commands.handoffToInstaller(
            artifactURL: artifactURL,
            installerApplicationURL: installerApplicationURL
        )
    }

    public func observePostUpdate(
        target: AppleContainerVersion
    ) async throws -> RuntimePostUpdateObservation {
        let deadline = Date().addingTimeInterval(postUpdatePolling.maximumDurationSeconds)
        var lastObservation: RuntimePostUpdateObservation?
        repeat {
            guard !Task.isCancelled else { throw RuntimeUpdateFailure.cancelled }
            if let observation = try? await currentObservation(target: target) {
                lastObservation = observation
                if observation.environment.discovery.installedVersion == target,
                   observation.environment.receipt?.version == target {
                    return observation
                }
            }
            if Date() < deadline {
                do {
                    try await Task.sleep(
                        for: .seconds(postUpdatePolling.intervalSeconds)
                    )
                } catch {
                    if Task.isCancelled { throw RuntimeUpdateFailure.cancelled }
                    throw RuntimeUpdateFailure.verificationFailed
                }
            }
        } while Date() < deadline
        guard let lastObservation else {
            throw RuntimeUpdateFailure.verificationFailed
        }
        return lastObservation
    }

    public func cleanup(artifact: RuntimeDownloadedArtifact) async {
        await downloader.cleanup(artifact)
    }

    private func toolset() throws -> RuntimeUpdateToolset {
        let pkgutil = URL(fileURLWithPath: "/usr/sbin/pkgutil")
        let open = URL(fileURLWithPath: "/usr/bin/open")
        let installer = URL(fileURLWithPath: "/System/Library/CoreServices/Installer.app")
        return RuntimeUpdateToolset(
            packageVerifier: try identities.identity(for: pkgutil),
            installerPresenter: try identities.identity(for: open),
            installerApplication: try identities.identity(for: installer)
        )
    }

    private func currentObservation(
        target: AppleContainerVersion
    ) async throws -> RuntimePostUpdateObservation {
        let evidence = try await captureEnvironment()
        return RuntimePostUpdateObservation(
            environment: evidence,
            cliSmokeSucceeded: RuntimePostUpdateSmoke.evaluate(
                discovery: evidence.discovery,
                target: target
            )
        )
    }
}

public struct RuntimePostUpdatePollingPolicy: Equatable, Sendable {
    public static let production = Self(
        maximumDurationSeconds: 300,
        intervalSeconds: 2
    )

    public let maximumDurationSeconds: Double
    public let intervalSeconds: Double

    public init(maximumDurationSeconds: Double, intervalSeconds: Double) {
        self.maximumDurationSeconds = maximumDurationSeconds
        self.intervalSeconds = intervalSeconds
    }
}

private extension AppleOfficialInstallerAsset {
    var fileSafeName: String {
        URL(fileURLWithPath: name).lastPathComponent
    }
}

public enum RuntimePostUpdateSmoke {
    public static func evaluate(
        discovery: LocalRuntimeDiscoverySnapshot,
        target: AppleContainerVersion
    ) -> Bool {
        guard case .installed(let info) = discovery.versionState,
              info.version == target,
              discovery.capabilities.values == Set(AppleContainerCapability.allCases),
              ![.notProbed, .unknown].contains(discovery.serviceState.state) else {
            return false
        }
        if discovery.serviceState.state == .running {
            guard case .count = discovery.runningResources else { return false }
        }
        return true
    }
}

private extension LocalRuntimeDiscoverySnapshot {
    var installedVersion: AppleContainerVersion? {
        guard case .installed(let info) = versionState else { return nil }
        return info.version
    }
}

public enum RuntimePackageReceiptParser {
    public static func parse(_ data: Data) throws -> RuntimePackageReceipt {
        guard let plist = try? PropertyListSerialization.propertyList(
            from: data,
            format: nil
        ),
        let values = plist as? [String: Any],
        let identifier = values["pkgid"] as? String,
        identifier == "com.apple.container-installer",
        let versionValue = values["pkg-version"] as? String,
        let version = try? AppleContainerVersion.parse(versionValue),
        let installTime = values["install-time"] as? NSNumber else {
            throw RuntimeUpdateFailure.receiptInvalid
        }
        return RuntimePackageReceipt(
            identifier: identifier,
            version: version,
            installTime: Date(timeIntervalSince1970: installTime.doubleValue)
        )
    }
}
