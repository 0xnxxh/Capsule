import Foundation
import XCTest
@testable import CapsuleCore

final class RuntimeUpdateSystemEnvironmentTests: XCTestCase {
    func testCommandServiceUsesExactTypedArgumentsAndParsesReceipt() async throws {
        let runner = QueuedLocalProcessRunner(results: [
            makeProcessResult(output: receiptPlist),
            makeProcessResult(output: signatureOutput),
            makeProcessResult(output: "")
        ])
        let service = RuntimeUpdateSystemCommandService(runner: runner)
        let artifact = URL(fileURLWithPath: "/tmp/capsule fixture/container.pkg")
        let installer = URL(fileURLWithPath: "/System/Library/CoreServices/Installer.app")

        let receipt = try await service.readContainerReceipt()
        let signatureValid = try await service.verifyPackageSignature(at: artifact)
        _ = try await service.handoffToInstaller(
            artifactURL: artifact,
            installerApplicationURL: installer
        )

        XCTAssertEqual(receipt?.identifier, "com.apple.container-installer")
        XCTAssertEqual(receipt?.version, try .parse("1.1.0"))
        XCTAssertEqual(receipt?.installTime, Date(timeIntervalSince1970: 1_783_664_014))
        XCTAssertTrue(signatureValid)
        let requests = await runner.requests()
        XCTAssertEqual(requests.map(\.executableURL.path), [
            "/usr/sbin/pkgutil", "/usr/sbin/pkgutil", "/usr/bin/open"
        ])
        XCTAssertEqual(requests[0].arguments, [
            "--pkg-info-plist", "com.apple.container-installer"
        ])
        XCTAssertEqual(requests[1].arguments, ["--check-signature", artifact.path])
        XCTAssertEqual(requests[2].arguments, ["-a", installer.path, artifact.path])
    }

    func testCommandServiceRejectsMalformedReceiptAndUnexpectedSigner() async throws {
        let malformed = QueuedLocalProcessRunner(results: [
            makeProcessResult(output: "not a plist")
        ])
        let malformedService = RuntimeUpdateSystemCommandService(runner: malformed)
        await assertSystemUpdateFailure(.receiptInvalid) {
            _ = try await malformedService.readContainerReceipt()
        }

        let wrongSigner = QueuedLocalProcessRunner(results: [
            makeProcessResult(output: "Status: signed by somebody else")
        ])
        let signatureService = RuntimeUpdateSystemCommandService(runner: wrongSigner)
        let valid = try await signatureService.verifyPackageSignature(
            at: URL(fileURLWithPath: "/tmp/container.pkg")
        )
        XCTAssertFalse(valid)
    }

    func testDownloaderCreatesPrivateRunDirectoryAndKeepsExactSize() async throws {
        let payload = Data("official-fixture".utf8)
        let source = try makeTemporaryFile(data: payload)
        let transport = FixtureArtifactTransport(response: RuntimeArtifactDownloadResponse(
            temporaryFileURL: source,
            finalURL: URL(string: "https://release-assets.githubusercontent.com/github/container.pkg")!,
            statusCode: 200,
            expectedContentLength: Int64(payload.count)
        ))
        let downloader = AppleRuntimeArtifactDownloader(
            transport: transport,
            temporaryRootURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("capsule-downloader-tests-\(UUID().uuidString)")
        )
        let asset = makeAsset(sizeBytes: Int64(payload.count))

        let artifact = try await downloader.download(asset)

        XCTAssertEqual(artifact.sizeBytes, Int64(payload.count))
        XCTAssertEqual(try Data(contentsOf: artifact.fileURL), payload)
        let directoryMode = try permissions(at: artifact.rootDirectoryURL)
        let fileMode = try permissions(at: artifact.fileURL)
        XCTAssertEqual(directoryMode & 0o777, 0o700)
        XCTAssertEqual(fileMode & 0o777, 0o600)
        await downloader.cleanup(artifact)
        XCTAssertFalse(FileManager.default.fileExists(atPath: artifact.rootDirectoryURL.path))
    }

    func testDownloaderRejectsNonGitHubRedirectAndSizeMismatch() async throws {
        let payload = Data("fixture".utf8)
        let thirdParty = FixtureArtifactTransport(response: RuntimeArtifactDownloadResponse(
            temporaryFileURL: try makeTemporaryFile(data: payload),
            finalURL: URL(string: "https://mirror.example/container.pkg")!,
            statusCode: 200,
            expectedContentLength: Int64(payload.count)
        ))
        let thirdPartyDownloader = AppleRuntimeArtifactDownloader(transport: thirdParty)
        await assertSystemUpdateFailure(.invalidAssetSource) {
            _ = try await thirdPartyDownloader.download(makeAsset(sizeBytes: Int64(payload.count)))
        }

        let wrongSize = FixtureArtifactTransport(response: RuntimeArtifactDownloadResponse(
            temporaryFileURL: try makeTemporaryFile(data: payload),
            finalURL: URL(string: "https://release-assets.githubusercontent.com/github/container.pkg")!,
            statusCode: 200,
            expectedContentLength: Int64(payload.count)
        ))
        let wrongSizeDownloader = AppleRuntimeArtifactDownloader(transport: wrongSize)
        await assertSystemUpdateFailure(.artifactSizeMismatch) {
            _ = try await wrongSizeDownloader.download(makeAsset(sizeBytes: Int64(payload.count + 1)))
        }
    }
}

private actor QueuedLocalProcessRunner: LocalProcessRunning {
    private var queuedResults: [LocalProcessResult]
    private var capturedRequests: [LocalProcessRequest] = []

    init(results: [LocalProcessResult]) { queuedResults = results }

    func execute(_ request: LocalProcessRequest) async throws -> LocalProcessResult {
        capturedRequests.append(request)
        guard !queuedResults.isEmpty else { throw LocalProcessFailure.ioFailure }
        return queuedResults.removeFirst()
    }

    func cancel(requestID: UUID) {}
    func cancelAll() {}
    func requests() -> [LocalProcessRequest] { capturedRequests }
}

private actor FixtureArtifactTransport: RuntimeArtifactDownloadTransporting {
    private let response: RuntimeArtifactDownloadResponse

    init(response: RuntimeArtifactDownloadResponse) { self.response = response }

    func download(url: URL, maximumBytes: Int64) async throws -> RuntimeArtifactDownloadResponse {
        response
    }
}

private let receiptPlist = """
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>install-time</key><integer>1783664014</integer>
<key>pkg-version</key><string>1.1.0</string>
<key>pkgid</key><string>com.apple.container-installer</string>
</dict></plist>
"""

private let signatureOutput = """
Status: signed by a certificate trusted by Mac OS X
Developer ID Installer: Apple Inc. - Containerization (UPBK2H6LZM)
"""

private func makeProcessResult(
    output: String,
    error: String = "",
    status: Int32 = 0
) -> LocalProcessResult {
    LocalProcessResult(
        requestID: UUID(),
        executableURL: URL(fileURLWithPath: "/usr/bin/true"),
        arguments: [],
        standardOutput: output,
        standardError: error,
        terminationReason: .exit,
        terminationStatus: status,
        durationMilliseconds: 1
    )
}

private func makeAsset(sizeBytes: Int64) -> AppleOfficialInstallerAsset {
    AppleOfficialInstallerAsset(
        id: 1,
        name: "container-1.1.0-installer-signed.pkg",
        sizeBytes: sizeBytes,
        sha256: String(repeating: "a", count: 64),
        downloadURL: URL(
            string: "https://github.com/apple/container/releases/download/1.1.0/container-1.1.0-installer-signed.pkg"
        )!
    )
}

private func makeTemporaryFile(data: Data) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("capsule-transport-\(UUID().uuidString)")
    try data.write(to: url)
    return url
}

private func permissions(at url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
}

private func assertSystemUpdateFailure(
    _ expected: RuntimeUpdateFailure,
    operation: () async throws -> Void
) async {
    do {
        try await operation()
        XCTFail("Expected \(expected)")
    } catch {
        XCTAssertEqual(error as? RuntimeUpdateFailure, expected)
    }
}
