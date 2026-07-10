import Foundation

public struct ApplicationPaths: Equatable, Sendable {
    public var dataDirectory: URL
    public var metadataURL: URL
    public var vaultURL: URL

    public init(dataDirectory: URL) {
        self.dataDirectory = dataDirectory
        metadataURL = dataDirectory.appendingPathComponent("metadata.json")
        vaultURL = dataDirectory.appendingPathComponent("credentials.vault")
    }

    public static func current(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) throws -> ApplicationPaths {
        if let override = environment["HOSTLIGHT_DATA_DIR"], !override.isEmpty {
            return ApplicationPaths(dataDirectory: URL(fileURLWithPath: override, isDirectory: true))
        }
        guard let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw HostlightError.storageWriteFailed
        }
        return ApplicationPaths(dataDirectory: applicationSupport.appendingPathComponent("Hostlight"))
    }
}
