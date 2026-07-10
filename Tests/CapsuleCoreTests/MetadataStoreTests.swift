import Foundation
import XCTest
@testable import CapsuleCore

final class MetadataStoreTests: XCTestCase {
    func testHostRoundTripAndDeleteCascade() async throws {
        let fixture = try Fixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let reference = CredentialReference(
            kind: .password,
            vaultEntryID: UUID(),
            displayName: "Test credential"
        )
        try await store.upsertCredentialReference(reference)
        let host = Host(
            name: "Local test",
            hostname: "127.0.0.1",
            port: 2222,
            username: "capsule",
            credentialReferenceID: reference.id
        )
        try await store.addHost(host)
        try await store.saveKnownHost(
            KnownHostRecord(
                hostID: host.id,
                algorithm: "ssh-ed25519",
                openSSHKey: "ssh-ed25519 public",
                fingerprint: "SHA256:test"
            )
        )
        try await store.saveSnapshot(HostSnapshot(hostID: host.id, latencyMilliseconds: 12))

        let reopened = try MetadataStore(fileURL: fixture.metadataURL)
        let loaded = await reopened.currentDocument()
        XCTAssertEqual(loaded.hosts, [host])
        XCTAssertEqual(loaded.credentialReferences, [reference])
        XCTAssertEqual(loaded.snapshots.first?.latencyMilliseconds, 12)
        XCTAssertEqual(loaded.knownHosts.first?.fingerprint, "SHA256:test")

        try await reopened.deleteHost(id: host.id)
        let deleted = await reopened.currentDocument()
        XCTAssertTrue(deleted.hosts.isEmpty)
        XCTAssertTrue(deleted.snapshots.isEmpty)
        XCTAssertTrue(deleted.knownHosts.isEmpty)
        XCTAssertEqual(deleted.credentialReferences, [reference])
        XCTAssertEqual(deleted.auditRecords.last?.kind, .hostDeleted)
    }

    func testDuplicateHostIsRejected() async throws {
        let fixture = try Fixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let reference = CredentialReference(
            kind: .password,
            vaultEntryID: UUID(),
            displayName: "Credential"
        )
        try await store.upsertCredentialReference(reference)
        let first = Host(
            name: "One",
            hostname: "example.internal",
            username: "ops",
            credentialReferenceID: reference.id
        )
        try await store.addHost(first)
        let duplicate = Host(
            name: "Two",
            hostname: "EXAMPLE.INTERNAL",
            username: "ops",
            credentialReferenceID: reference.id
        )

        do {
            try await store.addHost(duplicate)
            XCTFail("Expected duplicate validation failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .duplicateHost)
        }
    }

    func testFormatVersionOneSnapshotWithoutLastAttemptedAtStillDecodes() async throws {
        let fixture = try Fixture()
        let hostID = UUID()
        let sampledAt = Date(timeIntervalSinceReferenceDate: 1_000)
        let reference = CredentialReference(
            kind: .password,
            vaultEntryID: UUID(),
            displayName: "Legacy"
        )
        let host = Host(
            id: hostID,
            name: "Legacy Host",
            hostname: "legacy.internal",
            username: "ops",
            credentialReferenceID: reference.id
        )
        let document = MetadataDocument(
            hosts: [host],
            credentialReferences: [reference],
            snapshots: [
                HostSnapshot(
                    hostID: hostID,
                    sampledAt: sampledAt,
                    latencyMilliseconds: 12
                )
            ]
        )
        let encoded = try JSONEncoder.capsule.encode(document)
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        var snapshots = try XCTUnwrap(object["snapshots"] as? [[String: Any]])
        snapshots[0].removeValue(forKey: "lastAttemptedAt")
        object["snapshots"] = snapshots
        try JSONSerialization.data(withJSONObject: object).write(to: fixture.metadataURL)

        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let snapshot = await store.snapshot(for: hostID)

        XCTAssertEqual(snapshot?.sampledAt, sampledAt)
        XCTAssertNil(snapshot?.lastAttemptedAt)
        XCTAssertNil(snapshot?.restoredAt)
    }

    func testStartupRejectsInvalidMetadataGraph() throws {
        let fixture = try Fixture()
        let invalid = MetadataDocument(
            hosts: [
                Host(
                    name: "Invalid",
                    hostname: "invalid.internal",
                    username: "ops",
                    credentialReferenceID: UUID()
                )
            ]
        )
        try JSONEncoder.capsule.encode(invalid).write(to: fixture.metadataURL)

        XCTAssertThrowsError(try MetadataStore(fileURL: fixture.metadataURL)) { error in
            XCTAssertEqual(error as? CapsuleError, .storageReadFailed)
        }
    }

    func testRuntimeWritesRejectOrphanHostStateBeforePersistence() async throws {
        let knownHostFixture = try Fixture()
        let knownHostStore = try MetadataStore(fileURL: knownHostFixture.metadataURL)
        let orphanHostID = UUID()

        do {
            try await knownHostStore.saveKnownHost(
                KnownHostRecord(
                    hostID: orphanHostID,
                    algorithm: "ssh-ed25519",
                    openSSHKey: "ssh-ed25519 public",
                    fingerprint: "SHA256:test"
                )
            )
            XCTFail("Expected orphan known-host write to fail")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .storageWriteFailed)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: knownHostFixture.metadataURL.path))

        let snapshotFixture = try Fixture()
        let snapshotStore = try MetadataStore(fileURL: snapshotFixture.metadataURL)
        do {
            try await snapshotStore.saveSnapshot(
                HostSnapshot(hostID: orphanHostID, latencyMilliseconds: 12)
            )
            XCTFail("Expected orphan snapshot write to fail")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .storageWriteFailed)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshotFixture.metadataURL.path))
    }

    func testMetadataFileUsesOwnerOnlyPermissions() async throws {
        let fixture = try Fixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        try await store.updateSettings(AppSettings(probeTimeoutSeconds: 20))
        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.metadataURL.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let directoryAttributes = try FileManager.default.attributesOfItem(
            atPath: fixture.directory.path
        )
        XCTAssertEqual((directoryAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o700)
    }

    func testProbeFailurePreservesSuccessfulSampleAndRecordsAttemptTime() async throws {
        let fixture = try Fixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let hostID = try await addTestHost(to: store)
        let sampledAt = Date(timeIntervalSince1970: 1_000)
        let attemptedAt = Date(timeIntervalSince1970: 2_000)
        try await store.saveSnapshot(
            HostSnapshot(
                hostID: hostID,
                sampledAt: sampledAt,
                latencyMilliseconds: 12
            )
        )

        try await store.saveProbeFailure(
            hostID: hostID,
            failure: ProbeFailure(stage: .tcp, code: "offline", message: "Offline"),
            attemptedAt: attemptedAt
        )

        let snapshot = await store.snapshot(for: hostID)
        XCTAssertEqual(snapshot?.sampledAt, sampledAt)
        XCTAssertEqual(snapshot?.lastAttemptedAt, attemptedAt)
        XCTAssertEqual(snapshot?.latencyMilliseconds, 12)
        XCTAssertEqual(snapshot?.failure?.code, "offline")
    }

    func testFirstProbeFailureDoesNotCreateAFalseSuccessfulSample() async throws {
        let fixture = try Fixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let hostID = try await addTestHost(to: store)
        let attemptedAt = Date(timeIntervalSince1970: 2_000)

        try await store.saveProbeFailure(
            hostID: hostID,
            failure: ProbeFailure(stage: .tcp, code: "offline", message: "Offline"),
            attemptedAt: attemptedAt
        )

        let snapshot = await store.snapshot(for: hostID)
        XCTAssertNil(snapshot?.sampledAt)
        XCTAssertEqual(snapshot?.lastAttemptedAt, attemptedAt)
    }

    func testProbeSuccessAndFailureRecordsAreAtomicWithAudit() async throws {
        let fixture = try Fixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let hostID = try await addTestHost(to: store)
        let snapshot = HostSnapshot(hostID: hostID, latencyMilliseconds: 12)

        try await store.recordProbeSuccess(snapshot)
        var document = await store.currentDocument()
        XCTAssertEqual(document.snapshots, [snapshot])
        XCTAssertEqual(document.auditRecords.last?.kind, .probeSucceeded)

        let failure = ProbeFailure(stage: .tcp, code: "offline", message: "Offline")
        try await store.recordProbeFailure(hostID: hostID, failure: failure)
        document = await store.currentDocument()
        XCTAssertEqual(document.snapshots.first?.failure, failure)
        XCTAssertEqual(
            document.auditRecords.suffix(3).map(\.kind),
            [.probeSucceeded, .connectionFailed, .probeFailed]
        )
    }

    func testCancelledTaskCannotPersistProbeOutcome() async throws {
        let fixture = try Fixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let hostID = try await addTestHost(to: store)
        let original = HostSnapshot(hostID: hostID, latencyMilliseconds: 12)
        try await store.saveSnapshot(original)
        let baseline = await store.currentDocument()

        let successGate = CancellationGate()
        let success = Task {
            await successGate.wait()
            try await store.recordProbeSuccess(
                HostSnapshot(hostID: hostID, latencyMilliseconds: 7)
            )
        }
        await successGate.waitUntilEntered()
        success.cancel()
        await successGate.release()
        await assertCancellation(success)
        var persisted = await store.currentDocument()
        XCTAssertEqual(persisted, baseline)

        let failureGate = CancellationGate()
        let failure = Task {
            await failureGate.wait()
            try await store.recordProbeFailure(
                hostID: hostID,
                failure: ProbeFailure(stage: .tcp, code: "offline", message: "Offline")
            )
        }
        await failureGate.waitUntilEntered()
        failure.cancel()
        await failureGate.release()
        await assertCancellation(failure)
        persisted = await store.currentDocument()
        XCTAssertEqual(persisted, baseline)
    }

    func testFailedWriteDoesNotMutateInMemoryDocument() async throws {
        let fixture = try Fixture()
        let directoryAsFile = fixture.directory.appendingPathComponent("not-a-directory")
        try Data("occupied".utf8).write(to: directoryAsFile)
        let store = try MetadataStore(fileURL: directoryAsFile.appendingPathComponent("metadata.json"))

        do {
            try await store.updateSettings(AppSettings(probeTimeoutSeconds: 45))
            XCTFail("Expected storage write failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .storageWriteFailed)
        }

        let document = await store.currentDocument()
        XCTAssertEqual(document.settings.probeTimeoutSeconds, 12)
    }

    func testHostAndCredentialReferenceMutationsAreAtomic() async throws {
        let fixture = try Fixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let reference = CredentialReference(
            kind: .password,
            vaultEntryID: UUID(),
            displayName: "Original credential"
        )
        let host = Host(
            name: "Original host",
            hostname: "atomic.internal",
            username: "ops",
            credentialReferenceID: reference.id
        )

        try await store.addHost(host, credentialReference: reference)
        var created = await store.currentDocument()
        XCTAssertEqual(created.hosts, [host])
        XCTAssertEqual(created.credentialReferences, [reference])
        XCTAssertEqual(created.auditRecords.map(\.kind), [.credentialCreated, .hostCreated])

        var updatedHost = host
        updatedHost.name = "Updated host"
        var updatedReference = reference
        updatedReference.kind = .privateKey
        updatedReference.displayName = "Updated credential"
        try await store.updateHost(updatedHost, credentialReference: updatedReference)
        created = await store.currentDocument()
        XCTAssertEqual(created.hosts, [updatedHost])
        XCTAssertEqual(created.credentialReferences, [updatedReference])
        XCTAssertEqual(created.auditRecords.suffix(2).map(\.kind), [.credentialUpdated, .hostUpdated])

        try await store.deleteHost(id: host.id, credentialReferenceID: reference.id)
        let deleted = await store.currentDocument()
        XCTAssertTrue(deleted.hosts.isEmpty)
        XCTAssertTrue(deleted.credentialReferences.isEmpty)
        XCTAssertEqual(deleted.auditRecords.suffix(2).map(\.kind), [.credentialDeleted, .hostDeleted])
    }
}

private func addTestHost(to store: MetadataStore) async throws -> UUID {
    let reference = CredentialReference(
        kind: .password,
        vaultEntryID: UUID(),
        displayName: "Probe credential"
    )
    let host = Host(
        name: "Probe Host",
        hostname: "127.0.0.1",
        username: "capsule",
        credentialReferenceID: reference.id
    )
    try await store.addHost(host, credentialReference: reference)
    return host.id
}

private actor CancellationGate {
    private var entered = false
    private var continuation: CheckedContinuation<Void, Never>?

    func wait() async {
        entered = true
        await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilEntered() async {
        while !entered { await Task.yield() }
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }
}

private func assertCancellation(
    _ task: Task<Void, Error>,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        try await task.value
        XCTFail("Expected cancellation", file: file, line: line)
    } catch {
        XCTAssertTrue(error is CancellationError, file: file, line: line)
    }
}

private struct Fixture {
    let directory: URL
    let metadataURL: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        metadataURL = directory.appendingPathComponent("metadata.json")
    }
}
