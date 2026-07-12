import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerDiscoveryIntegrationTests: XCTestCase {
    func testReadOnlyDiscoveryMatchesCLIAndPreservesRuntimeState() async throws {
        guard ProcessInfo.processInfo.environment["CAPSULE_APPLE_DISCOVERY_INTEGRATION"] == "1" else {
            throw XCTSkip("Set CAPSULE_APPLE_DISCOVERY_INTEGRATION=1 for read-only local parity")
        }
        let binaryURL = URL(fileURLWithPath: "/usr/local/bin/container")
        guard FileManager.default.isExecutableFile(atPath: binaryURL.path) else {
            throw XCTSkip("Apple container CLI is not installed")
        }
        let before = try directTruth(binaryURL: binaryURL)

        let snapshot = await AppleContainerCoordinator().discover()

        let after = try directTruth(binaryURL: binaryURL)
        XCTAssertEqual(after, before)
        XCTAssertEqual(snapshot.hostSupport, .supported)
        guard case .installed(let binaryIdentity) = snapshot.binaryState,
              case .installed(let versionInfo) = snapshot.versionState else {
            return XCTFail("Expected installed binary and version")
        }
        XCTAssertEqual(binaryIdentity.executableURL, binaryURL)
        XCTAssertEqual(versionInfo.version, try version(from: before.versionJSON))
        XCTAssertEqual(snapshot.serviceState.state, try serviceState(from: before.statusJSON))
        XCTAssertEqual(
            snapshot.capabilities.values,
            Set(AppleContainerCapability.allCases)
        )
        if snapshot.serviceState.state != .running {
            XCTAssertEqual(
                snapshot.runningResources,
                .notAvailable(.serviceNotRunning)
            )
        }
        print("PASS apple-container-read-only-discovery-parity")
        print("PASS apple-container-runtime-state-unchanged")
    }

    private func directTruth(binaryURL: URL) throws -> DirectTruth {
        DirectTruth(
            versionJSON: try run(binaryURL, ["system", "version", "--format", "json"]),
            statusJSON: try run(
                binaryURL,
                ["system", "status", "--format", "json"],
                allowedExitStatuses: [0, 1]
            ),
            receipt: try run(
                URL(fileURLWithPath: "/usr/sbin/pkgutil"),
                ["--pkg-info", "com.apple.container-installer"]
            )
        )
    }

    private func run(
        _ executableURL: URL,
        _ arguments: [String],
        allowedExitStatuses: Set<Int32> = [0]
    ) throws -> String {
        let process = Process()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = executableURL
        process.arguments = arguments
        process.environment = [:]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = error
        try process.run()
        process.waitUntilExit()
        let standardOutput = output.fileHandleForReading.readDataToEndOfFile()
        let standardError = error.fileHandleForReading.readDataToEndOfFile()
        guard allowedExitStatuses.contains(process.terminationStatus) else {
            throw AppleContainerIntegrationFailure.commandFailed(
                "\(executableURL.path) \(arguments) exited \(process.terminationStatus): "
                    + String(decoding: standardError, as: UTF8.self)
            )
        }
        return String(decoding: standardOutput, as: UTF8.self)
    }

    private func version(from json: String) throws -> AppleContainerVersion {
        guard let array = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]],
              let value = array.first(where: { $0["appName"] as? String == "container" })?["version"] as? String else {
            throw AppleContainerIntegrationFailure.invalidTruth
        }
        return try AppleContainerVersion.parse(value)
    }

    private func serviceState(from json: String) throws -> AppleContainerServiceStateValue {
        guard let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let value = object["status"] as? String else {
            throw AppleContainerIntegrationFailure.invalidTruth
        }
        return switch value {
        case "running": .running
        case "unregistered": .unregistered
        case "stopped": .stopped
        default: .unknown
        }
    }
}

private struct DirectTruth: Equatable {
    let versionJSON: String
    let statusJSON: String
    let receipt: String
}

private enum AppleContainerIntegrationFailure: Error {
    case commandFailed(String)
    case invalidTruth
}
