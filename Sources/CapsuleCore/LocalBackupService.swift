import Foundation

public struct MetadataBackupEnvelope: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var exportedAt: Date
    public var document: MetadataDocument

    public init(
        formatVersion: Int = 1,
        exportedAt: Date = Date(),
        document: MetadataDocument
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.document = document
    }
}

public actor LocalBackupService {
    private static let maximumBackupBytes = 16 * 1_024 * 1_024

    private let store: MetadataStore
    private let vault: EncryptedCredentialVault

    public init(store: MetadataStore, vault: EncryptedCredentialVault) {
        self.store = store
        self.vault = vault
    }

    public func exportMetadata() async throws -> Data {
        try JSONEncoder.capsule.encode(
            MetadataBackupEnvelope(document: await store.currentDocument())
        )
    }

    public func restoreMetadata(_ data: Data) async throws {
        guard data.count <= Self.maximumBackupBytes else {
            throw CapsuleError.invalidBackup
        }
        let envelope: MetadataBackupEnvelope
        do {
            envelope = try JSONDecoder.capsule.decode(MetadataBackupEnvelope.self, from: data)
        } catch {
            throw CapsuleError.invalidBackup
        }
        guard envelope.formatVersion == 1 else {
            throw CapsuleError.unsupportedBackupVersion(envelope.formatVersion)
        }
        var restoredDocument = try MetadataStore.migrate(envelope.document)
        let restoredAt = Date()
        for index in restoredDocument.snapshots.indices
            where restoredDocument.snapshots[index].sampledAt != nil {
            restoredDocument.snapshots[index].restoredAt = restoredAt
        }
        try MetadataStore.validate(restoredDocument)
        try await vault.validateCredentialReferences(
            restoredDocument.credentialReferences
        )
        try await store.replaceDocument(restoredDocument)
    }

    public func exportEncryptedVault() async throws -> Data {
        try await vault.exportEncryptedBackup()
    }

    public func restoreEncryptedVault(
        _ data: Data,
        masterPassword: Data
    ) async throws {
        let document = await store.currentDocument()
        try await vault.restoreEncryptedBackup(
            data,
            masterPassword: masterPassword,
            requiredReferences: document.credentialReferences
        )
    }
}
