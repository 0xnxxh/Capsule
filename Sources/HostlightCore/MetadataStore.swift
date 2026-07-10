import Foundation

public actor MetadataStore {
    private let fileURL: URL
    private var document: MetadataDocument

    public init(emptyFileURL: URL) {
        fileURL = emptyFileURL
        document = MetadataDocument()
    }

    public init(fileURL: URL) throws {
        self.fileURL = fileURL
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                let data = try Data(contentsOf: fileURL)
                let decoded = try JSONDecoder.hostlight.decode(MetadataDocument.self, from: data)
                guard decoded.formatVersion == 1 else {
                    throw HostlightError.unsupportedMetadataVersion(decoded.formatVersion)
                }
                document = decoded
            } catch let error as HostlightError {
                throw error
            } catch {
                throw HostlightError.storageReadFailed
            }
        } else {
            document = MetadataDocument()
        }
    }

    public func currentDocument() -> MetadataDocument {
        document
    }

    public func upsertCredentialReference(_ reference: CredentialReference) throws {
        try update { candidate in
            replaceOrAppend(reference, in: &candidate.credentialReferences)
        }
    }

    public func deleteCredentialReference(id: UUID) throws {
        guard !document.hosts.contains(where: { $0.credentialReferenceID == id }) else {
            throw HostlightError.missingCredentialReference
        }
        try update { candidate in
            candidate.credentialReferences.removeAll { $0.id == id }
        }
    }

    public func addHost(_ host: Host) throws {
        try HostValidator.validate(
            host,
            existingHosts: document.hosts,
            credentialReferences: document.credentialReferences
        )
        try update { candidate in
            candidate.hosts.append(host)
            candidate.auditRecords.append(
                AuditRecord(kind: .hostCreated, hostID: host.id, outcome: .success, summary: "Host created")
            )
        }
    }

    public func addHost(_ host: Host, credentialReference: CredentialReference) throws {
        var references = document.credentialReferences
        replaceOrAppend(credentialReference, in: &references)
        try HostValidator.validate(
            host,
            existingHosts: document.hosts,
            credentialReferences: references
        )
        try update { candidate in
            replaceOrAppend(credentialReference, in: &candidate.credentialReferences)
            candidate.hosts.append(host)
            candidate.auditRecords.append(contentsOf: [
                AuditRecord(
                    kind: .credentialCreated,
                    hostID: host.id,
                    outcome: .success,
                    summary: "Credential Reference created",
                    details: ["credentialKind": credentialReference.kind.rawValue]
                ),
                AuditRecord(kind: .hostCreated, hostID: host.id, outcome: .success, summary: "Host created")
            ])
        }
    }

    public func updateHost(_ host: Host) throws {
        try updateHost(host, credentialReference: nil)
    }

    public func updateHost(_ host: Host, credentialReference: CredentialReference?) throws {
        var references = document.credentialReferences
        if let credentialReference {
            replaceOrAppend(credentialReference, in: &references)
        }
        try HostValidator.validate(
            host,
            existingHosts: document.hosts,
            credentialReferences: references
        )
        guard document.hosts.contains(where: { $0.id == host.id }) else {
            throw HostlightError.storageWriteFailed
        }
        try update { candidate in
            guard let index = candidate.hosts.firstIndex(where: { $0.id == host.id }) else { return }
            if let credentialReference {
                replaceOrAppend(credentialReference, in: &candidate.credentialReferences)
                candidate.auditRecords.append(
                    AuditRecord(
                        kind: .credentialUpdated,
                        hostID: host.id,
                        outcome: .success,
                        summary: "Credential entry updated",
                        details: ["credentialKind": credentialReference.kind.rawValue]
                    )
                )
            }
            candidate.hosts[index] = host
            candidate.auditRecords.append(
                AuditRecord(kind: .hostUpdated, hostID: host.id, outcome: .success, summary: "Host updated")
            )
        }
    }

    public func deleteHost(id: UUID) throws {
        try deleteHost(id: id, credentialReferenceID: nil)
    }

    public func deleteHost(id: UUID, credentialReferenceID: UUID?) throws {
        if let credentialReferenceID,
           document.hosts.contains(where: {
               $0.id != id && $0.credentialReferenceID == credentialReferenceID
           }) {
            throw HostlightError.storageWriteFailed
        }
        try update { candidate in
            candidate.hosts.removeAll { $0.id == id }
            candidate.snapshots.removeAll { $0.hostID == id }
            candidate.knownHosts.removeAll { $0.hostID == id }
            if let credentialReferenceID {
                candidate.credentialReferences.removeAll { $0.id == credentialReferenceID }
                candidate.auditRecords.append(
                    AuditRecord(
                        kind: .credentialDeleted,
                        hostID: id,
                        outcome: .success,
                        summary: "Credential entry deleted"
                    )
                )
            }
            candidate.auditRecords.append(
                AuditRecord(kind: .hostDeleted, hostID: id, outcome: .success, summary: "Host deleted")
            )
        }
    }

    public func saveKnownHost(_ record: KnownHostRecord) throws {
        try update { candidate in replaceOrAppend(record, in: &candidate.knownHosts) }
    }

    public func knownHost(for hostID: UUID) -> KnownHostRecord? {
        document.knownHosts.first { $0.hostID == hostID }
    }

    public func saveSnapshot(_ snapshot: HostSnapshot) throws {
        try update { candidate in
            candidate.snapshots.removeAll { $0.hostID == snapshot.hostID }
            candidate.snapshots.append(snapshot)
        }
    }

    public func saveProbeFailure(hostID: UUID, failure: ProbeFailure) throws {
        try update { candidate in
            if let index = candidate.snapshots.firstIndex(where: { $0.hostID == hostID }) {
                candidate.snapshots[index].failure = failure
            } else {
                candidate.snapshots.append(HostSnapshot(hostID: hostID, failure: failure))
            }
        }
    }

    public func snapshot(for hostID: UUID) -> HostSnapshot? {
        document.snapshots.first { $0.hostID == hostID }
    }

    public func appendAudit(_ record: AuditRecord) throws {
        try update { $0.auditRecords.append(record) }
    }

    public func clearAudit() throws {
        try update { $0.auditRecords.removeAll() }
    }

    public func updateSettings(_ settings: AppSettings) throws {
        try update { $0.settings = settings }
    }

    private func update(_ mutation: (inout MetadataDocument) -> Void) throws {
        var candidate = document
        mutation(&candidate)
        let data = try JSONEncoder.hostlight.encode(candidate)
        try AtomicFileWriter.write(data, to: fileURL)
        document = candidate
    }

    private func replaceOrAppend<T: Identifiable>(_ value: T, in values: inout [T]) where T.ID: Equatable {
        if let index = values.firstIndex(where: { $0.id == value.id }) {
            values[index] = value
        } else {
            values.append(value)
        }
    }
}

extension JSONEncoder {
    static var hostlight: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

extension JSONDecoder {
    static var hostlight: JSONDecoder {
        JSONDecoder()
    }
}
