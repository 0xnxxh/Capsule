import CryptoKit
import Foundation
import XCTest
@testable import CapsuleCore

final class VaultBackupRestoreTests: XCTestCase {
    private let password = Data("backup-master-password".utf8)
    private let fastKDF = VaultKDFParameters(operationsLimit: 2, memoryLimit: 67_108_864)

    func testEncryptedVaultRestoreIsStagedAndReturnsLocked() async throws {
        let fixture = try VaultBackupFixture()
        let entryID = UUID()
        let candidateVault = EncryptedCredentialVault(fileURL: fixture.sourceVaultURL)
        try await candidateVault.create(masterPassword: password, parameters: fastKDF)
        try await candidateVault.restoreCredential(
            VaultCredentialEntry(
                id: entryID,
                displayName: "Restored",
                secret: .password(Data("restored-secret".utf8))
            )
        )
        let candidateBackup = try await candidateVault.exportEncryptedBackup()
        XCTAssertEqual(candidateBackup, try Data(contentsOf: fixture.sourceVaultURL))

        let currentVault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await currentVault.create(masterPassword: password, parameters: fastKDF)
        try await currentVault.restoreCredential(
            VaultCredentialEntry(
                id: entryID,
                displayName: "Current",
                secret: .password(Data("current-secret".utf8))
            )
        )
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        try await addPasswordHost(store: store, vaultEntryID: entryID)
        let service = LocalBackupService(store: store, vault: currentVault)

        try await service.restoreEncryptedVault(candidateBackup, masterPassword: password)
        let restoredState = await currentVault.state()
        XCTAssertEqual(restoredState, .locked)
        try await currentVault.unlock(masterPassword: password)
        let restoredSecret = try await currentVault.credential(id: entryID)
        XCTAssertEqual(restoredSecret, .password(Data("restored-secret".utf8)))
        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.vaultURL.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
    }

    func testEncryptedVaultRestoreRejectsCredentialKindMismatch() async throws {
        let fixture = try VaultBackupFixture()
        let entryID = UUID()
        let candidateVault = EncryptedCredentialVault(fileURL: fixture.sourceVaultURL)
        try await candidateVault.create(masterPassword: password, parameters: fastKDF)
        try await candidateVault.restoreCredential(
            VaultCredentialEntry(
                id: entryID,
                displayName: "Wrong kind",
                secret: .privateKey(Data("not-a-password".utf8), savedPassphrase: nil)
            )
        )
        let candidateBackup = try await candidateVault.exportEncryptedBackup()

        let currentVault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await currentVault.create(masterPassword: password, parameters: fastKDF)
        try await currentVault.restoreCredential(
            VaultCredentialEntry(
                id: entryID,
                displayName: "Current",
                secret: .password(Data("current-secret".utf8))
            )
        )
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        try await addPasswordHost(store: store, vaultEntryID: entryID)
        let originalBytes = try Data(contentsOf: fixture.vaultURL)

        await assertVaultCapsule(.vaultCredentialMismatch) {
            try await LocalBackupService(store: store, vault: currentVault)
                .restoreEncryptedVault(candidateBackup, masterPassword: password)
        }
        XCTAssertEqual(try Data(contentsOf: fixture.vaultURL), originalBytes)
    }

    func testFailedVaultRestorePreservesBytesAndUnlockedPayload() async throws {
        let fixture = try VaultBackupFixture()
        let requiredID = UUID()
        let currentVault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await currentVault.create(masterPassword: password, parameters: fastKDF)
        try await currentVault.restoreCredential(
            VaultCredentialEntry(
                id: requiredID,
                displayName: "Current",
                secret: .password(Data("current-secret".utf8))
            )
        )
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        try await addPasswordHost(store: store, vaultEntryID: requiredID)
        let originalBytes = try Data(contentsOf: fixture.vaultURL)

        let candidateVault = EncryptedCredentialVault(fileURL: fixture.sourceVaultURL)
        try await candidateVault.create(masterPassword: password, parameters: fastKDF)
        let candidateBackup = try await candidateVault.exportEncryptedBackup()
        let service = LocalBackupService(store: store, vault: currentVault)

        await assertVaultCapsule(.vaultAuthenticationFailed) {
            try await service.restoreEncryptedVault(
                candidateBackup,
                masterPassword: Data("wrong".utf8)
            )
        }
        XCTAssertEqual(try Data(contentsOf: fixture.vaultURL), originalBytes)
        var currentSecret = try await currentVault.credential(id: requiredID)
        XCTAssertEqual(currentSecret, .password(Data("current-secret".utf8)))

        await assertVaultCapsule(.vaultCredentialMismatch) {
            try await service.restoreEncryptedVault(candidateBackup, masterPassword: password)
        }
        XCTAssertEqual(try Data(contentsOf: fixture.vaultURL), originalBytes)
        currentSecret = try await currentVault.credential(id: requiredID)
        XCTAssertEqual(currentSecret, .password(Data("current-secret".utf8)))

        var damagedBackup = candidateBackup
        damagedBackup[damagedBackup.startIndex] ^= 1
        await assertVaultCapsule(.vaultDamaged) {
            try await service.restoreEncryptedVault(damagedBackup, masterPassword: password)
        }
        XCTAssertEqual(try Data(contentsOf: fixture.vaultURL), originalBytes)
    }

    func testVaultRestoreRejectsUnsafeKDFBeforePasswordDerivation() async throws {
        let fixture = try VaultBackupFixture()
        let candidateVault = EncryptedCredentialVault(fileURL: fixture.sourceVaultURL)
        try await candidateVault.create(masterPassword: password, parameters: fastKDF)
        let backup = try await candidateVault.exportEncryptedBackup()
        var envelope = try JSONDecoder.capsule.decode(VaultEnvelope.self, from: backup)
        envelope.kdf.operationsLimit = 0
        envelope.checksum = vaultChecksum(envelope)
        let unsafeBackup = try JSONEncoder.capsule.encode(envelope)

        let currentVault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await currentVault.create(masterPassword: password, parameters: fastKDF)
        let store = try MetadataStore(fileURL: fixture.metadataURL)

        await assertVaultCapsule(.vaultDamaged) {
            try await LocalBackupService(store: store, vault: currentVault)
                .restoreEncryptedVault(unsafeBackup, masterPassword: password)
        }
        await assertVaultCapsule(.vaultDamaged) {
            try await LocalBackupService(store: store, vault: currentVault)
                .restoreEncryptedVault(
                    Data(repeating: 0, count: 16 * 1_024 * 1_024 + 1),
                    masterPassword: password
                )
        }
    }

    private func addPasswordHost(store: MetadataStore, vaultEntryID: UUID) async throws {
        let reference = CredentialReference(
            kind: .password,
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
    }
}

private func vaultChecksum(_ envelope: VaultEnvelope) -> Data {
    var data = Data("capsule-vault".utf8)
    appendInteger(envelope.formatVersion, to: &data)
    data.append(Data(envelope.algorithm.utf8))
    appendInteger(envelope.kdf.operationsLimit, to: &data)
    appendInteger(envelope.kdf.memoryLimit, to: &data)
    data.append(envelope.salt)
    data.append(envelope.ciphertext)
    return Data(CryptoKit.SHA256.hash(data: data))
}

private func appendInteger(_ value: Int, to data: inout Data) {
    var integer = Int64(value).bigEndian
    withUnsafeBytes(of: &integer) { data.append(contentsOf: $0) }
}

private struct VaultBackupFixture {
    let directory: URL
    let metadataURL: URL
    let sourceVaultURL: URL
    let vaultURL: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        metadataURL = directory.appendingPathComponent("metadata.json")
        sourceVaultURL = directory.appendingPathComponent("source-credentials.vault")
        vaultURL = directory.appendingPathComponent("credentials.vault")
    }
}

private func assertVaultCapsule(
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
