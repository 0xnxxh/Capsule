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
            throw HostlightError.vaultAlreadyExists
        }
        guard !masterPassword.isEmpty else { throw HostlightError.vaultAuthenticationFailed }
        let kdf = parameters ?? Self.moderateParameters(sodium: sodium)
        let newPayload = VaultPayload(formatVersion: Self.formatVersion, entries: [])
        let result = try encrypt(payload: newPayload, masterPassword: masterPassword, parameters: kdf)
        try AtomicFileWriter.write(try JSONEncoder.hostlight.encode(result.envelope), to: fileURL)
        encryptionKey = result.key
        payload = newPayload
        envelope = result.envelope
    }

    public func unlock(masterPassword: Data) throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw HostlightError.vaultMissing
        }
        let loaded = try loadEnvelope()
        let key = try deriveKey(
            masterPassword: masterPassword,
            salt: [UInt8](loaded.salt),
            parameters: loaded.kdf
        )
        let additionalData = authenticatedMetadata(for: loaded)
        guard let plaintext = sodium.aead.xchacha20poly1305ietf.decrypt(
            nonceAndAuthenticatedCipherText: [UInt8](loaded.ciphertext),
            secretKey: key,
            additionalData: additionalData
        ) else {
            zeroize(key)
            throw HostlightError.vaultAuthenticationFailed
        }
        let decoded: VaultPayload
        do {
            decoded = try JSONDecoder.hostlight.decode(VaultPayload.self, from: Data(plaintext))
        } catch {
            zeroize(key)
            throw HostlightError.vaultDamaged
        }
        guard decoded.formatVersion == Self.formatVersion else {
            zeroize(key)
            throw HostlightError.vaultDamaged
        }
        encryptionKey = key
        payload = decoded
        envelope = loaded
    }

    public func lock() {
        if var key = encryptionKey { zeroize(&key) }
        if var currentPayload = payload { zeroize(&currentPayload) }
        encryptionKey = nil
        payload = nil
        envelope = nil
    }

    public func listEntries() throws -> [VaultCredentialEntry] {
        guard let payload else { throw HostlightError.vaultLocked }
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
        guard let payload else { throw HostlightError.vaultLocked }
        guard let entry = payload.entries.first(where: { $0.id == id }) else {
            throw HostlightError.credentialMissing
        }
        return entry
    }

    @discardableResult
    public func addCredential(displayName: String, secret: CredentialSecret) throws -> VaultCredentialEntry {
        guard var payload else { throw HostlightError.vaultLocked }
        let entry = VaultCredentialEntry(displayName: displayName, secret: secret)
        payload.entries.append(entry)
        try save(payload)
        return entry
    }

    public func updateCredential(id: UUID, displayName: String, secret: CredentialSecret) throws {
        guard var payload else { throw HostlightError.vaultLocked }
        guard let index = payload.entries.firstIndex(where: { $0.id == id }) else {
            throw HostlightError.credentialMissing
        }
        payload.entries[index].displayName = displayName
        payload.entries[index].secret = secret
        payload.entries[index].updatedAt = Date()
        try save(payload)
    }

    public func deleteCredential(id: UUID) throws {
        guard var payload else { throw HostlightError.vaultLocked }
        guard let index = payload.entries.firstIndex(where: { $0.id == id }) else {
            throw HostlightError.credentialMissing
        }
        var removed = payload.entries.remove(at: index)
        zeroize(&removed)
        try save(payload)
    }

    public func restoreCredential(_ entry: VaultCredentialEntry) throws {
        guard var payload else { throw HostlightError.vaultLocked }
        if let index = payload.entries.firstIndex(where: { $0.id == entry.id }) {
            payload.entries[index] = entry
        } else {
            payload.entries.append(entry)
        }
        try save(payload)
    }

    public func changeMasterPassword(to newPassword: Data) throws {
        guard let payload, let currentEnvelope = envelope else { throw HostlightError.vaultLocked }
        guard !newPassword.isEmpty else { throw HostlightError.vaultAuthenticationFailed }
        let result = try encrypt(
            payload: payload,
            masterPassword: newPassword,
            parameters: currentEnvelope.kdf
        )
        try AtomicFileWriter.write(try JSONEncoder.hostlight.encode(result.envelope), to: fileURL)
        if var oldKey = encryptionKey { zeroize(&oldKey) }
        encryptionKey = result.key
        envelope = result.envelope
    }

    private func save(_ newPayload: VaultPayload) throws {
        guard let key = encryptionKey, let oldEnvelope = envelope else {
            throw HostlightError.vaultLocked
        }
        let replacement = VaultEnvelope(
            formatVersion: Self.formatVersion,
            algorithm: Self.algorithm,
            kdf: oldEnvelope.kdf,
            salt: oldEnvelope.salt,
            ciphertext: Data(),
            checksum: Data()
        )
        let plaintext = try JSONEncoder.hostlight.encode(newPayload)
        let additionalData = authenticatedMetadata(for: replacement)
        guard let ciphertext: [UInt8] = sodium.aead.xchacha20poly1305ietf.encrypt(
            message: [UInt8](plaintext),
            secretKey: key,
            additionalData: additionalData
        ) else {
            throw HostlightError.storageWriteFailed
        }
        var completed = replacement
        completed.ciphertext = Data(ciphertext)
        completed.checksum = checksum(for: completed)
        try AtomicFileWriter.write(try JSONEncoder.hostlight.encode(completed), to: fileURL)
        payload = newPayload
        envelope = completed
    }

    private func encrypt(
        payload: VaultPayload,
        masterPassword: Data,
        parameters: VaultKDFParameters
    ) throws -> (envelope: VaultEnvelope, key: [UInt8]) {
        let salt = try randomBytes(count: sodium.pwHash.SaltBytes)
        let key = try deriveKey(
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
        let plaintext = try JSONEncoder.hostlight.encode(payload)
        guard let ciphertext: [UInt8] = sodium.aead.xchacha20poly1305ietf.encrypt(
            message: [UInt8](plaintext),
            secretKey: key,
            additionalData: authenticatedMetadata(for: newEnvelope)
        ) else {
            zeroize(key)
            throw HostlightError.storageWriteFailed
        }
        newEnvelope.ciphertext = Data(ciphertext)
        newEnvelope.checksum = checksum(for: newEnvelope)
        return (newEnvelope, key)
    }

    private func loadEnvelope() throws -> VaultEnvelope {
        let loaded: VaultEnvelope
        do {
            loaded = try JSONDecoder.hostlight.decode(VaultEnvelope.self, from: Data(contentsOf: fileURL))
        } catch {
            throw HostlightError.vaultDamaged
        }
        guard loaded.formatVersion == Self.formatVersion,
              loaded.algorithm == Self.algorithm,
              loaded.salt.count == sodium.pwHash.SaltBytes,
              loaded.checksum == checksum(for: loaded)
        else {
            throw HostlightError.vaultDamaged
        }
        return loaded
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
            throw HostlightError.vaultAuthenticationFailed
        }
        return key
    }

    private func authenticatedMetadata(for envelope: VaultEnvelope) -> [UInt8] {
        var data = Data("hostlight-vault".utf8)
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
            throw HostlightError.storageWriteFailed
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

private extension Data {
    mutating func appendInteger(_ value: Int) {
        var integer = Int64(value).bigEndian
        Swift.withUnsafeBytes(of: &integer) { append(contentsOf: $0) }
    }
}

private func zeroize(_ bytes: [UInt8]) {
    var copy = bytes
    zeroize(&copy)
}

private func zeroize(_ bytes: inout [UInt8]) {
    bytes.withUnsafeMutableBytes { buffer in
        guard let baseAddress = buffer.baseAddress else { return }
        sodium_memzero(baseAddress, buffer.count)
    }
    bytes.removeAll(keepingCapacity: false)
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
        password.resetBytes(in: 0..<password.count)
    case .privateKey(var key, var passphrase):
        key.resetBytes(in: 0..<key.count)
        if var value = passphrase {
            value.resetBytes(in: 0..<value.count)
            passphrase = value
        }
    }
}
