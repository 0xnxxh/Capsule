import Foundation
import XCTest
@testable import CapsuleCore

final class CredentialVaultTests: XCTestCase {
    private let password = Data("vault-test-master".utf8)
    private let newPassword = Data("vault-test-new-master".utf8)

    func testCreateLockUnlockAndCredentialLifecycle() async throws {
        let fixture = try VaultFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        let missingState = await vault.state()
        XCTAssertEqual(missingState, .missing)
        try await vault.create(masterPassword: password, parameters: fixture.fastParameters)
        let unlockedState = await vault.state()
        XCTAssertEqual(unlockedState, .unlocked)

        let entry = try await vault.addCredential(
            displayName: "Password credential",
            secret: .password(Data("runtime-secret".utf8))
        )
        let initialSecret = try await vault.credential(id: entry.id)
        XCTAssertEqual(initialSecret, .password(Data("runtime-secret".utf8)))
        let listed = try await vault.listEntries()
        XCTAssertEqual(listed.first?.secret, .password(Data()))

        await vault.lock()
        let lockedState = await vault.state()
        XCTAssertEqual(lockedState, .locked)
        await XCTAssertThrowsCapsule(.vaultLocked) { _ = try await vault.credential(id: entry.id) }
        try await vault.unlock(masterPassword: password)
        let restoredSecret = try await vault.credential(id: entry.id)
        XCTAssertEqual(restoredSecret, .password(Data("runtime-secret".utf8)))

        try await vault.updateCredential(
            id: entry.id,
            displayName: "Updated",
            secret: .password(Data("updated-secret".utf8))
        )
        let updatedSecret = try await vault.credential(id: entry.id)
        XCTAssertEqual(updatedSecret, .password(Data("updated-secret".utf8)))
        try await vault.deleteCredential(id: entry.id)
        await XCTAssertThrowsCapsule(.credentialMissing) { _ = try await vault.credential(id: entry.id) }
    }

    func testWrongPasswordDoesNotModifyVault() async throws {
        let fixture = try VaultFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fixture.fastParameters)
        _ = try await vault.addCredential(displayName: "Key", secret: .privateKey(Data("key-data".utf8), savedPassphrase: nil))
        await vault.lock()
        let original = try Data(contentsOf: fixture.vaultURL)

        await XCTAssertThrowsCapsule(.vaultAuthenticationFailed) {
            try await vault.unlock(masterPassword: Data("wrong".utf8))
        }
        XCTAssertEqual(try Data(contentsOf: fixture.vaultURL), original)
    }

    func testChangeMasterPasswordReencryptsVault() async throws {
        let fixture = try VaultFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fixture.fastParameters)
        let entry = try await vault.addCredential(
            displayName: "Protected key",
            secret: .privateKey(Data("private-key".utf8), savedPassphrase: Data("passphrase".utf8))
        )
        try await vault.changeMasterPassword(to: newPassword)
        await vault.lock()

        await XCTAssertThrowsCapsule(.vaultAuthenticationFailed) {
            try await vault.unlock(masterPassword: password)
        }
        try await vault.unlock(masterPassword: newPassword)
        let restoredSecret = try await vault.credential(id: entry.id)
        XCTAssertEqual(
            restoredSecret,
            .privateKey(Data("private-key".utf8), savedPassphrase: Data("passphrase".utf8))
        )
    }

    func testDamagedVaultIsRejectedAndFileIsOwnerOnly() async throws {
        let fixture = try VaultFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fixture.fastParameters)
        await vault.lock()
        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.vaultURL.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let directoryAttributes = try FileManager.default.attributesOfItem(
            atPath: fixture.directory.path
        )
        XCTAssertEqual((directoryAttributes[.posixPermissions] as? NSNumber)?.intValue, 0o700)

        var data = try Data(contentsOf: fixture.vaultURL)
        data[data.startIndex] ^= 1
        try data.write(to: fixture.vaultURL)
        await XCTAssertThrowsCapsule(.vaultDamaged) {
            try await vault.unlock(masterPassword: password)
        }
    }

    func testFailedMasterPasswordChangePreservesOriginalVault() async throws {
        let fixture = try VaultFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fixture.fastParameters)
        let entry = try await vault.addCredential(
            displayName: "Preserved",
            secret: .password(Data("preserved-secret".utf8))
        )
        let original = try Data(contentsOf: fixture.vaultURL)

        await XCTAssertThrowsCapsule(.vaultAuthenticationFailed) {
            try await vault.changeMasterPassword(to: Data())
        }
        XCTAssertEqual(try Data(contentsOf: fixture.vaultURL), original)
        await vault.lock()
        try await vault.unlock(masterPassword: password)
        let restored = try await vault.credential(id: entry.id)
        XCTAssertEqual(
            restored,
            .password(Data("preserved-secret".utf8))
        )
    }

    func testCreateRejectsUnsupportedKDFParametersBeforeWriting() async throws {
        let fixture = try VaultFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)

        await XCTAssertThrowsCapsule(.vaultDamaged) {
            try await vault.create(
                masterPassword: password,
                parameters: VaultKDFParameters(operationsLimit: 0, memoryLimit: 1)
            )
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.vaultURL.path))
    }

    func testDeletedCredentialCanBeRestoredWithSameIdentifier() async throws {
        let fixture = try VaultFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(masterPassword: password, parameters: fixture.fastParameters)
        let entry = try await vault.addCredential(
            displayName: "Rollback entry",
            secret: .password(Data("rollback-secret".utf8))
        )

        try await vault.deleteCredential(id: entry.id)
        try await vault.restoreCredential(entry)
        let restored = try await vault.credentialEntry(id: entry.id)
        XCTAssertEqual(restored, entry)
    }
}

private struct VaultFixture {
    let directory: URL
    let vaultURL: URL
    let fastParameters = VaultKDFParameters(operationsLimit: 2, memoryLimit: 67_108_864)

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        vaultURL = directory.appendingPathComponent("credentials.vault")
    }
}

private func XCTAssertThrowsCapsule(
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
