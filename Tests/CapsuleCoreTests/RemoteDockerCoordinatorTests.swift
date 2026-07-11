import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerCoordinatorTests: XCTestCase {
    func testRefreshAggregatesCapabilityAndResourcesWithOneRequestIdentity() async throws {
        let fixture = try await RemoteDockerCoordinatorFixture()
        let executor = SuccessfulRemoteDockerExecutor(hostID: fixture.host.id)
        let coordinator = RemoteDockerCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )
        let request = try RemoteDockerRefreshRequest(
            host: fixture.host,
            sampledAt: Date(timeIntervalSince1970: 500),
            timeoutSeconds: 30
        )

        let outcome = try await coordinator.refresh(request: request)

        guard case .success(let snapshot, let attemptedAt) = outcome.state else {
            return XCTFail("Expected successful state")
        }
        XCTAssertEqual(snapshot.hostID, fixture.host.id)
        XCTAssertEqual(snapshot.sampledAt, request.sampledAt)
        XCTAssertEqual(attemptedAt, request.sampledAt)
        XCTAssertEqual(snapshot.images.count, 1)
        XCTAssertEqual(snapshot.containers.count, 1)
        XCTAssertEqual(snapshot.stats.count, 1)
        XCTAssertEqual(snapshot.composeProjects.count, 1)
        XCTAssertEqual(snapshot.composeServices.count, 1)
        XCTAssertEqual(snapshot.composeContainers.count, 1)
        XCTAssertEqual(snapshot.composeAvailability, .available(try .parse("2.24.7")))
        XCTAssertEqual(
            snapshot.capabilityVersion.capabilities,
            Set(RemoteDockerCapability.allCases)
        )
        let requests = await executor.requests()
        XCTAssertTrue(requests.allSatisfy { $0.id == request.id })
        XCTAssertTrue(requests.allSatisfy { $0.hostID == fixture.host.id })
        XCTAssertEqual(requests.last?.capabilityVersion, snapshot.capabilityVersion)
        XCTAssertFalse(outcome.auditPersistenceFailed)
    }

    func testComposeUnavailableStillReturnsDockerSnapshot() async throws {
        let fixture = try await RemoteDockerCoordinatorFixture()
        let executor = SuccessfulRemoteDockerExecutor(
            hostID: fixture.host.id,
            composeUnavailable: true
        )
        let coordinator = RemoteDockerCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )
        let request = try RemoteDockerRefreshRequest(
            host: fixture.host,
            sampledAt: Date(timeIntervalSince1970: 600),
            timeoutSeconds: 30
        )

        let outcome = try await coordinator.refresh(request: request)

        guard case .success(let snapshot, _) = outcome.state else {
            return XCTFail("Expected Docker success")
        }
        XCTAssertEqual(
            snapshot.composeAvailability,
            .unavailable(.composeUnavailable)
        )
        XCTAssertTrue(snapshot.composeProjects.isEmpty)
        let requests = await executor.requests()
        XCTAssertFalse(requests.contains { operation in
            if case .listComposeProjects = operation.operation { return true }
            return false
        })
    }

    func testUnsupportedMutationCapabilityDoesNotBreakReadSnapshot() async throws {
        let fixture = try await RemoteDockerCoordinatorFixture()
        let executor = SuccessfulRemoteDockerExecutor(hostID: fixture.host.id)
        await executor.setFailure(
            .unsupportedOutput,
            operation: .capabilityProbe(.containerMutations)
        )
        let coordinator = RemoteDockerCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )

        let outcome = try await coordinator.refresh(
            request: RemoteDockerRefreshRequest(
                host: fixture.host,
                sampledAt: Date(timeIntervalSince1970: 650),
                timeoutSeconds: 30
            )
        )

        let snapshot = try XCTUnwrap(outcome.state.lastSuccess)
        XCTAssertEqual(snapshot.images.count, 1)
        XCTAssertEqual(snapshot.containers.count, 1)
        XCTAssertFalse(
            snapshot.capabilityVersion.capabilities.contains(
                .containerMutations
            )
        )
        XCTAssertTrue(
            snapshot.capabilityVersion.capabilities.contains(.containerJSON)
        )
    }

    func testHostDriftBlocksBeforeCredentialAuditOrExecution() async throws {
        let fixture = try await RemoteDockerCoordinatorFixture()
        let executor = SuccessfulRemoteDockerExecutor(hostID: fixture.host.id)
        let coordinator = RemoteDockerCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )
        let request = try RemoteDockerRefreshRequest(
            host: fixture.host,
            sampledAt: Date(),
            timeoutSeconds: 30
        )
        var changed = fixture.host
        changed.name = "Changed after request"
        try await fixture.store.updateHost(changed)

        await assertRemoteDockerFailure(.requestStale) {
            _ = try await coordinator.refresh(request: request)
        }

        let requests = await executor.requests()
        XCTAssertEqual(requests.count, 0)
        let document = await fixture.store.currentDocument()
        XCTAssertFalse(document.auditRecords.contains { $0.kind == .remoteDockerReadStarted })
    }

    func testFailurePreservesLastSuccessAndCancellationPreservesState() async throws {
        let fixture = try await RemoteDockerCoordinatorFixture()
        let executor = SuccessfulRemoteDockerExecutor(hostID: fixture.host.id)
        let coordinator = RemoteDockerCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )
        let first = try RemoteDockerRefreshRequest(
            host: fixture.host,
            sampledAt: Date(timeIntervalSince1970: 700),
            timeoutSeconds: 30
        )
        _ = try await coordinator.refresh(request: first)
        let previous = await coordinator.state(for: fixture.host.id)

        await executor.setFailure(.daemonUnavailable, operation: .dockerServerVersion)
        let second = try RemoteDockerRefreshRequest(
            host: fixture.host,
            sampledAt: Date(timeIntervalSince1970: 800),
            timeoutSeconds: 30
        )
        let failed = try await coordinator.refresh(request: second)
        guard case .failure(
            let lastSuccess,
            let attemptedAt,
            let capability,
            let failure
        ) = failed.state else {
            return XCTFail("Expected failed state")
        }
        XCTAssertEqual(failed.requestID, second.id)
        XCTAssertEqual(failed.hostID, fixture.host.id)
        XCTAssertEqual(failed.sampledAt, second.sampledAt)
        XCTAssertEqual(failed.capabilityVersion, capability)
        XCTAssertEqual(capability.dockerCLI, try .parse("24.0.9"))
        XCTAssertEqual(lastSuccess, previous.lastSuccess)
        XCTAssertEqual(attemptedAt, second.sampledAt)
        XCTAssertEqual(failure, .daemonUnavailable)

        await executor.setFailure(.ssh(.operationCancelled), operation: .dockerClientVersion)
        let third = try RemoteDockerRefreshRequest(
            host: fixture.host,
            sampledAt: Date(timeIntervalSince1970: 900),
            timeoutSeconds: 30
        )
        let cancelled = try await coordinator.refresh(request: third)
        XCTAssertEqual(cancelled.state, failed.state)
        let retained = await coordinator.state(for: fixture.host.id)
        XCTAssertEqual(retained, failed.state)
        let document = await fixture.store.currentDocument()
        let terminalAudit = try XCTUnwrap(document.auditRecords.last)
        XCTAssertEqual(terminalAudit.kind, .remoteDockerReadFailed)
        XCTAssertEqual(terminalAudit.outcome, .cancelled)
        XCTAssertEqual(terminalAudit.details["failureCode"], "operation_cancelled")
    }

    func testOnDemandReadRequiresCurrentHostAndCapability() async throws {
        let fixture = try await RemoteDockerCoordinatorFixture()
        let executor = SuccessfulRemoteDockerExecutor(hostID: fixture.host.id)
        let coordinator = RemoteDockerCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )
        let refresh = try RemoteDockerRefreshRequest(
            host: fixture.host,
            sampledAt: Date(timeIntervalSince1970: 1_000),
            timeoutSeconds: 30
        )
        let outcome = try await coordinator.refresh(request: refresh)
        let snapshot = try XCTUnwrap(outcome.state.lastSuccess)
        let identity = RemoteDockerContainerIdentity(
            hostID: fixture.host.id,
            sampledAt: snapshot.sampledAt,
            capabilityVersion: snapshot.capabilityVersion,
            id: "container1",
            name: "web-1"
        )
        let detail = try RemoteDockerReadRequest(
            host: fixture.host,
            operation: .containerLogs(identity, tail: 100),
            capabilityVersion: snapshot.capabilityVersion,
            sampledAt: Date(timeIntervalSince1970: 1_001),
            timeoutSeconds: 30
        )

        let detailOutcome = try await coordinator.read(request: detail)
        guard case .succeeded(let result) = detailOutcome.terminal,
              case .logs(let logs) = result.payload else {
            return XCTFail("Expected logs")
        }
        XCTAssertFalse(detailOutcome.auditPersistenceFailed)
        XCTAssertEqual(detailOutcome.requestID, detail.id)
        XCTAssertEqual(detailOutcome.hostID, fixture.host.id)
        XCTAssertEqual(detailOutcome.sampledAt, detail.sampledAt)
        XCTAssertEqual(
            detailOutcome.capabilityVersion,
            snapshot.capabilityVersion
        )
        XCTAssertEqual(logs.hostID, fixture.host.id)
        XCTAssertEqual(logs.capabilityVersion, snapshot.capabilityVersion)

        var staleCapability = snapshot.capabilityVersion
        staleCapability.apiVersion = "0.0"
        let staleIdentity = RemoteDockerContainerIdentity(
            hostID: fixture.host.id,
            sampledAt: snapshot.sampledAt,
            capabilityVersion: staleCapability,
            id: "container1",
            name: "web-1"
        )
        let stale = try RemoteDockerReadRequest(
            host: fixture.host,
            operation: .containerLogs(staleIdentity, tail: 100),
            capabilityVersion: staleCapability,
            sampledAt: Date(),
            timeoutSeconds: 30
        )
        await assertRemoteDockerFailure(.requestStale) {
            _ = try await coordinator.read(request: stale)
        }
    }

    func testUnsavedPassphraseIsForwardedAndAuditContainsNoCommandOrOutput() async throws {
        let fixture = try await RemoteDockerCoordinatorFixture(
            credentialKind: .privateKeyWithPassphrase
        )
        let executor = SuccessfulRemoteDockerExecutor(hostID: fixture.host.id)
        let coordinator = RemoteDockerCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )
        let request = try RemoteDockerRefreshRequest(
            host: fixture.host,
            sampledAt: Date(),
            timeoutSeconds: 30
        )

        _ = try await coordinator.refresh(
            request: request,
            unsavedPassphrase: Data("DOCKER-PASSPHRASE-CANARY".utf8)
        )

        let passphrase = await executor.lastPassphrase()
        XCTAssertEqual(
            passphrase,
            Data("DOCKER-PASSPHRASE-CANARY".utf8)
        )
        let document = await fixture.store.currentDocument()
        let audits = document.auditRecords.filter {
            [
                .remoteDockerReadStarted,
                .remoteDockerReadSucceeded,
                .remoteDockerReadFailed
            ].contains($0.kind)
        }
        let encoded = try JSONEncoder.capsule.encode(audits)
        let text = String(decoding: encoded, as: UTF8.self)
        XCTAssertFalse(text.contains("DOCKER-PASSPHRASE-CANARY"))
        XCTAssertFalse(text.contains("docker image ls"))
        XCTAssertFalse(text.contains("sha256:image"))
    }
}
