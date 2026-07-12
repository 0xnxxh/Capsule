import Foundation

public enum RuntimeUpdateFailure: Error, Equatable, Sendable {
    case invalidMetadataSource
    case metadataTooLarge
    case invalidMetadata
    case invalidRelease
    case signedAssetMissing
    case invalidAssetSource
    case invalidDigest
    case invalidRequest
    case updateNotAvailable
    case confirmationRequired
    case confirmationMismatch
    case planExpired
    case stateDrift
    case serviceMustBeStopped
    case receiptInvalid
    case downloadFailed
    case artifactSizeMismatch
    case digestMismatch
    case packageSignatureInvalid
    case installerHandoffFailed
    case verificationFailed
    case cancelled
}

public struct AppleOfficialMetadataResponse: Equatable, Sendable {
    public let data: Data
    public let finalURL: URL

    public init(data: Data, finalURL: URL) {
        self.data = data
        self.finalURL = finalURL
    }
}

public protocol AppleOfficialMetadataTransporting: Sendable {
    func fetch(url: URL, maximumBytes: Int) async throws -> AppleOfficialMetadataResponse
}

public struct AppleOfficialInstallerAsset: Equatable, Sendable {
    public let id: Int
    public let name: String
    public let sizeBytes: Int64
    public let sha256: String
    public let downloadURL: URL

    public init(
        id: Int,
        name: String,
        sizeBytes: Int64,
        sha256: String,
        downloadURL: URL
    ) {
        self.id = id
        self.name = name
        self.sizeBytes = sizeBytes
        self.sha256 = sha256
        self.downloadURL = downloadURL
    }
}

public struct AppleOfficialRelease: Equatable, Sendable {
    public let id: Int
    public let repository: String
    public let version: AppleContainerVersion
    public let publishedAt: Date
    public let releaseURL: URL
    public let asset: AppleOfficialInstallerAsset
    public let fetchedAt: Date

    public init(
        id: Int,
        repository: String,
        version: AppleContainerVersion,
        publishedAt: Date,
        releaseURL: URL,
        asset: AppleOfficialInstallerAsset,
        fetchedAt: Date
    ) {
        self.id = id
        self.repository = repository
        self.version = version
        self.publishedAt = publishedAt
        self.releaseURL = releaseURL
        self.asset = asset
        self.fetchedAt = fetchedAt
    }
}

public actor URLSessionAppleOfficialMetadataTransport: AppleOfficialMetadataTransporting {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetch(
        url: URL,
        maximumBytes: Int
    ) async throws -> AppleOfficialMetadataResponse {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Task.isCancelled { throw RuntimeUpdateFailure.cancelled }
            throw RuntimeUpdateFailure.invalidMetadata
        }
        guard data.count <= maximumBytes,
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let finalURL = http.url else {
            if data.count > maximumBytes { throw RuntimeUpdateFailure.metadataTooLarge }
            throw RuntimeUpdateFailure.invalidMetadata
        }
        return AppleOfficialMetadataResponse(data: data, finalURL: finalURL)
    }
}

public struct AppleOfficialReleaseClient: Sendable {
    public static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/apple/container/releases/latest"
    )!
    public static let maximumMetadataBytes = 1 * 1_024 * 1_024
    public static let maximumInstallerBytes: Int64 = 512 * 1_024 * 1_024

    private let transport: any AppleOfficialMetadataTransporting
    private let now: @Sendable () -> Date

    public init(
        transport: any AppleOfficialMetadataTransporting = URLSessionAppleOfficialMetadataTransport(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.transport = transport
        self.now = now
    }

    public func latestStableRelease() async throws -> AppleOfficialRelease {
        let response = try await transport.fetch(
            url: Self.latestReleaseURL,
            maximumBytes: Self.maximumMetadataBytes
        )
        guard response.data.count <= Self.maximumMetadataBytes else {
            throw RuntimeUpdateFailure.metadataTooLarge
        }
        try validateMetadataURL(response.finalURL)
        return try decode(response.data)
    }

    private func decode(_ data: Data) throws -> AppleOfficialRelease {
        let release: ReleasePayload
        do {
            release = try JSONDecoder.github.decode(ReleasePayload.self, from: data)
        } catch {
            throw RuntimeUpdateFailure.invalidMetadata
        }
        guard !release.draft, !release.prerelease,
              let version = try? AppleContainerVersion.parse(release.tagName),
              version >= AppleContainerVersion(major: 1, minor: 0, patch: 0),
              isOfficialReleaseURL(release.htmlURL, version: release.tagName) else {
            throw RuntimeUpdateFailure.invalidRelease
        }
        let asset = try validatedAsset(release.assets, version: release.tagName)
        return AppleOfficialRelease(
            id: release.id,
            repository: "apple/container",
            version: version,
            publishedAt: release.publishedAt,
            releaseURL: release.htmlURL,
            asset: asset,
            fetchedAt: now()
        )
    }

    private func validatedAsset(
        _ assets: [AssetPayload],
        version: String
    ) throws -> AppleOfficialInstallerAsset {
        let allowedNames = [
            "container-\(version)-installer-signed.pkg",
            "container-installer-signed.pkg"
        ]
        guard let asset = assets.first(where: { allowedNames.contains($0.name) }) else {
            throw RuntimeUpdateFailure.signedAssetMissing
        }
        guard asset.size > 0, asset.size <= Self.maximumInstallerBytes else {
            throw RuntimeUpdateFailure.invalidRelease
        }
        guard isOfficialAssetURL(asset.browserDownloadURL, version: version, name: asset.name) else {
            throw RuntimeUpdateFailure.invalidAssetSource
        }
        guard let digest = asset.digest,
              digest.hasPrefix("sha256:"),
              digest.dropFirst(7).count == 64,
              digest.dropFirst(7).allSatisfy({ $0.isHexDigit }) else {
            throw RuntimeUpdateFailure.invalidDigest
        }
        return AppleOfficialInstallerAsset(
            id: asset.id,
            name: asset.name,
            sizeBytes: asset.size,
            sha256: String(digest.dropFirst(7)).lowercased(),
            downloadURL: asset.browserDownloadURL
        )
    }

    private func validateMetadataURL(_ url: URL) throws {
        guard url.scheme == "https",
              url.host == "api.github.com",
              url.path == "/repos/apple/container/releases/latest" else {
            throw RuntimeUpdateFailure.invalidMetadataSource
        }
    }

    private func isOfficialReleaseURL(_ url: URL, version: String) -> Bool {
        url.scheme == "https"
            && url.host == "github.com"
            && url.path == "/apple/container/releases/tag/\(version)"
            && url.query == nil
            && url.fragment == nil
    }

    private func isOfficialAssetURL(_ url: URL, version: String, name: String) -> Bool {
        url.scheme == "https"
            && url.host == "github.com"
            && url.path == "/apple/container/releases/download/\(version)/\(name)"
            && url.query == nil
            && url.fragment == nil
    }
}

private struct ReleasePayload: Decodable {
    let id: Int
    let tagName: String
    let draft: Bool
    let prerelease: Bool
    let publishedAt: Date
    let htmlURL: URL
    let assets: [AssetPayload]

    enum CodingKeys: String, CodingKey {
        case id
        case tagName = "tag_name"
        case draft
        case prerelease
        case publishedAt = "published_at"
        case htmlURL = "html_url"
        case assets
    }
}

private struct AssetPayload: Decodable {
    let id: Int
    let name: String
    let size: Int64
    let digest: String?
    let browserDownloadURL: URL

    enum CodingKeys: String, CodingKey {
        case id, name, size, digest
        case browserDownloadURL = "browser_download_url"
    }
}

private extension JSONDecoder {
    static var github: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
