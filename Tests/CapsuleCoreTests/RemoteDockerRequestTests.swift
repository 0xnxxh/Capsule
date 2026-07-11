import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerRequestTests: XCTestCase {
    func testRequestBindsHostSampleAndCapabilityVersion() throws {
        let host = makeHost()
        let sampledAt = Date(timeIntervalSince1970: 100)
        let capability = RemoteDockerCapabilityVersion(
            dockerCLI: try .parse("24.0.9"),
            engine: try .parse("24.0.9"),
            apiVersion: "1.43",
            compose: try .parse("2.24.7"),
            capabilities: [.imageJSON, .containerJSON]
        )

        let request = try RemoteDockerReadRequest(
            host: host,
            operation: .listImages,
            capabilityVersion: capability,
            sampledAt: sampledAt,
            timeoutSeconds: 30
        )

        XCTAssertEqual(request.hostID, host.id)
        XCTAssertEqual(request.sampledAt, sampledAt)
        XCTAssertEqual(request.capabilityVersion, capability)
        XCTAssertEqual(request.capabilityVersion.schemaVersion, 1)
    }

    func testRequestRejectsCrossHostResourceAndInvalidBounds() throws {
        let host = makeHost()
        let identity = RemoteDockerContainerIdentity(
            hostID: UUID(),
            sampledAt: Date(),
            capabilityVersion: .undetected,
            id: "abc123",
            name: "web"
        )

        XCTAssertThrowsError(
            try RemoteDockerReadRequest(
                host: host,
                operation: .containerLogs(identity, tail: 100),
                timeoutSeconds: 30
            )
        ) { error in
            XCTAssertEqual(error as? RemoteDockerFailure, .hostMismatch)
        }
        XCTAssertThrowsError(
            try RemoteDockerReadRequest(
                host: host,
                operation: .containerLogs(
                    RemoteDockerContainerIdentity(
                        hostID: host.id,
                        sampledAt: Date(),
                        capabilityVersion: .undetected,
                        id: "abc123",
                        name: "web"
                    ),
                    tail: 0
                ),
                timeoutSeconds: 30
            )
        ) { error in
            XCTAssertEqual(error as? RemoteDockerFailure, .invalidRequest)
        }
    }

    func testAdapterRendersOnlyReadCommandsAndQuotesResourceIdentity() throws {
        let host = makeHost()
        let adapter = RemoteDockerAdapter()
        let identity = RemoteDockerContainerIdentity(
            hostID: host.id,
            sampledAt: Date(),
            capabilityVersion: .undetected,
            id: "name'with quote",
            name: "quoted"
        )
        let logs = try RemoteDockerReadRequest(
            host: host,
            operation: .containerLogs(identity, tail: 250),
            timeoutSeconds: 30
        )
        let stats = try RemoteDockerReadRequest(
            host: host,
            operation: .listStats,
            timeoutSeconds: 30
        )

        let clientVersion = try RemoteDockerReadRequest(
            host: host,
            operation: .dockerClientVersion,
            timeoutSeconds: 30
        )

        XCTAssertEqual(
            try adapter.render(clientVersion).command,
            "docker --version"
        )
        XCTAssertEqual(
            try adapter.render(logs).command,
            "docker container logs --tail 250 'name'\"'\"'with quote'"
        )
        XCTAssertTrue(try adapter.render(stats).command.contains("--no-stream"))

        for operation in RemoteDockerReadOperation.fixedRefreshOperations {
            let request = try RemoteDockerReadRequest(
                host: host,
                operation: operation,
                timeoutSeconds: 30
            )
            let command = try adapter.render(request).command
            for forbidden in [" start ", " stop ", " remove ", " pull ", " exec ", " up ", " down "] {
                XCTAssertFalse(command.contains(forbidden), command)
            }
            XCTAssertFalse(command.contains("sudo"), command)
        }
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
