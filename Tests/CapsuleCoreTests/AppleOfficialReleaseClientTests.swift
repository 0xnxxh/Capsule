import Foundation
import XCTest
@testable import CapsuleCore

final class AppleOfficialReleaseClientTests: XCTestCase {
    func testClientAcceptsOfficialStableSignedReleaseWithDigest() async throws {
        let transport = OfficialMetadataTransport(
            response: response(json: releaseJSON())
        )
        let client = AppleOfficialReleaseClient(transport: transport)

        let release = try await client.latestStableRelease()

        XCTAssertEqual(release.id, 349_799_048)
        XCTAssertEqual(release.version, try .parse("1.1.0"))
        XCTAssertEqual(release.asset.name, "container-1.1.0-installer-signed.pkg")
        XCTAssertEqual(release.asset.sizeBytes, 89_471_042)
        XCTAssertEqual(
            release.asset.sha256,
            "0ca1c42a2269c2557efb1d82b1b38ac553e6a3a3da1b1179c439bcee1e7d6714"
        )
        XCTAssertEqual(release.repository, "apple/container")
    }

    func testClientRejectsRedirectThirdPartyPrereleaseAndDraft() async {
        await assertMetadataFailure(.invalidMetadataSource) {
            let client = AppleOfficialReleaseClient(
                transport: OfficialMetadataTransport(
                    response: response(
                        json: releaseJSON(),
                        finalURL: URL(string: "https://example.com/releases/latest")!
                    )
                )
            )
            _ = try await client.latestStableRelease()
        }
        await assertMetadataFailure(.invalidRelease) {
            let client = AppleOfficialReleaseClient(
                transport: OfficialMetadataTransport(
                    response: response(json: releaseJSON(prerelease: true))
                )
            )
            _ = try await client.latestStableRelease()
        }
        await assertMetadataFailure(.invalidRelease) {
            let client = AppleOfficialReleaseClient(
                transport: OfficialMetadataTransport(
                    response: response(
                        json: releaseJSON(
                            releaseURL: "https://github.com/apple/container/releases/tag/1.1.0/extra"
                        )
                    )
                )
            )
            _ = try await client.latestStableRelease()
        }
        await assertMetadataFailure(.invalidRelease) {
            let client = AppleOfficialReleaseClient(
                transport: OfficialMetadataTransport(
                    response: response(json: releaseJSON(draft: true))
                )
            )
            _ = try await client.latestStableRelease()
        }
    }

    func testClientRejectsUnsignedMissingDigestWrongAssetHostAndOversizedMetadata() async {
        await assertMetadataFailure(.signedAssetMissing) {
            let client = AppleOfficialReleaseClient(
                transport: OfficialMetadataTransport(
                    response: response(json: releaseJSON(assetName: "container-installer-unsigned.pkg"))
                )
            )
            _ = try await client.latestStableRelease()
        }
        await assertMetadataFailure(.invalidDigest) {
            let client = AppleOfficialReleaseClient(
                transport: OfficialMetadataTransport(
                    response: response(json: releaseJSON(digest: nil))
                )
            )
            _ = try await client.latestStableRelease()
        }
        await assertMetadataFailure(.invalidAssetSource) {
            let client = AppleOfficialReleaseClient(
                transport: OfficialMetadataTransport(
                    response: response(
                        json: releaseJSON(
                            assetURL: "https://downloads.example.com/container.pkg"
                        )
                    )
                )
            )
            _ = try await client.latestStableRelease()
        }
        await assertMetadataFailure(.metadataTooLarge) {
            let client = AppleOfficialReleaseClient(
                transport: OfficialMetadataTransport(
                    response: response(json: String(repeating: "x", count: 1_048_577))
                )
            )
            _ = try await client.latestStableRelease()
        }
    }

    private func response(
        json: String,
        finalURL: URL = AppleOfficialReleaseClient.latestReleaseURL
    ) -> AppleOfficialMetadataResponse {
        AppleOfficialMetadataResponse(data: Data(json.utf8), finalURL: finalURL)
    }

    private func releaseJSON(
        prerelease: Bool = false,
        draft: Bool = false,
        assetName: String = "container-1.1.0-installer-signed.pkg",
        digest: String? = "sha256:0ca1c42a2269c2557efb1d82b1b38ac553e6a3a3da1b1179c439bcee1e7d6714",
        assetURL: String = "https://github.com/apple/container/releases/download/1.1.0/container-1.1.0-installer-signed.pkg",
        releaseURL: String = "https://github.com/apple/container/releases/tag/1.1.0"
    ) -> String {
        let digestField = digest.map { #", "digest": "\#($0)""# } ?? ""
        return """
        {
          "id": 349799048,
          "tag_name": "1.1.0",
          "name": "1.1.0",
          "draft": \(draft),
          "prerelease": \(prerelease),
          "published_at": "2026-07-06T19:47:13Z",
          "html_url": "\(releaseURL)",
          "assets": [{
            "id": 468443218,
            "name": "\(assetName)",
            "size": 89471042\(digestField),
            "browser_download_url": "\(assetURL)"
          }]
        }
        """
    }
}

private actor OfficialMetadataTransport: AppleOfficialMetadataTransporting {
    let response: AppleOfficialMetadataResponse

    init(response: AppleOfficialMetadataResponse) {
        self.response = response
    }

    func fetch(url: URL, maximumBytes: Int) async throws -> AppleOfficialMetadataResponse {
        response
    }
}

private func assertMetadataFailure(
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
