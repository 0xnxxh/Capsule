import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerAdapterTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-fixture/container")
    private let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000502")!

    func testAdapterRendersOnlyTypedReadCommands() throws {
        let adapter = AppleContainerAdapter()

        XCTAssertEqual(
            try adapter.render(request(.systemVersion)).arguments,
            ["system", "version", "--format", "json"]
        )
        XCTAssertEqual(
            try adapter.render(request(.systemStatus)).arguments,
            ["system", "status", "--format", "json"]
        )
        XCTAssertEqual(
            try adapter.render(request(.listRunningContainers)).arguments,
            ["list", "--format", "json"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.containerListJSON))).arguments,
            ["list", "--help"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.systemVersionJSON))).arguments,
            ["system", "version", "--help"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.systemStatusJSON))).arguments,
            ["system", "status", "--help"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.volumeListJSON))).arguments,
            ["volume", "list", "--help"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.volumeInspect))).arguments,
            ["volume", "inspect", "--help"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.networkListJSON))).arguments,
            ["network", "list", "--help"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.networkInspect))).arguments,
            ["network", "inspect", "--help"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.registryListJSON))).arguments,
            ["registry", "list", "--help"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.registryLoginPasswordStdin))).arguments,
            ["registry", "login", "--help"]
        )
        XCTAssertEqual(
            try adapter.render(request(.capability(.registryLogout))).arguments,
            ["registry", "logout", "--help"]
        )
    }

    func testAdapterParsesVersionJSONForSupportedLanes() throws {
        let adapter = AppleContainerAdapter()
        let one = try adapter.parse(
            result(#"[{"appName":"container","buildType":"release","commit":"one","version":"1.0.0"}]"#),
            for: request(.systemVersion)
        )
        let newer = try adapter.parse(
            result(#"[{"appName":"container","buildType":"release","commit":"two","version":"1.1.0"}]"#),
            for: request(.systemVersion)
        )

        guard case .version(let oneInfo) = one,
              case .version(let newerInfo) = newer else {
            return XCTFail("Expected version results")
        }
        XCTAssertEqual(oneInfo.version, try AppleContainerVersion.parse("1.0.0"))
        XCTAssertEqual(oneInfo.buildType, "release")
        XCTAssertEqual(oneInfo.commit, "one")
        XCTAssertLessThan(oneInfo.version, newerInfo.version)
    }

    func testAdapterParsesStoppedAndRunningServiceStatus() throws {
        let adapter = AppleContainerAdapter()
        let stopped = try adapter.parse(
            result(
                #"{"apiServerAppName":"","apiServerBuild":"","apiServerCommit":"","apiServerVersion":"","appRoot":"","installRoot":"","status":"unregistered"}"#,
                status: 1
            ),
            for: request(.systemStatus)
        )
        let running = try adapter.parse(
            result(#"{"apiServerAppName":"container-apiserver","apiServerBuild":"release","apiServerCommit":"abc","apiServerVersion":"1.1.0","appRoot":"/tmp/app","installRoot":"/tmp/install","status":"running"}"#),
            for: request(.systemStatus)
        )

        guard case .service(let stoppedInfo) = stopped,
              case .service(let runningInfo) = running else {
            return XCTFail("Expected service results")
        }
        XCTAssertEqual(stoppedInfo.state, .unregistered)
        XCTAssertEqual(runningInfo.state, .running)
        XCTAssertEqual(runningInfo.apiServerVersion, "1.1.0")
    }

    func testAdapterParsesCapabilitiesAndContainerCount() throws {
        let adapter = AppleContainerAdapter()
        let help = """
        USAGE: container list [--all] [--format <format>]
        --format <format> (values: json, table, yaml, toml)
        """
        let capability = try adapter.parse(
            result(help),
            for: request(.capability(.containerListJSON))
        )
        let containers = try adapter.parse(
            result(#"[{"id":"one"},{"id":"two"}]"#),
            for: request(.listRunningContainers)
        )

        XCTAssertEqual(capability, .capability(.containerListJSON, available: true))
        XCTAssertEqual(containers, .containerCount(2))

        let volumeInspect = try adapter.parse(
            result("USAGE: container volume inspect [--debug] <names> ..."),
            for: request(.capability(.volumeInspect))
        )
        let networkList = try adapter.parse(
            result("USAGE: container network list [--format <format>]\nvalues: json, table"),
            for: request(.capability(.networkListJSON))
        )
        XCTAssertEqual(volumeInspect, .capability(.volumeInspect, available: true))
        XCTAssertEqual(networkList, .capability(.networkListJSON, available: true))

        let registryList = try adapter.parse(
            result("USAGE: container registry list [--format <format>]\nvalues: json, table"),
            for: request(.capability(.registryListJSON))
        )
        let registryLogin = try adapter.parse(
            result("USAGE: container registry login [--password-stdin] [--username <username>]"),
            for: request(.capability(.registryLoginPasswordStdin))
        )
        let registryLogout = try adapter.parse(
            result("USAGE: container registry logout <registry>"),
            for: request(.capability(.registryLogout))
        )
        XCTAssertEqual(registryList, .capability(.registryListJSON, available: true))
        XCTAssertEqual(
            registryLogin,
            .capability(.registryLoginPasswordStdin, available: true)
        )
        XCTAssertEqual(registryLogout, .capability(.registryLogout, available: true))
    }

    func testAdapterRejectsNonZeroMalformedAndUnsupportedVersion() throws {
        let adapter = AppleContainerAdapter()
        XCTAssertThrowsError(
            try adapter.parse(result("", error: "failed", status: 2), for: request(.systemStatus))
        ) { error in
            XCTAssertEqual(
                error as? AppleContainerFailure,
                .commandFailed(.systemStatus, exitStatus: 2)
            )
        }
        XCTAssertThrowsError(
            try adapter.parse(result("not-json"), for: request(.systemVersion))
        ) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .parserFailure(.systemVersion))
        }
        XCTAssertThrowsError(
            try adapter.parse(
                result(#"[{"appName":"container","buildType":"release","commit":"old","version":"0.12.3"}]"#),
                for: request(.systemVersion)
            )
        ) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .unsupportedVersion)
        }
    }

    private func request(_ operation: AppleContainerReadOperation) -> AppleContainerReadRequest {
        try! AppleContainerReadRequest(
            id: requestID,
            executableURL: binaryURL,
            operation: operation,
            timeoutSeconds: 2
        )
    }

    private func result(
        _ output: String,
        error: String = "",
        status: Int32 = 0
    ) -> LocalProcessResult {
        LocalProcessResult(
            requestID: requestID,
            executableURL: binaryURL,
            arguments: [],
            standardOutput: output,
            standardError: error,
            terminationReason: .exit,
            terminationStatus: status,
            durationMilliseconds: 1
        )
    }
}
