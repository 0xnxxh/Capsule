import Foundation
import XCTest
@testable import CapsuleCore

final class BackupRestoreTests: XCTestCase {
    private let password = Data("backup-master-password".utf8)
    private let fastKDF = VaultKDFParameters(operationsLimit: 2, memoryLimit: 67_108_864)

    func testMetadataBackupRoundTripsWithoutSecretMaterial() async throws {
        let fixture = try BackupFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fastKDF)
        let entry = try await vault.addCredential(
            displayName: "Canary credential",
            secret: .privateKey(
                Data("PRIVATE-KEY-CANARY".utf8),
                savedPassphrase: Data("PASSPHRASE-CANARY".utf8)
            )
        )
        let sourceStore = try MetadataStore(fileURL: fixture.sourceMetadataURL)
        let document = try await makeDocument(
            store: sourceStore,
            vaultEntryID: entry.id,
            credentialKind: .privateKeyWithPassphrase
        )
        let sourceService = LocalBackupService(store: sourceStore, vault: vault)

        let backup = try await sourceService.exportMetadata()
        let text = String(decoding: backup, as: UTF8.self)
        XCTAssertFalse(text.contains("PRIVATE-KEY-CANARY"))
        XCTAssertFalse(text.contains("PASSPHRASE-CANARY"))
        XCTAssertFalse(text.contains("backup-master-password"))
        XCTAssertFalse(text.contains("ciphertext"))

        let destinationStore = try MetadataStore(fileURL: fixture.destinationMetadataURL)
        let destinationService = LocalBackupService(store: destinationStore, vault: vault)
        try await destinationService.restoreMetadata(backup)

        var restored = await destinationStore.currentDocument()
        XCTAssertNotNil(restored.snapshots.first?.restoredAt)
        restored.snapshots.indices.forEach { restored.snapshots[$0].restoredAt = nil }
        XCTAssertEqual(restored, document)
        let attributes = try FileManager.default.attributesOfItem(
            atPath: fixture.destinationMetadataURL.path
        )
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testRestoredRecentSnapshotStaysStaleUntilNextProbeSuccess() async throws {
        let fixture = try BackupFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fastKDF)
        let entry = try await vault.addCredential(
            displayName: "Required",
            secret: .password(Data("secret".utf8))
        )
        let sourceStore = try MetadataStore(fileURL: fixture.sourceMetadataURL)
        let sourceDocument = try await makeDocument(
            store: sourceStore,
            vaultEntryID: entry.id
        )
        let hostID = try XCTUnwrap(sourceDocument.hosts.first?.id)
        let backup = try await LocalBackupService(store: sourceStore, vault: vault)
            .exportMetadata()
        let destinationStore = try MetadataStore(fileURL: fixture.destinationMetadataURL)

        try await LocalBackupService(store: destinationStore, vault: vault)
            .restoreMetadata(backup)

        var restored = await destinationStore.snapshot(for: hostID)
        XCTAssertEqual(SnapshotFreshness(snapshot: restored).state, .stale)

        try await destinationStore.recordProbeSuccess(
            HostSnapshot(hostID: hostID, latencyMilliseconds: 7)
        )
        restored = await destinationStore.snapshot(for: hostID)
        XCTAssertEqual(SnapshotFreshness(snapshot: restored).state, .fresh)
    }

    func testMetadataRestoreRequiresUnlockedCompleteVaultBeforeMutation() async throws {
        let fixture = try BackupFixture()
        let sourceVault = EncryptedCredentialVault(fileURL: fixture.sourceVaultURL)
        try await sourceVault.create(masterPassword: password, parameters: fastKDF)
        let entry = try await sourceVault.addCredential(
            displayName: "Required",
            secret: .password(Data("secret".utf8))
        )
        let sourceStore = try MetadataStore(fileURL: fixture.sourceMetadataURL)
        _ = try await makeDocument(store: sourceStore, vaultEntryID: entry.id)
        let backup = try await LocalBackupService(store: sourceStore, vault: sourceVault).exportMetadata()

        let destinationStore = try MetadataStore(fileURL: fixture.destinationMetadataURL)
        try await destinationStore.updateSettings(AppSettings(probeTimeoutSeconds: 45))
        let original = await destinationStore.currentDocument()

        let missingVault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        await assertCapsule(.vaultMissing) {
            try await LocalBackupService(store: destinationStore, vault: missingVault)
                .restoreMetadata(backup)
        }
        var unchanged = await destinationStore.currentDocument()
        XCTAssertEqual(unchanged, original)

        try await missingVault.create(masterPassword: password, parameters: fastKDF)
        await missingVault.lock()
        await assertCapsule(.vaultLocked) {
            try await LocalBackupService(store: destinationStore, vault: missingVault)
                .restoreMetadata(backup)
        }
        unchanged = await destinationStore.currentDocument()
        XCTAssertEqual(unchanged, original)

        try await missingVault.unlock(masterPassword: password)
        await assertCapsule(.vaultCredentialMismatch) {
            try await LocalBackupService(store: destinationStore, vault: missingVault)
                .restoreMetadata(backup)
        }
        unchanged = await destinationStore.currentDocument()
        XCTAssertEqual(unchanged, original)
    }

    func testMetadataRestoreRejectsCredentialKindMismatchBeforeMutation() async throws {
        let fixture = try BackupFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fastKDF)
        let entry = try await vault.addCredential(
            displayName: "Password",
            secret: .password(Data("secret".utf8))
        )
        let sourceStore = try MetadataStore(fileURL: fixture.sourceMetadataURL)
        _ = try await makeDocument(store: sourceStore, vaultEntryID: entry.id)
        let exported = try await LocalBackupService(store: sourceStore, vault: vault)
            .exportMetadata()
        var envelope = try JSONDecoder.capsule.decode(
            MetadataBackupEnvelope.self,
            from: exported
        )
        envelope.document.credentialReferences[0].kind = .privateKey
        let mismatched = try JSONEncoder.capsule.encode(envelope)
        let destinationStore = try MetadataStore(fileURL: fixture.destinationMetadataURL)
        try await destinationStore.updateSettings(AppSettings(probeTimeoutSeconds: 45))
        let original = await destinationStore.currentDocument()

        await assertCapsule(.vaultCredentialMismatch) {
            try await LocalBackupService(store: destinationStore, vault: vault)
                .restoreMetadata(mismatched)
        }
        let unchanged = await destinationStore.currentDocument()
        XCTAssertEqual(unchanged, original)
    }

    func testDamagedVaultRejectsMetadataRestoreBeforeMutation() async throws {
        let fixture = try BackupFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fastKDF)
        let store = try MetadataStore(fileURL: fixture.destinationMetadataURL)
        try await store.updateSettings(AppSettings(probeTimeoutSeconds: 45))
        let original = await store.currentDocument()
        let backup = try JSONEncoder.capsule.encode(
            MetadataBackupEnvelope(document: MetadataDocument())
        )
        await vault.lock()
        var damaged = try Data(contentsOf: fixture.vaultURL)
        damaged[damaged.startIndex] ^= 1
        try damaged.write(to: fixture.vaultURL)

        await assertCapsule(.vaultDamaged) {
            try await LocalBackupService(store: store, vault: vault).restoreMetadata(backup)
        }
        let unchanged = await store.currentDocument()
        XCTAssertEqual(unchanged, original)
    }

    func testExternallyReplacedUnlockedVaultRejectsMetadataRestore() async throws {
        let fixture = try BackupFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fastKDF)
        let requiredEntry = try await vault.addCredential(
            displayName: "Required",
            secret: .password(Data("required-secret".utf8))
        )
        let sourceStore = try MetadataStore(fileURL: fixture.sourceMetadataURL)
        _ = try await makeDocument(
            store: sourceStore,
            vaultEntryID: requiredEntry.id
        )
        let backup = try await LocalBackupService(store: sourceStore, vault: vault)
            .exportMetadata()
        let destinationStore = try MetadataStore(fileURL: fixture.destinationMetadataURL)
        try await destinationStore.updateSettings(AppSettings(probeTimeoutSeconds: 45))
        let original = await destinationStore.currentDocument()

        let replacementVault = EncryptedCredentialVault(fileURL: fixture.sourceVaultURL)
        try await replacementVault.create(masterPassword: password, parameters: fastKDF)
        let replacement = try await replacementVault.exportEncryptedBackup()
        try replacement.write(to: fixture.vaultURL)

        await assertCapsule(.vaultDamaged) {
            try await LocalBackupService(store: destinationStore, vault: vault)
                .restoreMetadata(backup)
        }
        let unchanged = await destinationStore.currentDocument()
        XCTAssertEqual(unchanged, original)
    }

    func testInvalidBackupAndWriteFailureDoNotMutateMetadata() async throws {
        let fixture = try BackupFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fastKDF)
        let validEntry = try await vault.addCredential(
            displayName: "Valid",
            secret: .password(Data("secret".utf8))
        )
        let store = try MetadataStore(fileURL: fixture.destinationMetadataURL)
        let service = LocalBackupService(store: store, vault: vault)

        let unsupported = try JSONEncoder.capsule.encode(
            MetadataBackupEnvelope(formatVersion: 2, document: MetadataDocument())
        )
        await assertCapsule(.unsupportedBackupVersion(2)) {
            try await service.restoreMetadata(unsupported)
        }
        await assertCapsule(.invalidBackup) {
            try await service.restoreMetadata(Data(repeating: 0x20, count: 16 * 1_024 * 1_024 + 1))
        }

        let invalidDocument = MetadataDocument(
            hosts: [
                Host(
                    name: "Invalid",
                    hostname: "invalid.internal",
                    username: "ops",
                    credentialReferenceID: UUID()
                )
            ]
        )
        let invalid = try JSONEncoder.capsule.encode(
            MetadataBackupEnvelope(document: invalidDocument)
        )
        await assertCapsule(.invalidBackup) {
            try await service.restoreMetadata(invalid)
        }

        let invalidReference = CredentialReference(
            kind: .password,
            vaultEntryID: validEntry.id,
            displayName: "Invalid Host"
        )
        let invalidHostFields = try JSONEncoder.capsule.encode(
            MetadataBackupEnvelope(
                document: MetadataDocument(
                    hosts: [
                        Host(
                            name: "Invalid",
                            hostname: "bad host",
                            username: "ops",
                            credentialReferenceID: invalidReference.id
                        )
                    ],
                    credentialReferences: [invalidReference]
                )
            )
        )
        await assertCapsule(.invalidBackup) {
            try await service.restoreMetadata(invalidHostFields)
        }

        let validReference = CredentialReference(
            kind: .password,
            vaultEntryID: validEntry.id,
            displayName: "Valid"
        )
        let validHost = Host(
            name: "Snapshot Host",
            hostname: "snapshot.internal",
            username: "ops",
            credentialReferenceID: validReference.id
        )
        let impossibleSnapshot = try JSONEncoder.capsule.encode(
            MetadataBackupEnvelope(
                document: MetadataDocument(
                    hosts: [validHost],
                    credentialReferences: [validReference],
                    snapshots: [
                        HostSnapshot(
                            hostID: validHost.id,
                            sampledAt: nil,
                            latencyMilliseconds: 1
                        )
                    ]
                )
            )
        )
        await assertCapsule(.invalidBackup) {
            try await service.restoreMetadata(impossibleSnapshot)
        }

        let invalidMetrics = try JSONEncoder.capsule.encode(
            MetadataBackupEnvelope(
                document: MetadataDocument(
                    hosts: [validHost],
                    credentialReferences: [validReference],
                    snapshots: [
                        HostSnapshot(
                            hostID: validHost.id,
                            latencyMilliseconds: 1e300,
                            cpuPercent: 101,
                            uptimeSeconds: -1
                        )
                    ]
                )
            )
        )
        await assertCapsule(.invalidBackup) {
            try await service.restoreMetadata(invalidMetrics)
        }

        let blockedParent = fixture.directory.appendingPathComponent("blocked")
        try Data("occupied".utf8).write(to: blockedParent)
        let blockedStore = try MetadataStore(
            fileURL: blockedParent.appendingPathComponent("metadata.json")
        )
        let blockedService = LocalBackupService(store: blockedStore, vault: vault)
        let validEmpty = try JSONEncoder.capsule.encode(
            MetadataBackupEnvelope(document: MetadataDocument())
        )
        await assertCapsule(.storageWriteFailed) {
            try await blockedService.restoreMetadata(validEmpty)
        }
        let blockedDocument = await blockedStore.currentDocument()
        XCTAssertEqual(blockedDocument, MetadataDocument())
    }

    func testCommandSnippetBackupRestoresAndInvalidDefinitionDoesNotMutate() async throws {
        let fixture = try BackupFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fastKDF)
        let sourceStore = try MetadataStore(fileURL: fixture.sourceMetadataURL)
        let snippet = try CommandSnippet(
            name: "Inspect service",
            summary: "Read service state",
            commandTemplate: "systemctl status {{service}}",
            variables: [
                CommandSnippetVariable(
                    key: "service",
                    label: "Service",
                    kind: .text,
                    required: true
                )
            ],
            riskLevel: .low,
            allowedEnvironments: [.development]
        )
        try await sourceStore.createCommandSnippet(snippet)
        let backup = try await LocalBackupService(store: sourceStore, vault: vault)
            .exportMetadata()
        let destinationStore = try MetadataStore(
            fileURL: fixture.destinationMetadataURL
        )
        let service = LocalBackupService(store: destinationStore, vault: vault)

        try await service.restoreMetadata(backup)

        var restored = await destinationStore.currentDocument()
        XCTAssertEqual(restored.commandSnippets, [snippet])

        var envelope = try JSONDecoder.capsule.decode(
            MetadataBackupEnvelope.self,
            from: backup
        )
        var snippetObject = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: JSONEncoder.capsule.encode(snippet)
            ) as? [String: Any]
        )
        snippetObject["commandTemplate"] = "echo {{missing}}"
        let invalidSnippet = try JSONDecoder.capsule.decode(
            CommandSnippet.self,
            from: JSONSerialization.data(withJSONObject: snippetObject)
        )
        envelope.document.commandSnippets[0] = invalidSnippet
        let invalid = try JSONEncoder.capsule.encode(envelope)
        let original = restored

        await assertCapsule(.invalidBackup) {
            try await service.restoreMetadata(invalid)
        }
        restored = await destinationStore.currentDocument()
        XCTAssertEqual(restored, original)
    }

    private func makeDocument(
        store: MetadataStore,
        vaultEntryID: UUID,
        credentialKind: CredentialKind = .password
    ) async throws -> MetadataDocument {
        let reference = CredentialReference(
            kind: credentialKind,
            vaultEntryID: vaultEntryID,
            displayName: "Reference"
        )
        let host = Host(
            name: "Backup Host",
            hostname: "backup.internal",
            username: "ops",
            credentialReferenceID: reference.id
        )
        try await store.addHost(host, credentialReference: reference)
        try await store.saveKnownHost(
            KnownHostRecord(
                hostID: host.id,
                algorithm: "ssh-ed25519",
                openSSHKey: "ssh-ed25519 public",
                fingerprint: "SHA256:test"
            )
        )
        try await store.saveSnapshot(HostSnapshot(hostID: host.id, latencyMilliseconds: 12))
        try await store.updateSettings(AppSettings(probeTimeoutSeconds: 30))
        return await store.currentDocument()
    }
}

private struct BackupFixture {
    let directory: URL
    let sourceMetadataURL: URL
    let destinationMetadataURL: URL
    let sourceVaultURL: URL
    let vaultURL: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        sourceMetadataURL = directory.appendingPathComponent("source-metadata.json")
        destinationMetadataURL = directory.appendingPathComponent("destination-metadata.json")
        sourceVaultURL = directory.appendingPathComponent("source-credentials.vault")
        vaultURL = directory.appendingPathComponent("credentials.vault")
    }
}

private func assertCapsule(
    _ expected: CapsuleError,
    operation: () async throws -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        try await operation()
        XCTFail("Expected \(expected)", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? CapsuleError, expected, file: file, line: line)
    }
}
