import Clibsodium
import Crypto
import Foundation
import Sodium

public enum CredentialSecret: Codable, Equatable, Sendable {
    case password(Data)
    case privateKey(Data, savedPassphrase: Data?)

    public var kind: CredentialKind {
        switch self {
        case .password: .password
        case .privateKey(_, let passphrase): passphrase == nil ? .privateKey : .privateKeyWithPassphrase
        }
    }
}

public struct VaultCredentialEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var displayName: String
    public var secret: CredentialSecret
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        displayName: String,
        secret: CredentialSecret,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.secret = secret
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct VaultKDFParameters: Codable, Equatable, Sendable {
    public var operationsLimit: Int
    public var memoryLimit: Int

    public init(operationsLimit: Int, memoryLimit: Int) {
        self.operationsLimit = operationsLimit
        self.memoryLimit = memoryLimit
    }
}

struct VaultEnvelope: Codable, Equatable, Sendable {
    var formatVersion: Int
    var algorithm: String
    var kdf: VaultKDFParameters
    var salt: Data
    var ciphertext: Data
    var checksum: Data
}

private struct VaultPayload: Codable, Equatable, Sendable {
    var formatVersion: Int
    var entries: [VaultCredentialEntry]
}

public actor EncryptedCredentialVault {
    public enum State: Equatable, Sendable {
        case missing
        case locked
        case unlocked
    }

    private static let formatVersion = 1
    private static let algorithm = "argon2id13+xchacha20poly1305ietf"
    private static let maximumEnvelopeBytes = 16 * 1_024 * 1_024

    private let fileURL: URL
    private let sodium = Sodium()
    private var encryptionKey: [UInt8]?
    private var payload: VaultPayload?
    private var envelope: VaultEnvelope?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func state() -> State {
        if payload != nil { return .unlocked }
        return FileManager.default.fileExists(atPath: fileURL.path) ? .locked : .missing
    }

    public func create(masterPassword: Data, parameters: VaultKDFParameters? = nil) throws {
        guard !FileManager.default.fileExists(atPath: fileURL.path) else {
            throw CapsuleError.vaultAlreadyExists
        }
        guard !masterPassword.isEmpty else { throw CapsuleError.vaultAuthenticationFailed }
        let kdf = parameters ?? Self.moderateParameters(sodium: sodium)
        guard isSupportedKDF(kdf) else { throw CapsuleError.vaultDamaged }
        let newPayload = VaultPayload(formatVersion: Self.formatVersion, entries: [])
        let result = try encrypt(payload: newPayload, masterPassword: masterPassword, parameters: kdf)
        try AtomicFileWriter.write(try JSONEncoder.capsule.encode(result.envelope), to: fileURL)
        encryptionKey = result.key
        payload = newPayload
        envelope = result.envelope
    }

    public func unlock(masterPassword: Data) throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw CapsuleError.vaultMissing
        }
        let loaded = try loadEnvelope()
        let result = try decrypt(loaded, masterPassword: masterPassword)
        encryptionKey = result.key
        payload = result.payload
        envelope = loaded
    }

    public func lock() {
        var key = encryptionKey
        var currentPayload = payload
        encryptionKey = nil
        payload = nil
        if var value = key {
            key = nil
            zeroize(&value)
        }
        if var value = currentPayload {
            currentPayload = nil
            zeroize(&value)
        }
        envelope = nil
    }

    public func listEntries() throws -> [VaultCredentialEntry] {
        guard let payload else { throw CapsuleError.vaultLocked }
        return payload.entries.map { entry in
            VaultCredentialEntry(
                id: entry.id,
                displayName: entry.displayName,
                secret: redactedSecret(for: entry.secret),
                createdAt: entry.createdAt,
                updatedAt: entry.updatedAt
            )
        }
    }

    public func credential(id: UUID) throws -> CredentialSecret {
        try credentialEntry(id: id).secret
    }

    public func credentialEntry(id: UUID) throws -> VaultCredentialEntry {
        guard let payload else { throw CapsuleError.vaultLocked }
        guard let entry = payload.entries.first(where: { $0.id == id }) else {
            throw CapsuleError.credentialMissing
        }
        return entry
    }

    public func validateCredentialIDs(_ requiredIDs: Set<UUID>) throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw CapsuleError.vaultMissing
        }
        let loaded = try loadEnvelope()
        guard let payload, let envelope else { throw CapsuleError.vaultLocked }
        guard loaded == envelope else { throw CapsuleError.vaultDamaged }
        guard requiredIDs.isSubset(of: Set(payload.entries.map(\.id))) else {
            throw CapsuleError.vaultCredentialMismatch
        }
    }

    public func validateCredentialReferences(
        _ references: [CredentialReference]
    ) throws {
        try validateCredentialIDs(Set(references.map(\.vaultEntryID)))
        guard let payload else { throw CapsuleError.vaultLocked }
        guard Self.matches(references: references, entries: payload.entries) else {
            throw CapsuleError.vaultCredentialMismatch
        }
    }

    public func exportEncryptedBackup() throws -> Data {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw CapsuleError.vaultMissing
        }
        do {
            let data = try Data(contentsOf: fileURL)
            _ = try decodeEnvelope(data)
            return data
        } catch let error as CapsuleError {
            throw error
        } catch {
            throw CapsuleError.vaultDamaged
        }
    }

    public func restoreEncryptedBackup(
        _ data: Data,
        masterPassword: Data,
        requiredReferences: [CredentialReference]
    ) throws {
        guard data.count <= Self.maximumEnvelopeBytes else {
            throw CapsuleError.vaultDamaged
        }
        let candidate = try decodeEnvelope(data)
        var result = try decrypt(candidate, masterPassword: masterPassword)
        defer {
            zeroize(&result.key)
            zeroize(&result.payload)
        }
        guard Self.matches(
            references: requiredReferences,
            entries: result.payload.entries
        ) else {
            throw CapsuleError.vaultCredentialMismatch
        }

        try AtomicFileWriter.write(data, to: fileURL)
        lock()
    }
    private static func matches(
        references: [CredentialReference],
        entries: [VaultCredentialEntry]
    ) -> Bool {
        guard Set(entries.map(\.id)).count == entries.count else { return false }
        let entriesByID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        return references.allSatisfy { reference in
            guard let entry = entriesByID[reference.vaultEntryID] else { return false }
            switch (reference.kind, entry.secret) {
            case (.password, .password),
                 (.privateKey, .privateKey),
                 (.privateKeyWithPassphrase, .privateKey):
                return true
            default:
                return false
            }
        }
    }

    @discardableResult
    public func addCredential(displayName: String, secret: CredentialSecret) throws -> VaultCredentialEntry {
        guard var payload else { throw CapsuleError.vaultLocked }
        let entry = VaultCredentialEntry(displayName: displayName, secret: secret)
        payload.entries.append(entry)
        try save(payload)
        return entry
    }

    public func updateCredential(id: UUID, displayName: String, secret: CredentialSecret) throws {
        guard var payload else { throw CapsuleError.vaultLocked }
        guard let index = payload.entries.firstIndex(where: { $0.id == id }) else {
            throw CapsuleError.credentialMissing
        }
        payload.entries[index].displayName = displayName
        payload.entries[index].secret = secret
        payload.entries[index].updatedAt = Date()
        try save(payload)
    }

    public func deleteCredential(id: UUID) throws {
        guard var payload else { throw CapsuleError.vaultLocked }
        guard let index = payload.entries.firstIndex(where: { $0.id == id }) else {
            throw CapsuleError.credentialMissing
        }
        var removed = payload.entries.remove(at: index)
        zeroize(&removed)
        try save(payload)
    }

    public func restoreCredential(_ entry: VaultCredentialEntry) throws {
        guard var payload else { throw CapsuleError.vaultLocked }
        if let index = payload.entries.firstIndex(where: { $0.id == entry.id }) {
            payload.entries[index] = entry
        } else {
            payload.entries.append(entry)
        }
        try save(payload)
    }

    public func changeMasterPassword(to newPassword: Data) throws {
        guard let payload, let currentEnvelope = envelope else { throw CapsuleError.vaultLocked }
        guard !newPassword.isEmpty else { throw CapsuleError.vaultAuthenticationFailed }
        let result = try encrypt(
            payload: payload,
            masterPassword: newPassword,
            parameters: currentEnvelope.kdf
        )
        try AtomicFileWriter.write(try JSONEncoder.capsule.encode(result.envelope), to: fileURL)
        var oldKey = encryptionKey
        encryptionKey = nil
        if var value = oldKey {
            oldKey = nil
            zeroize(&value)
        }
        encryptionKey = result.key
        envelope = result.envelope
    }

    private func save(_ newPayload: VaultPayload) throws {
        guard let key = encryptionKey, let oldEnvelope = envelope else {
            throw CapsuleError.vaultLocked
        }
        let replacement = VaultEnvelope(
            formatVersion: Self.formatVersion,
            algorithm: Self.algorithm,
            kdf: oldEnvelope.kdf,
            salt: oldEnvelope.salt,
            ciphertext: Data(),
            checksum: Data()
        )
        let plaintext = try JSONEncoder.capsule.encode(newPayload)
        let additionalData = authenticatedMetadata(for: replacement)
        guard let ciphertext: [UInt8] = sodium.aead.xchacha20poly1305ietf.encrypt(
            message: [UInt8](plaintext),
            secretKey: key,
            additionalData: additionalData
        ) else {
            throw CapsuleError.storageWriteFailed
        }
        var completed = replacement
        completed.ciphertext = Data(ciphertext)
        completed.checksum = checksum(for: completed)
        try AtomicFileWriter.write(try JSONEncoder.capsule.encode(completed), to: fileURL)
        payload = newPayload
        envelope = completed
    }

    private func encrypt(
        payload: VaultPayload,
        masterPassword: Data,
        parameters: VaultKDFParameters
    ) throws -> (envelope: VaultEnvelope, key: [UInt8]) {
        let salt = try randomBytes(count: sodium.pwHash.SaltBytes)
        var key = try deriveKey(
            masterPassword: masterPassword,
            salt: salt,
            parameters: parameters
        )
        var newEnvelope = VaultEnvelope(
            formatVersion: Self.formatVersion,
            algorithm: Self.algorithm,
            kdf: parameters,
            salt: Data(salt),
            ciphertext: Data(),
            checksum: Data()
        )
        let plaintext = try JSONEncoder.capsule.encode(payload)
        guard let ciphertext: [UInt8] = sodium.aead.xchacha20poly1305ietf.encrypt(
            message: [UInt8](plaintext),
            secretKey: key,
            additionalData: authenticatedMetadata(for: newEnvelope)
        ) else {
            zeroize(&key)
            throw CapsuleError.storageWriteFailed
        }
        newEnvelope.ciphertext = Data(ciphertext)
        newEnvelope.checksum = checksum(for: newEnvelope)
        return (newEnvelope, key)
    }

    private func loadEnvelope() throws -> VaultEnvelope {
        do {
            return try decodeEnvelope(Data(contentsOf: fileURL))
        } catch let error as CapsuleError {
            throw error
        } catch {
            throw CapsuleError.vaultDamaged
        }
    }

    private func decodeEnvelope(_ data: Data) throws -> VaultEnvelope {
        let loaded: VaultEnvelope
        do {
            loaded = try JSONDecoder.capsule.decode(VaultEnvelope.self, from: data)
        } catch {
            throw CapsuleError.vaultDamaged
        }
        guard loaded.formatVersion == Self.formatVersion,
              loaded.algorithm == Self.algorithm,
              loaded.salt.count == sodium.pwHash.SaltBytes,
              isSupportedKDF(loaded.kdf),
              loaded.checksum == checksum(for: loaded)
        else {
            throw CapsuleError.vaultDamaged
        }
        return loaded
    }

    private func isSupportedKDF(_ parameters: VaultKDFParameters) -> Bool {
        (sodium.pwHash.OpsLimitInteractive...sodium.pwHash.OpsLimitModerate)
            .contains(parameters.operationsLimit)
            && (sodium.pwHash.MemLimitInteractive...sodium.pwHash.MemLimitModerate)
                .contains(parameters.memoryLimit)
    }

    private func decrypt(
        _ candidate: VaultEnvelope,
        masterPassword: Data
    ) throws -> (payload: VaultPayload, key: [UInt8]) {
        var key = try deriveKey(
            masterPassword: masterPassword,
            salt: [UInt8](candidate.salt),
            parameters: candidate.kdf
        )
        guard let plaintext = sodium.aead.xchacha20poly1305ietf.decrypt(
            nonceAndAuthenticatedCipherText: [UInt8](candidate.ciphertext),
            secretKey: key,
            additionalData: authenticatedMetadata(for: candidate)
        ) else {
            zeroize(&key)
            throw CapsuleError.vaultAuthenticationFailed
        }
        let decoded: VaultPayload
        do {
            decoded = try JSONDecoder.capsule.decode(VaultPayload.self, from: Data(plaintext))
        } catch {
            zeroize(&key)
            throw CapsuleError.vaultDamaged
        }
        guard decoded.formatVersion == Self.formatVersion else {
            zeroize(&key)
            throw CapsuleError.vaultDamaged
        }
        return (decoded, key)
    }

    private func deriveKey(
        masterPassword: Data,
        salt: [UInt8],
        parameters: VaultKDFParameters
    ) throws -> [UInt8] {
        guard let key = sodium.pwHash.hash(
            outputLength: sodium.aead.xchacha20poly1305ietf.KeyBytes,
            passwd: [UInt8](masterPassword),
            salt: salt,
            opsLimit: parameters.operationsLimit,
            memLimit: parameters.memoryLimit,
            alg: .Argon2ID13
        ) else {
            throw CapsuleError.vaultAuthenticationFailed
        }
        return key
    }

    private func authenticatedMetadata(for envelope: VaultEnvelope) -> [UInt8] {
        var data = Data("capsule-vault".utf8)
        data.appendInteger(envelope.formatVersion)
        data.append(Data(envelope.algorithm.utf8))
        data.appendInteger(envelope.kdf.operationsLimit)
        data.appendInteger(envelope.kdf.memoryLimit)
        data.append(envelope.salt)
        return [UInt8](data)
    }

    private func checksum(for envelope: VaultEnvelope) -> Data {
        var data = Data(authenticatedMetadata(for: envelope))
        data.append(envelope.ciphertext)
        return Data(SHA256.hash(data: data))
    }

    private func randomBytes(count: Int) throws -> [UInt8] {
        guard let bytes = sodium.randomBytes.buf(length: count) else {
            throw CapsuleError.storageWriteFailed
        }
        return bytes
    }

    private func redactedSecret(for secret: CredentialSecret) -> CredentialSecret {
        switch secret {
        case .password: .password(Data())
        case .privateKey(_, let passphrase): .privateKey(Data(), savedPassphrase: passphrase == nil ? nil : Data())
        }
    }

    private static func moderateParameters(sodium: Sodium) -> VaultKDFParameters {
        VaultKDFParameters(
            operationsLimit: sodium.pwHash.OpsLimitModerate,
            memoryLimit: sodium.pwHash.MemLimitModerate
        )
    }
}

private func zeroize(_ payload: inout VaultPayload) {
    for index in payload.entries.indices {
        zeroize(&payload.entries[index])
    }
    payload.entries.removeAll(keepingCapacity: false)
}

private func zeroize(_ entry: inout VaultCredentialEntry) {
    switch entry.secret {
    case .password(var password):
        entry.secret = .password(Data())
        password.resetBytes(in: 0..<password.count)
    case .privateKey(var key, var passphrase):
        entry.secret = .privateKey(Data(), savedPassphrase: nil)
        key.resetBytes(in: 0..<key.count)
        if var value = passphrase {
            value.resetBytes(in: 0..<value.count)
            passphrase = value
        }
    }
}
