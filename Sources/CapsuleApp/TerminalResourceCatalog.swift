import CryptoKit
import Foundation
import CapsuleCore

struct TerminalResources {
    let directory: URL
    let runtime: URL
    let stylesheet: URL
    let license: URL
    let page: URL
}

enum TerminalResourceCatalog {
    static let packageName = "@xterm/xterm"
    static let version = "6.0.0"
    static let license = "MIT"
    static let source = "https://registry.npmjs.org/@xterm/xterm/-/xterm-6.0.0.tgz"
    static let tarballIntegrity = "sha512-TQwDdQGtwwDt+2cgKDLn0IRaSxYu1tSUjgKarSDkUM0ZNiSRXFpjxEsvc/Zgc5kq5omJ+V0a8/kIM2WD3sMOYg=="
    static let tarballSHA256 = "908e66e04af6c8dc6b00dd3b54de088e2e81e5ed866284fd6c2fb3c2d1c7a3f6"

    private static let checksums = [
        "xterm.js": "14903579ff54664cd72f8e8699e6961a6272c21863ec1c3b118cdc8af5d4a972",
        "xterm.css": "854a7c0fb70e8b1a083c16797ab827299fb18744f5ad34f227b48337e33293c6",
        "LICENSE.xterm.txt": "b569f629d00f2626a8100df2a1798210535621e42164dfd426a6fe5aac7b0ccd",
        "terminal.html": "3e5645b8b68e1ec7f43a0aaecdc87c22dd1ab2c272f4aa0807fee92fc2e6444c",
        "terminal.css": "d1d96f728efe1ca68b84761a2f1d18f577d16a62402ebd000000ecfd84f79d4c",
        "terminal-bridge.js": "a3e85936055aad03d5535ca750611ab79716b514d7794ea639ae797c7e816253"
    ]

    private struct Metadata: Decodable {
        let package: String
        let version: String
        let license: String
        let source: String
        let tarballIntegrity: String
        let tarballSHA256: String
        let files: [String: String]
    }

    static func verify(bundle: Bundle = .module) throws -> TerminalResources {
        guard let directory = bundle.resourceURL?.appendingPathComponent(
            "Terminal",
            isDirectory: true
        ) else {
            throw CapsuleError.terminalResourceMissing
        }
        let metadataURL = directory.appendingPathComponent(
            "xterm-metadata.json"
        )
        guard let metadataData = try? Data(contentsOf: metadataURL),
              let metadata = try? JSONDecoder().decode(
                Metadata.self,
                from: metadataData
              ),
              metadata.package == packageName,
              metadata.version == version,
              metadata.license == license,
              metadata.source == source,
              metadata.tarballIntegrity == tarballIntegrity,
              metadata.tarballSHA256 == tarballSHA256,
              metadata.files == checksums else {
            throw CapsuleError.terminalResourceIntegrityFailed
        }
        for (name, expected) in checksums {
            let url = directory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url) else {
                throw CapsuleError.terminalResourceMissing
            }
            let actual = SHA256.hash(data: data).map {
                String(format: "%02x", $0)
            }.joined()
            guard actual == expected else {
                throw CapsuleError.terminalResourceIntegrityFailed
            }
        }
        let runtime = directory.appendingPathComponent("xterm.js")
        let stylesheet = directory.appendingPathComponent("xterm.css")
        let licenseURL = directory.appendingPathComponent("LICENSE.xterm.txt")
        let page = directory.appendingPathComponent("terminal.html")
        guard FileManager.default.fileExists(atPath: page.path) else {
            throw CapsuleError.terminalResourceMissing
        }
        return TerminalResources(
            directory: directory,
            runtime: runtime,
            stylesheet: stylesheet,
            license: licenseURL,
            page: page
        )
    }
}
