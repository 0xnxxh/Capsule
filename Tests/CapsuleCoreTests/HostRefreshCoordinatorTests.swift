import Foundation
import XCTest
@testable import CapsuleCore

final class HostRefreshCoordinatorTests: XCTestCase {
    func testTwentyHostsRespectConcurrencyLimit() async throws {
        let fixture = try await RefreshFixture(hostCount: 20, probeDelay: .milliseconds(30))
        let coordinator = HostRefreshCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            probe: fixture.probe,
            concurrencyLimit: HostRefreshPolicy.concurrencyLimit
        )

        let outcomes = await coordinator.refreshAll(
            hostIDs: fixture.hosts.map(\.id),
            trigger: .background
        )

        XCTAssertEqual(outcomes.count, 20)
        XCTAssertTrue(outcomes.values.allSatisfy(\.isSuccess))
        let activity = await fixture.probe.activity()
        XCTAssertLessThanOrEqual(activity.peakOperations, HostRefreshPolicy.concurrencyLimit)
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testDuplicateHostRefreshDoesNotOverlap() async throws {
        let fixture = try await RefreshFixture(hostCount: 1, probeDelay: .seconds(30))
        let coordinator = HostRefreshCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            probe: fixture.probe,
            concurrencyLimit: 4
        )
        let hostID = try XCTUnwrap(fixture.hosts.first?.id)

        let first = Task { await coordinator.refresh(hostID: hostID, trigger: .manual) }
        await fixture.probe.waitUntilStarted(count: 1)
        let duplicate = await coordinator.refresh(hostID: hostID, trigger: .background)

        XCTAssertEqual(duplicate, .alreadyRunning)
        await coordinator.cancel(hostID: hostID)
        let firstOutcome = await first.value
        XCTAssertEqual(firstOutcome, .cancelled)
        let activity = await fixture.probe.activity()
        XCTAssertEqual(activity.peakOperations, 1)
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testCancelAllStopsRunningAndQueuedRefreshesWithoutLateWrites() async throws {
        let fixture = try await RefreshFixture(hostCount: 8, probeDelay: .seconds(30))
        let coordinator = HostRefreshCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            probe: fixture.probe,
            concurrencyLimit: 2
        )

        let batch = Task {
            await coordinator.refreshAll(hostIDs: fixture.hosts.map(\.id), trigger: .background)
        }
        await fixture.probe.waitUntilStarted(count: 2)
        await coordinator.cancelAll()
        let outcomes = await batch.value

        XCTAssertEqual(outcomes.count, 8)
        XCTAssertTrue(outcomes.values.allSatisfy { $0 == .cancelled })
        let document = await fixture.store.currentDocument()
        XCTAssertTrue(document.snapshots.isEmpty)
        XCTAssertFalse(document.auditRecords.contains { $0.kind == .probeSucceeded })
        let activity = await fixture.probe.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testPersistenceFailureIsNotHiddenByRemoteFailure() async throws {
        let fixture = try await RefreshFixture(
            hostCount: 1,
            probeDelay: .zero,
            probeFailure: .authenticationFailed,
            waitsForRelease: true
        )
        let coordinator = HostRefreshCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            probe: fixture.probe,
            concurrencyLimit: 1
        )
        let hostID = try XCTUnwrap(fixture.hosts.first?.id)
        let refresh = Task { await coordinator.refresh(hostID: hostID, trigger: .manual) }
        await fixture.probe.waitUntilStarted(count: 1)

        try FileManager.default.removeItem(at: fixture.directory)
        try Data("occupied".utf8).write(to: fixture.directory)
        await fixture.probe.release()

        let outcome = await refresh.value
        XCTAssertEqual(outcome, .failed(.storageWriteFailed))
    }

    func testCancellationAuditPersistenceFailureIsExplicit() async throws {
        let fixture = try await RefreshFixture(hostCount: 1, probeDelay: .seconds(30))
        let coordinator = HostRefreshCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            probe: fixture.probe,
            concurrencyLimit: 1
        )
        let hostID = try XCTUnwrap(fixture.hosts.first?.id)
        let refresh = Task { await coordinator.refresh(hostID: hostID, trigger: .manual) }
        await fixture.probe.waitUntilStarted(count: 1)

        try FileManager.default.removeItem(at: fixture.directory)
        try Data("occupied".utf8).write(to: fixture.directory)
        refresh.cancel()

        let outcome = await refresh.value
        XCTAssertEqual(outcome, .failed(.storageWriteFailed))
    }

    func testCancellingOneHostPreservesSnapshotAndUnrelatedRefresh() async throws {
        let fixture = try await RefreshFixture(hostCount: 2, probeDelay: .seconds(30))
        let coordinator = HostRefreshCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            probe: fixture.probe,
            concurrencyLimit: 2
        )
        let firstHost = fixture.hosts[0]
        let secondHost = fixture.hosts[1]
        let previous = HostSnapshot(hostID: firstHost.id, latencyMilliseconds: 9)
        try await fixture.store.saveSnapshot(previous)

        let first = Task { await coordinator.refresh(hostID: firstHost.id, trigger: .manual) }
        let second = Task { await coordinator.refresh(hostID: secondHost.id, trigger: .manual) }
        await fixture.probe.waitUntilStarted(count: 2)
        await coordinator.cancel(hostID: firstHost.id)

        let firstOutcome = await first.value
        XCTAssertEqual(firstOutcome, .cancelled)
        let active = await coordinator.activeHostIDs()
        XCTAssertEqual(active, Set([secondHost.id]))
        let preserved = await fixture.store.snapshot(for: firstHost.id)
        XCTAssertEqual(preserved, previous)

        await coordinator.cancelAll()
        let secondOutcome = await second.value
        XCTAssertEqual(secondOutcome, .cancelled)
    }

    func testTrustFailureMarksExistingSnapshotLastKnown() async throws {
        let presentation = HostKeyPresentation(
            algorithm: "ssh-ed25519",
            openSSHKey: "ssh-ed25519 changed",
            fingerprint: "SHA256:changed"
        )
        let fixture = try await RefreshFixture(
            hostCount: 1,
            probeDelay: .zero,
            probeFailure: .trustRequired(presentation)
        )
        let coordinator = HostRefreshCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            probe: fixture.probe,
            concurrencyLimit: 1
        )
        let hostID = fixture.hosts[0].id
        try await fixture.store.saveSnapshot(
            HostSnapshot(hostID: hostID, latencyMilliseconds: 8)
        )

        let outcome = await coordinator.refresh(hostID: hostID, trigger: .background)

        XCTAssertEqual(outcome, .userActionRequired(.trustRequired(presentation)))
        let snapshot = await fixture.store.snapshot(for: hostID)
        XCTAssertEqual(snapshot?.failure?.stage, .knownHost)
        XCTAssertEqual(snapshot?.failure?.code, "trust_required")
        XCTAssertFalse(snapshot?.failure?.code.contains(presentation.openSSHKey) == true)
        XCTAssertEqual(SnapshotFreshness(snapshot: snapshot).state, .lastKnown)
    }

    func testParentTaskCancellationPropagatesToOwnedRefreshJob() async throws {
        let fixture = try await RefreshFixture(hostCount: 1, probeDelay: .seconds(30))
        let coordinator = HostRefreshCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            probe: fixture.probe,
            concurrencyLimit: 1
        )
        let hostID = fixture.hosts[0].id
        let refresh = Task { await coordinator.refresh(hostID: hostID, trigger: .manual) }
        await fixture.probe.waitUntilStarted(count: 1)

        refresh.cancel()

        let outcome = await refresh.value
        XCTAssertEqual(outcome, .cancelled)
        let activeHostIDs = await coordinator.activeHostIDs()
        XCTAssertTrue(activeHostIDs.isEmpty)
        let activity = await fixture.probe.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testRefreshSubmittedDuringCancelAllIsRejected() async throws {
        let fixture = try await RefreshFixture(hostCount: 2, probeDelay: .seconds(30))
        let probe = CancelAllBlockingProbe()
        let coordinator = HostRefreshCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            probe: probe,
            concurrencyLimit: 2
        )
        let first = Task {
            await coordinator.refresh(hostID: fixture.hosts[0].id, trigger: .background)
        }
        await probe.waitUntilStarted()
        let cancelling = Task { await coordinator.cancelAll() }
        await probe.waitUntilCancelAllStarted()

        let escaped = await coordinator.refresh(
            hostID: fixture.hosts[1].id,
            trigger: .background
        )
        XCTAssertEqual(escaped, .cancelled)

        await probe.releaseCancelAll()
        await cancelling.value
        let firstOutcome = await first.value
        XCTAssertEqual(firstOutcome, .cancelled)
    }
}

private actor CancelAllBlockingProbe: SSHProbing {
    private var started = false
    private var cancelAllStarted = false
    private var cancelAllContinuation: CheckedContinuation<Void, Never>?

    func probe(
        host: CapsuleCore.Host,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?,
        timeoutSeconds: Int
    ) async throws -> HostSnapshot {
        started = true
        try await Task.sleep(for: .seconds(30))
        return HostSnapshot(hostID: host.id)
    }

    func cancelAll() async {
        cancelAllStarted = true
        await withCheckedContinuation { cancelAllContinuation = $0 }
    }

    func activity() async -> SSHProbeActivity {
        SSHProbeActivity(
            activeOperations: 0,
            transportChannels: 0,
            sessionChannels: 0,
            peakOperations: 1
        )
    }

    func waitUntilStarted() async {
        while !started { await Task.yield() }
    }

    func waitUntilCancelAllStarted() async {
        while !cancelAllStarted { await Task.yield() }
    }

    func releaseCancelAll() {
        cancelAllContinuation?.resume()
        cancelAllContinuation = nil
    }
}

private actor ControlledProbe: SSHProbing {
    private let delay: Duration
    private let failure: CapsuleError?
    private let waitsForRelease: Bool
    private var active = 0
    private var peak = 0
    private var started = 0
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    init(
        delay: Duration,
        failure: CapsuleError? = nil,
        waitsForRelease: Bool = false
    ) {
        self.delay = delay
        self.failure = failure
        self.waitsForRelease = waitsForRelease
    }

    func probe(
        host: CapsuleCore.Host,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?,
        timeoutSeconds: Int
    ) async throws -> HostSnapshot {
        active += 1
        started += 1
        peak = max(peak, active)
        defer { active -= 1 }
        if waitsForRelease {
            await withCheckedContinuation { releaseWaiter = $0 }
        } else {
            try await Task.sleep(for: delay)
        }
        if let failure { throw failure }
        return HostSnapshot(hostID: host.id, latencyMilliseconds: 1)
    }

    func cancelAll() async {}

    func activity() async -> SSHProbeActivity {
        SSHProbeActivity(
            activeOperations: active,
            transportChannels: 0,
            sessionChannels: 0,
            peakOperations: peak
        )
    }

    func waitUntilStarted(count: Int) async {
        while started < count {
            await Task.yield()
        }
    }

    func release() {
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

private struct RefreshFixture {
    let store: MetadataStore
    let vault: EncryptedCredentialVault
    let probe: ControlledProbe
    let hosts: [CapsuleCore.Host]
    let directory: URL

    init(
        hostCount: Int,
        probeDelay: Duration,
        probeFailure: CapsuleError? = nil,
        waitsForRelease: Bool = false
    ) async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = try MetadataStore(fileURL: directory.appendingPathComponent("metadata.json"))
        vault = EncryptedCredentialVault(fileURL: directory.appendingPathComponent("credentials.vault"))
        probe = ControlledProbe(
            delay: probeDelay,
            failure: probeFailure,
            waitsForRelease: waitsForRelease
        )

        try await vault.create(
            masterPassword: Data("refresh-test-master".utf8),
            parameters: VaultKDFParameters(operationsLimit: 2, memoryLimit: 67_108_864)
        )
        let entry = try await vault.addCredential(
            displayName: "Refresh password",
            secret: .password(Data("refresh-secret".utf8))
        )
        let reference = CredentialReference(
            kind: .password,
            vaultEntryID: entry.id,
            displayName: entry.displayName
        )
        var createdHosts: [CapsuleCore.Host] = []
        for index in 0..<hostCount {
            let host = CapsuleCore.Host(
                name: "Host \(index)",
                hostname: "127.0.0.\(index + 1)",
                username: "capsule",
                credentialReferenceID: reference.id
            )
            if index == 0 {
                try await store.addHost(host, credentialReference: reference)
            } else {
                try await store.addHost(host)
            }
            createdHosts.append(host)
        }
        hosts = createdHosts
    }
}

private extension HostRefreshOutcome {
    var isSuccess: Bool {
        if case .succeeded = self { return true }
        return false
    }
}
