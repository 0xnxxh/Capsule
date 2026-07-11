import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerIntegrationTests: XCTestCase {
    func testDiscoveryReadParityAndOnDemandReads() async throws {
        let environment = try RemoteDockerIntegrationEnvironment.load()
        let context = try await RemoteDockerIntegrationContext.make(
            environment: environment,
            username: "capsule"
        )
        let service = RemoteDockerService()
        let coordinator = RemoteDockerCoordinator(
            store: context.store,
            vault: context.vault,
            executor: service
        )
        let sampledAt = Date()
        let refresh = try RemoteDockerRefreshRequest(
            host: context.host,
            sampledAt: sampledAt,
            timeoutSeconds: 30
        )
        let outcome = try await coordinator.refresh(request: refresh)
        guard case .success(let snapshot, _) = outcome.state else {
            XCTFail("Expected a successful Docker snapshot: \(outcome)")
            return
        }

        XCTAssertEqual(snapshot.hostID, context.host.id)
        XCTAssertEqual(snapshot.sampledAt, sampledAt)
        XCTAssertEqual(
            snapshot.capabilityVersion.dockerCLI,
            environment.expectedDockerVersion
        )
        XCTAssertEqual(
            snapshot.capabilityVersion.engine,
            environment.expectedDockerVersion
        )
        XCTAssertEqual(
            snapshot.capabilityVersion.compose,
            environment.expectedComposeVersion
        )
        XCTAssertEqual(
            snapshot.capabilityVersion.capabilities,
            Set(RemoteDockerCapability.allCases)
        )
        try assertBoundResources(snapshot, hostID: context.host.id)

        let cli = RemoteCommandService()
        let cliImages = try await cliLines(
            "docker image ls --all --no-trunc --format '{{.ID}}'",
            context: context,
            service: cli
        )
        let cliContainers = try await cliLines(
            "docker container ls --all --no-trunc --format '{{.ID}}'",
            context: context,
            service: cli
        )
        let cliProjects = try await cliProjectNames(context: context, service: cli)
        XCTAssertEqual(Set(snapshot.images.map(\.id)), Set(cliImages))
        XCTAssertEqual(Set(snapshot.containers.map(\.id)), Set(cliContainers))
        XCTAssertEqual(Set(snapshot.composeProjects.map(\.name)), cliProjects)

        let logContainer = try XCTUnwrap(
            snapshot.containers.first {
                $0.name == "\(environment.prefix)-log"
            }
        )
        guard case .logs(let logs) = try await readPayload(
            .containerLogs(logContainer.identity, tail: 100),
            snapshot: snapshot,
            context: context,
            coordinator: coordinator
        ) else {
            XCTFail("Expected container logs")
            return
        }
        XCTAssertTrue(
            logs.standardOutput.contains("\(environment.prefix)-log-stdout")
        )
        XCTAssertTrue(
            logs.standardError.contains("\(environment.prefix)-log-stderr")
        )

        let running = try XCTUnwrap(
            snapshot.containers.first {
                $0.name == "\(environment.prefix)-running"
            }
        )
        guard case .inspect(let inspect) = try await readPayload(
            .containerInspect(running.identity),
            snapshot: snapshot,
            context: context,
            coordinator: coordinator
        ) else {
            XCTFail("Expected inspect result")
            return
        }
        XCTAssertEqual(inspect.id, running.id)
        XCTAssertEqual(inspect.name, running.name)
        XCTAssertTrue(inspect.running)

        guard case .ports(let ports) = try await readPayload(
            .containerPorts(running.identity),
            snapshot: snapshot,
            context: context,
            coordinator: coordinator
        ) else {
            XCTFail("Expected port result")
            return
        }
        XCTAssertTrue(ports.contains { $0.containerPort == 8081 })

        let project = try XCTUnwrap(
            snapshot.composeProjects.first {
                $0.name == environment.projectName
            }
        )
        guard case .composeConfig(let config) = try await readPayload(
            .composeConfig(project.identity),
            snapshot: snapshot,
            context: context,
            coordinator: coordinator
        ) else {
            XCTFail("Expected Compose config")
            return
        }
        XCTAssertEqual(config.projectName, environment.projectName)
        XCTAssertEqual(Set(config.services), ["web", "worker", "broken"])
        XCTAssertFalse(snapshot.stats.isEmpty)
        let coordinatorActivity = await coordinator.activity()
        XCTAssertEqual(coordinatorActivity.activeOperations, 0)
        await assertNoActiveResources(service)
        await assertNoActiveResources(cli)
        print("PASS remote-docker-cli-parity-\(environment.lane)")
    }

    func testFailureClassificationAndCleanup() async throws {
        let environment = try RemoteDockerIntegrationEnvironment.load()
        let service = RemoteDockerService()

        try await assertFailure(
            .binaryMissing,
            operation: .dockerClientVersion,
            host: environment.host(username: "capsule", port: environment.basePort),
            environment: environment,
            service: service
        )
        try await assertFailure(
            .daemonUnavailable,
            operation: .dockerServerVersion,
            host: environment.host(username: "capsule", port: environment.stoppedPort),
            environment: environment,
            service: service
        )
        try await assertFailure(
            .permissionDenied,
            operation: .dockerServerVersion,
            host: environment.host(username: "denied"),
            environment: environment,
            service: service
        )
        try await assertFailure(
            .unsupportedVersion,
            operation: .dockerClientVersion,
            host: environment.host(username: "oldversion"),
            environment: environment,
            service: service
        )
        try await assertFailure(
            .unsupportedOutput,
            operation: .capabilityProbe(.imageJSON),
            host: environment.host(username: "unsupported"),
            environment: environment,
            service: service
        )
        try await assertFailure(
            .parserFailure(.images),
            operation: .listImages,
            host: environment.host(username: "malformed"),
            environment: environment,
            service: service
        )
        try await assertFailure(
            .composeUnavailable,
            operation: .composeVersion,
            host: environment.host(username: "nocompose"),
            environment: environment,
            service: service
        )

        let host = environment.host(username: "capsule")
        let knownHost = try await captureKnownHost(
            host: host,
            credential: .password(environment.password),
            service: service
        )
        await assertFailure(
            .ssh(.authenticationFailed),
            request: try request(.dockerClientVersion, host: host),
            credential: .password(Data("known-wrong-password".utf8)),
            knownHost: knownHost,
            service: service
        )
        await assertNoActiveResources(service)
        print("PASS remote-docker-failure-categories-\(environment.lane)")
    }

    func testTimeoutCancellationLargeOutputAndCleanup() async throws {
        let environment = try RemoteDockerIntegrationEnvironment.load()
        let service = RemoteDockerService()
        let slowHost = environment.host(username: "slow")
        let slowKnownHost = try await captureKnownHost(
            host: slowHost,
            credential: .password(environment.password),
            service: service
        )

        await assertFailure(
            .ssh(.operationTimedOut),
            request: try request(
                .dockerClientVersion,
                host: slowHost,
                timeoutSeconds: 1
            ),
            credential: .password(environment.password),
            knownHost: slowKnownHost,
            service: service
        )

        let cancellationRequest = try request(
            .dockerClientVersion,
            host: slowHost,
            timeoutSeconds: 60
        )
        let operation = Task {
            try await service.execute(
                request: cancellationRequest,
                credential: .password(environment.password),
                knownHost: slowKnownHost
            )
        }
        try await waitForSession(service)
        await service.cancel(requestID: cancellationRequest.id)
        do {
            _ = try await operation.value
            XCTFail("Expected active Docker read cancellation")
        } catch {
            XCTAssertEqual(
                error as? RemoteDockerFailure,
                .ssh(.operationCancelled)
            )
        }
        await assertNoActiveResources(service)

        let host = environment.host(username: "capsule")
        let knownHost = try await captureKnownHost(
            host: host,
            credential: .password(environment.password),
            service: service
        )
        let identity = RemoteDockerContainerIdentity(
            hostID: host.id,
            sampledAt: Date(),
            capabilityVersion: .undetected,
            id: "\(environment.prefix)-large-log",
            name: "\(environment.prefix)-large-log"
        )
        await assertFailure(
            .ssh(.remoteCommandOutputLimitExceeded(.standardOutput)),
            request: try request(
                .containerLogs(identity, tail: 10_000),
                host: host,
                timeoutSeconds: 30
            ),
            credential: .password(environment.password),
            knownHost: knownHost,
            service: service
        )
        print("PASS remote-docker-timeout-cancel-limit-cleanup-\(environment.lane)")
    }

    func testProtectedKeyAuthenticationReadsDockerVersion() async throws {
        let environment = try RemoteDockerIntegrationEnvironment.load()
        let service = RemoteDockerService()
        let host = environment.host(username: "capsule")
        let credential = CredentialSecret.privateKey(
            environment.protectedPrivateKey,
            savedPassphrase: nil
        )
        let knownHost = try await captureKnownHost(
            host: host,
            credential: credential,
            passphrase: environment.passphrase,
            service: service
        )
        let result = try await service.execute(
            request: try request(.dockerClientVersion, host: host),
            credential: credential,
            unsavedPassphrase: environment.passphrase,
            knownHost: knownHost
        )
        guard case .dockerClient(let client) = result.payload else {
            XCTFail("Expected Docker client discovery")
            return
        }
        XCTAssertEqual(client.version, environment.expectedDockerVersion)
        await assertNoActiveResources(service)
        print("PASS remote-docker-protected-key-\(environment.lane)")
    }
}

private extension RemoteDockerIntegrationTests {
    func request(
        _ operation: RemoteDockerReadOperation,
        host: CapsuleCore.Host,
        timeoutSeconds: Int = 10
    ) throws -> RemoteDockerReadRequest {
        try RemoteDockerReadRequest(
            host: host,
            operation: operation,
            sampledAt: Date(),
            timeoutSeconds: timeoutSeconds
        )
    }

    func captureKnownHost(
        host: CapsuleCore.Host,
        credential: CredentialSecret,
        passphrase: Data? = nil,
        service: RemoteDockerService
    ) async throws -> KnownHostRecord {
        do {
            _ = try await service.execute(
                request: try request(.dockerClientVersion, host: host),
                credential: credential,
                unsavedPassphrase: passphrase,
                knownHost: nil
            )
            XCTFail("Expected trust-required result")
            throw RemoteDockerFailure.ssh(.connectionFailed(.knownHost))
        } catch let RemoteDockerFailure.ssh(.trustRequired(presentation)) {
            await assertNoActiveResources(service)
            return KnownHostRecord(
                hostID: host.id,
                algorithm: presentation.algorithm,
                openSSHKey: presentation.openSSHKey,
                fingerprint: presentation.fingerprint
            )
        }
    }

    func assertFailure(
        _ expected: RemoteDockerFailure,
        operation: RemoteDockerReadOperation,
        host: CapsuleCore.Host,
        environment: RemoteDockerIntegrationEnvironment,
        service: RemoteDockerService
    ) async throws {
        let knownHost: KnownHostRecord
        do {
            knownHost = try await captureKnownHost(
                host: host,
                credential: .password(environment.password),
                service: service
            )
        } catch {
            XCTFail(
                "Trust capture failed for \(host.username)@\(host.hostname):\(host.port): \(error)"
            )
            throw error
        }
        await assertFailure(
            expected,
            request: try request(operation, host: host),
            credential: .password(environment.password),
            knownHost: knownHost,
            service: service
        )
    }

    func assertFailure(
        _ expected: RemoteDockerFailure,
        request: RemoteDockerReadRequest,
        credential: CredentialSecret,
        knownHost: KnownHostRecord?,
        service: RemoteDockerService
    ) async {
        do {
            _ = try await service.execute(
                request: request,
                credential: credential,
                knownHost: knownHost
            )
            XCTFail("Expected \(expected)")
        } catch {
            XCTAssertEqual(error as? RemoteDockerFailure, expected)
        }
        await assertNoActiveResources(service)
    }

    func waitForSession(_ service: RemoteDockerService) async throws {
        for _ in 0..<100 {
            if await service.activity().sessionChannels == 1 { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Docker SSH session did not become active")
    }

    func assertNoActiveResources(
        _ service: RemoteDockerService,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 0, file: file, line: line)
        XCTAssertEqual(activity.transportChannels, 0, file: file, line: line)
        XCTAssertEqual(activity.sessionChannels, 0, file: file, line: line)
    }

    func assertNoActiveResources(
        _ service: RemoteCommandService,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 0, file: file, line: line)
        XCTAssertEqual(activity.transportChannels, 0, file: file, line: line)
        XCTAssertEqual(activity.sessionChannels, 0, file: file, line: line)
    }

    func readPayload(
        _ operation: RemoteDockerReadOperation,
        snapshot: RemoteDockerSnapshot,
        context: RemoteDockerIntegrationContext,
        coordinator: RemoteDockerCoordinator
    ) async throws -> RemoteDockerReadPayload {
        let request = try RemoteDockerReadRequest(
            host: context.host,
            operation: operation,
            capabilityVersion: snapshot.capabilityVersion,
            sampledAt: Date(),
            timeoutSeconds: 30
        )
        let outcome = try await coordinator.read(request: request)
        guard case .succeeded(let result) = outcome.terminal else {
            XCTFail("Expected on-demand read success: \(outcome)")
            throw RemoteDockerFailure.requestMismatch
        }
        return result.payload
    }

    func assertBoundResources(
        _ snapshot: RemoteDockerSnapshot,
        hostID: UUID
    ) throws {
        XCTAssertTrue(snapshot.images.allSatisfy {
            $0.hostID == hostID && $0.sampledAt == snapshot.sampledAt
                && $0.capabilityVersion == snapshot.capabilityVersion
        })
        XCTAssertTrue(snapshot.containers.allSatisfy {
            $0.hostID == hostID && $0.sampledAt == snapshot.sampledAt
                && $0.capabilityVersion == snapshot.capabilityVersion
        })
        XCTAssertTrue(snapshot.stats.allSatisfy {
            $0.hostID == hostID && $0.sampledAt == snapshot.sampledAt
                && $0.capabilityVersion == snapshot.capabilityVersion
        })
        XCTAssertTrue(snapshot.composeProjects.allSatisfy {
            $0.hostID == hostID && $0.sampledAt == snapshot.sampledAt
                && $0.capabilityVersion == snapshot.capabilityVersion
        })
    }

}
