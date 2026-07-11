import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerAdapterTests: XCTestCase {
    func testSemanticVersionAndDiscoveryParsingBuildCapabilityVersion() throws {
        XCTAssertLessThan(
            try RemoteDockerSemanticVersion.parse("v2.24.7"),
            try RemoteDockerSemanticVersion.parse("2.32.4-desktop.1")
        )

        let host = makeHost()
        let adapter = RemoteDockerAdapter()
        let client = try parse(
            adapter: adapter,
            host: host,
            operation: .dockerClientVersion,
            output: "Docker version 24.0.9, build 2936816"
        )
        guard case .dockerClient(let clientInfo) = client.payload else {
            return XCTFail("Expected Docker client")
        }
        XCTAssertEqual(clientInfo.version, try .parse("24.0.9"))
        XCTAssertEqual(client.capabilityVersion.dockerCLI, clientInfo.version)

        let compose = try parse(
            adapter: adapter,
            host: host,
            operation: .composeVersion,
            capability: client.capabilityVersion,
            output: #"{"version":"v2.24.7"}"#
        )
        guard case .compose(let composeInfo) = compose.payload else {
            return XCTFail("Expected Compose info")
        }
        XCTAssertEqual(composeInfo.version, try .parse("2.24.7"))
        XCTAssertEqual(compose.capabilityVersion.compose, composeInfo.version)

        XCTAssertThrowsError(
            try parse(
                adapter: adapter,
                host: host,
                operation: .dockerClientVersion,
                output: "Docker version 23.0.6, build deadbeef"
            )
        ) { error in
            XCTAssertEqual(error as? RemoteDockerFailure, .unsupportedVersion)
        }
        XCTAssertThrowsError(
            try parse(
                adapter: adapter,
                host: host,
                operation: .composeVersion,
                output: #"{"version":"v2.23.3"}"#
            )
        ) { error in
            XCTAssertEqual(error as? RemoteDockerFailure, .unsupportedVersion)
        }
    }

    func testParsesImagesContainersStatsAndComposeProjects() throws {
        let host = makeHost()
        let adapter = RemoteDockerAdapter()
        let capability = makeCapability()

        let images = try parse(
            adapter: adapter,
            host: host,
            operation: .listImages,
            capability: capability,
            output: #"{"ID":"sha256:image","Repository":"nginx","Tag":"1.27","Digest":"sha256:digest","CreatedAt":"2026-01-01 00:00:00 +0000 UTC","Size":"192MB"}"#
        )
        guard case .images(let imageValues) = images.payload else {
            return XCTFail("Expected images")
        }
        XCTAssertEqual(imageValues.first?.hostID, host.id)
        XCTAssertEqual(imageValues.first?.capabilityVersion, capability)
        XCTAssertEqual(imageValues.first?.repository, "nginx")

        let containers = try parse(
            adapter: adapter,
            host: host,
            operation: .listContainers,
            capability: capability,
            output: #"{"ID":"container1","Names":"web-1","Image":"nginx:1.27","Command":"nginx","CreatedAt":"2026-01-01 00:00:00 +0000 UTC","Status":"Up 1 minute","State":"running","Ports":"127.0.0.1:8080->80/tcp","Project":"demo","Service":"web","WorkingDir":"/srv/demo","ConfigFiles":"/srv/demo/compose.yaml"}"#
        )
        guard case .containers(let containerValues) = containers.payload else {
            return XCTFail("Expected containers")
        }
        XCTAssertEqual(containerValues.first?.composeProject, "demo")
        XCTAssertEqual(containerValues.first?.composeService, "web")

        let stats = try parse(
            adapter: adapter,
            host: host,
            operation: .listStats,
            capability: capability,
            output: #"{"Container":"container1","Name":"web-1","CPUPerc":"1.25%","MemUsage":"10MiB / 1GiB","MemPerc":"0.98%","NetIO":"1kB / 2kB","BlockIO":"3kB / 4kB","PIDs":"8"}"#
        )
        guard case .stats(let statValues) = stats.payload else {
            return XCTFail("Expected stats")
        }
        XCTAssertEqual(statValues.first?.cpuPercent, 1.25)
        XCTAssertEqual(statValues.first?.pids, 8)

        let projects = try parse(
            adapter: adapter,
            host: host,
            operation: .listComposeProjects,
            capability: capability,
            output: #"[{"Name":"demo","Status":"running(1)","ConfigFiles":"/srv/demo/compose.yaml"}]"#
        )
        guard case .composeProjects(let projectValues) = projects.payload else {
            return XCTFail("Expected projects")
        }
        XCTAssertEqual(projectValues.first?.name, "demo")
        XCTAssertEqual(projectValues.first?.configFiles, ["/srv/demo/compose.yaml"])
    }

    func testInspectParsesPortsAndConfigSummary() throws {
        let host = makeHost()
        let adapter = RemoteDockerAdapter()
        let capability = makeCapability()
        let identity = RemoteDockerContainerIdentity(
            hostID: host.id,
            sampledAt: Date(timeIntervalSince1970: 100),
            capabilityVersion: capability,
            id: "container1",
            name: "web-1"
        )
        let inspectJSON = #"[{"Id":"container1","Name":"/web-1","Config":{"Image":"nginx:1.27","Labels":{"app":"web"}},"State":{"Status":"running","Running":true},"HostConfig":{"NetworkMode":"bridge"},"NetworkSettings":{"Ports":{"80/tcp":[{"HostIp":"127.0.0.1","HostPort":"8080"}],"443/tcp":null}},"Mounts":[{"Type":"bind","Source":"/srv","Destination":"/usr/share/nginx/html","Mode":"ro","RW":false}]}]"#

        let inspect = try parse(
            adapter: adapter,
            host: host,
            operation: .containerInspect(identity),
            capability: capability,
            output: inspectJSON
        )
        guard case .inspect(let value) = inspect.payload else {
            return XCTFail("Expected inspect")
        }
        XCTAssertEqual(value.id, "container1")
        XCTAssertEqual(value.mounts.first?.destination, "/usr/share/nginx/html")

        let ports = try parse(
            adapter: adapter,
            host: host,
            operation: .containerPorts(identity),
            capability: capability,
            output: inspectJSON
        )
        guard case .ports(let values) = ports.payload else {
            return XCTFail("Expected ports")
        }
        XCTAssertEqual(values.count, 2)
        XCTAssertEqual(values.first { $0.containerPort == 80 }?.hostPort, 8080)
        XCTAssertNil(values.first { $0.containerPort == 443 }?.hostPort)

        let project = RemoteDockerComposeProjectIdentity(
            hostID: host.id,
            sampledAt: Date(timeIntervalSince1970: 100),
            capabilityVersion: capability,
            name: "demo",
            configFiles: ["/srv/demo/compose.yaml"]
        )
        let config = try parse(
            adapter: adapter,
            host: host,
            operation: .composeConfig(project),
            capability: capability,
            output: #"{"name":"demo","services":{"web":{"image":"nginx:1.27"},"worker":{"image":"busybox"}},"networks":{"default":{}},"volumes":{"data":{}}}"#
        )
        guard case .composeConfig(let summary) = config.payload else {
            return XCTFail("Expected config summary")
        }
        XCTAssertEqual(summary.services, ["web", "worker"])
        XCTAssertEqual(summary.networks, ["default"])
        XCTAssertEqual(summary.volumes, ["data"])
    }

    func testRejectsMalformedPartialAndHostMismatchedOutput() throws {
        let host = makeHost()
        let adapter = RemoteDockerAdapter()

        XCTAssertThrowsError(
            try parse(
                adapter: adapter,
                host: host,
                operation: .listImages,
                output: "{\"ID\":\"one\"}\n{\"ID\":"
            )
        ) { error in
            XCTAssertEqual(error as? RemoteDockerFailure, .parserFailure(.images))
        }

        let request = try RemoteDockerReadRequest(
            host: host,
            operation: .listImages,
            timeoutSeconds: 30
        )
        let result = RemoteCommandResult(
            requestID: UUID(),
            standardOutput: "",
            standardError: "",
            exitStatus: 0,
            durationMilliseconds: 1
        )
        XCTAssertThrowsError(try adapter.parse(request, result: result)) { error in
            XCTAssertEqual(error as? RemoteDockerFailure, .requestMismatch)
        }
    }

    private func parse(
        adapter: RemoteDockerAdapter,
        host: CapsuleCore.Host,
        operation: RemoteDockerReadOperation,
        capability: RemoteDockerCapabilityVersion = .undetected,
        output: String
    ) throws -> RemoteDockerReadResult {
        let request = try RemoteDockerReadRequest(
            host: host,
            operation: operation,
            capabilityVersion: capability,
            sampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 30
        )
        return try adapter.parse(
            request,
            result: RemoteCommandResult(
                requestID: request.id,
                standardOutput: output,
                standardError: "",
                exitStatus: 0,
                durationMilliseconds: 1
            ),
            sampledAt: Date(timeIntervalSince1970: 101)
        )
    }

    private func makeCapability() -> RemoteDockerCapabilityVersion {
        RemoteDockerCapabilityVersion(
            dockerCLI: try? .parse("24.0.9"),
            engine: try? .parse("24.0.9"),
            apiVersion: "1.43",
            compose: try? .parse("2.24.7"),
            capabilities: Set(RemoteDockerCapability.allCases)
        )
    }

    private func makeHost() -> CapsuleCore.Host {
        CapsuleCore.Host(
            name: "Docker Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: UUID(),
            environment: .development
        )
    }
}
