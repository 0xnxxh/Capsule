import Foundation
import XCTest
@testable import HostlightCore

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
            username: "hostlight",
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
            XCTAssertEqual(error as? HostlightError, .duplicateHost)
        }
    }

    func testMetadataFileUsesOwnerOnlyPermissions() async throws {
        let fixture = try Fixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        try await store.updateSettings(AppSettings(probeTimeoutSeconds: 20))
        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.metadataURL.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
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
            XCTAssertEqual(error as? HostlightError, .storageWriteFailed)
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

private struct Fixture {
    let directory: URL
    let metadataURL: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        metadataURL = directory.appendingPathComponent("metadata.json")
    }
}
