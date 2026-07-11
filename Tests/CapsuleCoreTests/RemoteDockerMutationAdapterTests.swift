import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerMutationAdapterTests: XCTestCase {
    func testRendersCompleteTypedMutationSurface() throws {
        let fixture = try Fixture()
        let adapter = RemoteDockerAdapter()
        let cases: [(RemoteDockerMutationAction, String)] = [
            (.containerStart(fixture.container), "docker container start 'abc123'"),
            (.containerStop(fixture.container, timeoutSeconds: 15), "docker container stop --time 15 'abc123'"),
            (.containerRestart(fixture.container, timeoutSeconds: 20), "docker container restart --time 20 'abc123'"),
            (.containerKill(fixture.container, signal: "SIGTERM"), "docker container kill --signal 'SIGTERM' 'abc123'"),
            (.containerRemove(fixture.container, force: true, removeVolumes: true), "docker container rm --force --volumes 'abc123'"),
            (.containerExec(fixture.container, executable: "printf", arguments: ["%s", "hello world"]), "docker container exec 'abc123' 'printf' '%s' 'hello world'"),
            (.imagePull(reference: "alpine:3.19"), "docker image pull 'alpine:3.19'"),
            (.imageTag(fixture.image, target: "capsule-fixture:new"), "docker image tag 'sha256:abc' 'capsule-fixture:new'"),
            (.imageRemove(fixture.image, force: true, pruneChildren: false), "docker image rm --force --no-prune 'capsule-fixture:old'"),
            (.imagePrune(allUnused: true), "docker image prune --force --all"),
            (.composePull(fixture.project, services: ["web"]), fixture.prefix + " pull 'web'"),
            (.composeUp(fixture.project, services: ["web"], forceRecreate: true, removeOrphans: true), fixture.prefix + " up --detach --force-recreate --remove-orphans 'web'"),
            (.composeDown(fixture.project, removeVolumes: true, removeOrphans: true), fixture.prefix + " down --volumes --remove-orphans"),
            (.composeStart(fixture.project, services: ["web"]), fixture.prefix + " start 'web'"),
            (.composeStop(fixture.project, services: ["web"], timeoutSeconds: 12), fixture.prefix + " stop --timeout 12 'web'"),
            (.composeRestart(fixture.project, services: ["web"], timeoutSeconds: 12), fixture.prefix + " restart --timeout 12 'web'"),
            (.composeLogs(fixture.project, services: ["web"], tail: 250), fixture.prefix + " logs --tail 250 'web'")
        ]

        for (action, expected) in cases {
            let request = try fixture.request(action)
            let command = try adapter.render(request).command
            XCTAssertEqual(command, expected)
            XCTAssertFalse(command.contains("sudo"), command)
            XCTAssertFalse(command.contains("DOCKER_HOST"), command)
            if case .containerExec = action {
                XCTAssertFalse(command.contains(" -i"), command)
                XCTAssertFalse(command.contains(" -t"), command)
                XCTAssertFalse(command.contains("--interactive"), command)
                XCTAssertFalse(command.contains("--tty"), command)
            }
        }
    }

    func testMutationCapabilityProbesAreTypedAndFailClosed() throws {
        let fixture = try Fixture()
        let adapter = RemoteDockerAdapter()
        let probes: [(RemoteDockerCapability, String, String)] = [
            (
                .containerMutations,
                "printf '__capsule_container_start__\\n'; docker container start --help; printf '__capsule_container_stop__\\n'; docker container stop --help; printf '__capsule_container_restart__\\n'; docker container restart --help; printf '__capsule_container_kill__\\n'; docker container kill --help; printf '__capsule_container_rm__\\n'; docker container rm --help",
                "__capsule_container_start__\nUsage:\n__capsule_container_stop__\n--time\n__capsule_container_restart__\n--time\n__capsule_container_kill__\n--signal\n__capsule_container_rm__\n--force\n--volumes\n"
            ),
            (.containerExec, "docker container exec --help", "Usage: docker container exec [OPTIONS] CONTAINER COMMAND [ARG...]"),
            (
                .imageMutations,
                "printf '__capsule_image_pull__\\n'; docker image pull --help; printf '__capsule_image_tag__\\n'; docker image tag --help; printf '__capsule_image_rm__\\n'; docker image rm --help",
                "__capsule_image_pull__\nUsage:\n__capsule_image_tag__\nSOURCE_IMAGE TARGET_IMAGE\n__capsule_image_rm__\n--force\n--no-prune\n"
            ),
            (.imagePrune, "docker image prune --help", "Options:\n  -a, --all\n  -f, --force\n"),
            (
                .composeMutations,
                "printf '__capsule_compose_pull__\\n'; docker compose pull --help; printf '__capsule_compose_up__\\n'; docker compose up --help; printf '__capsule_compose_down__\\n'; docker compose down --help; printf '__capsule_compose_start__\\n'; docker compose start --help; printf '__capsule_compose_stop__\\n'; docker compose stop --help; printf '__capsule_compose_restart__\\n'; docker compose restart --help",
                "__capsule_compose_pull__\nUsage:\n__capsule_compose_up__\n--detach\n--force-recreate\n--remove-orphans\n__capsule_compose_down__\n--volumes\n--remove-orphans\n__capsule_compose_start__\nUsage:\n__capsule_compose_stop__\n--timeout\n__capsule_compose_restart__\n--timeout\n"
            ),
            (.composeLogs, "docker compose logs --help", "Options:\n  -n, --tail string\n")
        ]

        for (capability, expectedCommand, output) in probes {
            let read = try RemoteDockerReadRequest(
                host: fixture.host,
                operation: .capabilityProbe(capability),
                capabilityVersion: fixture.capability,
                sampledAt: fixture.sampledAt,
                timeoutSeconds: 30
            )
            XCTAssertEqual(try adapter.render(read).command, expectedCommand)
            let parsed = try adapter.parse(
                read,
                result: RemoteCommandResult(
                    requestID: read.id,
                    standardOutput: output,
                    standardError: "",
                    exitStatus: 0,
                    durationMilliseconds: 1
                )
            )
            XCTAssertTrue(parsed.capabilityVersion.capabilities.contains(capability))

            XCTAssertThrowsError(
                try adapter.parse(
                    read,
                    result: RemoteCommandResult(
                        requestID: read.id,
                        standardOutput: "Usage only",
                        standardError: "",
                        exitStatus: 0,
                        durationMilliseconds: 1
                    )
                )
            ) { XCTAssertEqual($0 as? RemoteDockerFailure, .unsupportedOutput) }
        }
    }
}

private struct Fixture {
    let host: CapsuleCore.Host
    let sampledAt = Date(timeIntervalSince1970: 500)
    let capability: RemoteDockerCapabilityVersion
    let container: RemoteDockerContainerIdentity
    let image: RemoteDockerImageIdentity
    let project: RemoteDockerComposeProjectIdentity
    let prefix = "docker compose --project-name 'capsule-demo' --file '/srv/capsule/compose.yaml'"

    init() throws {
        host = CapsuleCore.Host(
            name: "Docker Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: UUID(),
            environment: .development
        )
        capability = RemoteDockerCapabilityVersion(
            dockerCLI: try .parse("24.0.9"),
            engine: try .parse("24.0.9"),
            apiVersion: "1.43",
            compose: try .parse("2.24.7"),
            capabilities: Set(RemoteDockerCapability.allCases)
        )
        container = RemoteDockerContainerIdentity(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "abc123",
            name: "web"
        )
        image = RemoteDockerImageIdentity(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "sha256:abc",
            reference: "capsule-fixture:old"
        )
        project = RemoteDockerComposeProjectIdentity(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            name: "capsule-demo",
            configFiles: ["/srv/capsule/compose.yaml"]
        )
    }

    func request(_ action: RemoteDockerMutationAction) throws -> RemoteDockerMutationRequest {
        try RemoteDockerMutationRequest(
            host: host,
            action: action,
            capabilityVersion: capability,
            baselineSampledAt: sampledAt,
            timeoutSeconds: 30
        )
    }
}
