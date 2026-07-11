import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerMutationRequestTests: XCTestCase {
    func testRequestBindsHostCapabilityAndBaseline() throws {
        let host = makeHost()
        let sampledAt = Date(timeIntervalSince1970: 500)
        let capability = try makeCapability()
        let identity = container(host, sampledAt, capability)

        let request = try RemoteDockerMutationRequest(
            host: host,
            action: .containerStart(identity),
            capabilityVersion: capability,
            baselineSampledAt: sampledAt,
            timeoutSeconds: 30
        )

        XCTAssertEqual(request.hostID, host.id)
        XCTAssertEqual(request.capabilityVersion, capability)
        XCTAssertEqual(request.baselineSampledAt, sampledAt)
        XCTAssertEqual(request.action, .containerStart(identity))
    }

    func testRejectsCrossHostStaleCapabilityAndOptionLikeTarget() throws {
        let host = makeHost()
        let sampledAt = Date(timeIntervalSince1970: 500)
        let capability = try makeCapability()
        let crossHost = RemoteDockerContainerIdentity(
            hostID: UUID(),
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "abc123",
            name: "web"
        )
        XCTAssertThrowsError(
            try request(host, .containerStart(crossHost), capability, sampledAt)
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .hostMismatch) }

        let stale = RemoteDockerContainerIdentity(
            hostID: host.id,
            sampledAt: sampledAt.addingTimeInterval(-1),
            capabilityVersion: capability,
            id: "abc123",
            name: "web"
        )
        XCTAssertThrowsError(
            try request(host, .containerStart(stale), capability, sampledAt)
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .requestStale) }

        let optionLike = RemoteDockerContainerIdentity(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "--all",
            name: "web"
        )
        XCTAssertThrowsError(
            try request(host, .containerStart(optionLike), capability, sampledAt)
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .invalidRequest) }

        var missing = capability
        missing.capabilities.remove(.containerMutations)
        XCTAssertThrowsError(
            try request(
                host,
                .containerStart(container(host, sampledAt, missing)),
                missing,
                sampledAt
            )
        ) {
            XCTAssertEqual(
                $0 as? RemoteDockerFailure,
                .unsupportedCapability(.containerMutations)
            )
        }
    }

    func testExecIsNonInteractiveAndValidatesEveryArgument() throws {
        let host = makeHost()
        let sampledAt = Date(timeIntervalSince1970: 500)
        let capability = try makeCapability()
        let identity = container(host, sampledAt, capability)

        _ = try request(
            host,
            .containerExec(
                identity,
                executable: "printf",
                arguments: ["%s", "hello world"]
            ),
            capability,
            sampledAt
        )

        for invalid in ["", "bad\u{0000}value", String(repeating: "a", count: 4_097)] {
            XCTAssertThrowsError(
                try request(
                    host,
                    .containerExec(
                        identity,
                        executable: "printf",
                        arguments: [invalid]
                    ),
                    capability,
                    sampledAt
                )
            ) { XCTAssertEqual($0 as? RemoteDockerFailure, .invalidRequest) }
        }
    }

    func testImageAndComposeInputsAreBoundedAndHostScoped() throws {
        let host = makeHost()
        let sampledAt = Date(timeIntervalSince1970: 500)
        let capability = try makeCapability()
        let image = RemoteDockerImageIdentity(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "sha256:abc",
            reference: "capsule-fixture:old"
        )
        let project = RemoteDockerComposeProjectIdentity(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            name: "capsule-demo",
            configFiles: ["/srv/capsule/compose.yaml"]
        )

        _ = try request(host, .imageTag(image, target: "capsule-fixture:new"), capability, sampledAt)
        _ = try request(host, .composeUp(project, services: ["web"], forceRecreate: true, removeOrphans: true), capability, sampledAt)

        XCTAssertThrowsError(
            try request(host, .imagePull(reference: "bad reference"), capability, sampledAt)
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .invalidRequest) }
        XCTAssertThrowsError(
            try request(host, .composeStart(project, services: ["--all"]), capability, sampledAt)
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .invalidRequest) }
    }

    private func request(
        _ host: CapsuleCore.Host,
        _ action: RemoteDockerMutationAction,
        _ capability: RemoteDockerCapabilityVersion,
        _ sampledAt: Date
    ) throws -> RemoteDockerMutationRequest {
        try RemoteDockerMutationRequest(
            host: host,
            action: action,
            capabilityVersion: capability,
            baselineSampledAt: sampledAt,
            timeoutSeconds: 30
        )
    }

    private func container(
        _ host: CapsuleCore.Host,
        _ sampledAt: Date,
        _ capability: RemoteDockerCapabilityVersion
    ) -> RemoteDockerContainerIdentity {
        RemoteDockerContainerIdentity(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "abc123",
            name: "web"
        )
    }

    private func makeCapability() throws -> RemoteDockerCapabilityVersion {
        RemoteDockerCapabilityVersion(
            dockerCLI: try .parse("24.0.9"),
            engine: try .parse("24.0.9"),
            apiVersion: "1.43",
            compose: try .parse("2.24.7"),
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
