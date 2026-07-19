import Foundation
import XCTest
@testable import CapsuleCore

final class LocalProcessRequestTests: XCTestCase {
    func testRequestAcceptsAbsoluteExecutableArgvAndBoundedEnvironment() throws {
        let environment = try LocalProcessEnvironment(values: [
            "HOME": "/tmp/capsule-home",
            "LC_ALL": "C"
        ])
        let policy = try LocalProcessOutputPolicy(
            maximumStandardOutputBytes: 128,
            maximumStandardErrorBytes: 64,
            maximumCombinedOutputBytes: 160
        )

        let request = try LocalProcessRequest(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000501")!,
            executableURL: URL(fileURLWithPath: "/usr/bin/printf"),
            arguments: ["%s", "capsule"],
            environment: environment,
            timeoutSeconds: 2,
            outputPolicy: policy
        )

        XCTAssertEqual(request.executableURL.path, "/usr/bin/printf")
        XCTAssertEqual(request.arguments, ["%s", "capsule"])
        XCTAssertEqual(request.environment.values["HOME"], "/tmp/capsule-home")
        XCTAssertEqual(request.timeoutSeconds, 2)
        XCTAssertEqual(request.outputPolicy, policy)
    }

    func testRequestRejectsRelativeExecutableControlCharactersAndInvalidTimeout() throws {
        XCTAssertThrowsError(
            try LocalProcessRequest(
                executableURL: URL(string: "container")!,
                arguments: [],
                timeoutSeconds: 1
            )
        ) { error in
            XCTAssertEqual(error as? LocalProcessFailure, .invalidRequest)
        }

        XCTAssertThrowsError(
            try LocalProcessRequest(
                executableURL: URL(fileURLWithPath: "/usr/bin/printf"),
                arguments: ["unsafe\nargument"],
                timeoutSeconds: 1
            )
        ) { error in
            XCTAssertEqual(error as? LocalProcessFailure, .invalidRequest)
        }

        XCTAssertThrowsError(
            try LocalProcessRequest(
                executableURL: URL(fileURLWithPath: "/usr/bin/printf"),
                arguments: [],
                timeoutSeconds: 0.01
            )
        ) { error in
            XCTAssertEqual(error as? LocalProcessFailure, .invalidRequest)
        }
    }

    func testEnvironmentRejectsUnapprovedKeysAndOversizedValues() {
        XCTAssertThrowsError(
            try LocalProcessEnvironment(values: ["DYLD_INSERT_LIBRARIES": "/tmp/x"])
        ) { error in
            XCTAssertEqual(error as? LocalProcessFailure, .invalidEnvironment)
        }

        XCTAssertThrowsError(
            try LocalProcessEnvironment(values: ["HOME": String(repeating: "x", count: 4_097)])
        ) { error in
            XCTAssertEqual(error as? LocalProcessFailure, .invalidEnvironment)
        }
    }

    func testSystemEnvironmentKeepsOnlySafeAllowlistedValues() {
        let environment = LocalProcessEnvironment.system(from: [
            "HOME": "/tmp/capsule-home",
            "LANG": "en_US.UTF-8",
            "PATH": "/usr/local/bin",
            "DYLD_INSERT_LIBRARIES": "/tmp/unsafe"
        ])

        XCTAssertEqual(environment.values, [
            "HOME": "/tmp/capsule-home",
            "LANG": "en_US.UTF-8"
        ])
        XCTAssertEqual(
            LocalProcessEnvironment.system(from: ["HOME": "unsafe\nvalue"]),
            .empty
        )
    }

    func testRequestRejectsShellAndCommandLaunchers() {
        for executable in [
            "/bin/sh", "/bin/bash", "/bin/zsh", "/usr/bin/env", "/usr/bin/sudo",
            "/usr/bin/osascript", "/usr/sbin/installer"
        ] {
            XCTAssertThrowsError(
                try LocalProcessRequest(
                    executableURL: URL(fileURLWithPath: executable),
                    arguments: ["-c", "echo unsafe"],
                    timeoutSeconds: 1
                )
            ) { error in
                XCTAssertEqual(error as? LocalProcessFailure, .forbiddenExecutable)
            }
        }
    }

    func testRequestRejectsShellSymlinkWithBenignName() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-local-process-\(UUID().uuidString)")
        let link = root.appendingPathComponent("container")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createSymbolicLink(
            at: link,
            withDestinationURL: URL(fileURLWithPath: "/bin/sh")
        )

        XCTAssertThrowsError(
            try LocalProcessRequest(
                executableURL: link,
                arguments: ["-c", "echo unsafe"],
                timeoutSeconds: 1
            )
        ) { error in
            XCTAssertEqual(error as? LocalProcessFailure, .forbiddenExecutable)
        }
    }

    func testOutputPolicyRejectsInvalidBounds() {
        XCTAssertThrowsError(
            try LocalProcessOutputPolicy(
                maximumStandardOutputBytes: 100,
                maximumStandardErrorBytes: 100,
                maximumCombinedOutputBytes: 99
            )
        ) { error in
            XCTAssertEqual(error as? LocalProcessFailure, .invalidOutputPolicy)
        }
    }
}
