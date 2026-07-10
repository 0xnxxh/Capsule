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
                let decoded = try JSONDecoder.capsule.decode(MetadataDocument.self, from: data)
                guard decoded.formatVersion == 1 else {
                    throw CapsuleError.unsupportedMetadataVersion(decoded.formatVersion)
                }
                do {
                    try Self.validate(decoded)
                } catch {
                    throw CapsuleError.storageReadFailed
                }
                document = decoded
            } catch let error as CapsuleError {
                throw error
            } catch {
                throw CapsuleError.storageReadFailed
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
            throw CapsuleError.missingCredentialReference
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
            throw CapsuleError.storageWriteFailed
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
            throw CapsuleError.storageWriteFailed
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

    public func recordProbeSuccess(_ snapshot: HostSnapshot) throws {
        try Task.checkCancellation()
        try update { candidate in
            candidate.snapshots.removeAll { $0.hostID == snapshot.hostID }
            candidate.snapshots.append(snapshot)
            candidate.auditRecords.append(
                AuditRecord(
                    kind: .probeSucceeded,
                    hostID: snapshot.hostID,
                    outcome: .success,
                    summary: "Read-only probe succeeded"
                )
            )
        }
    }

    public func saveProbeFailure(
        hostID: UUID,
        failure: ProbeFailure,
        attemptedAt: Date = Date()
    ) throws {
        try update { candidate in
            applyProbeFailure(
                hostID: hostID,
                failure: failure,
                attemptedAt: attemptedAt,
                to: &candidate
            )
        }
    }

    public func recordProbeFailure(
        hostID: UUID,
        failure: ProbeFailure,
        attemptedAt: Date = Date()
    ) throws {
        try Task.checkCancellation()
        try update { candidate in
            applyProbeFailure(
                hostID: hostID,
                failure: failure,
                attemptedAt: attemptedAt,
                to: &candidate
            )
            candidate.auditRecords.append(contentsOf: [
                AuditRecord(
                    kind: .connectionFailed,
                    hostID: hostID,
                    outcome: .failure,
                    summary: failure.message,
                    details: ["stage": failure.stage.rawValue]
                ),
                AuditRecord(
                    kind: .probeFailed,
                    hostID: hostID,
                    outcome: .failure,
                    summary: failure.message,
                    details: ["stage": failure.stage.rawValue]
                )
            ])
        }
    }

    public func snapshot(for hostID: UUID) -> HostSnapshot? {
        document.snapshots.first { $0.hostID == hostID }
    }

    public func createCommandSnippet(_ snippet: CommandSnippet) throws {
        try CommandSnippet.validate(snippet)
        guard !containsSnippetName(snippet.name) else {
            throw CapsuleError.duplicateCommandSnippet
        }
        try Task.checkCancellation()
        try update { candidate in
            candidate.commandSnippets.append(snippet)
            candidate.auditRecords.append(
                snippetAudit(
                    kind: .commandSnippetCreated,
                    snippet: snippet,
                    summary: "Command Snippet created"
                )
            )
        }
    }

    public func updateCommandSnippet(_ snippet: CommandSnippet) throws {
        try CommandSnippet.validate(snippet)
        guard document.commandSnippets.contains(where: { $0.id == snippet.id }) else {
            throw CapsuleError.commandSnippetMissing
        }
        guard !containsSnippetName(snippet.name, excluding: snippet.id) else {
            throw CapsuleError.duplicateCommandSnippet
        }
        try Task.checkCancellation()
        try update { candidate in
            guard let index = candidate.commandSnippets.firstIndex(
                where: { $0.id == snippet.id }
            ) else { return }
            candidate.commandSnippets[index] = snippet
            candidate.auditRecords.append(
                snippetAudit(
                    kind: .commandSnippetUpdated,
                    snippet: snippet,
                    summary: "Command Snippet updated"
                )
            )
        }
    }

    public func deleteCommandSnippet(id: UUID) throws {
        guard let snippet = document.commandSnippets.first(
            where: { $0.id == id }
        ) else {
            throw CapsuleError.commandSnippetMissing
        }
        try Task.checkCancellation()
        try update { candidate in
            candidate.commandSnippets.removeAll { $0.id == id }
            candidate.auditRecords.append(
                snippetAudit(
                    kind: .commandSnippetDeleted,
                    snippet: snippet,
                    summary: "Command Snippet deleted"
                )
            )
        }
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

    public func replaceDocument(_ replacement: MetadataDocument) throws {
        try Self.validate(replacement)
        let data = try JSONEncoder.capsule.encode(replacement)
        try AtomicFileWriter.write(data, to: fileURL)
        document = replacement
    }

    static func validate(_ candidate: MetadataDocument) throws {
        guard candidate.formatVersion == 1,
              Set(candidate.hosts.map(\.id)).count == candidate.hosts.count,
              Set(candidate.credentialReferences.map(\.id)).count == candidate.credentialReferences.count,
              Set(candidate.knownHosts.map(\.hostID)).count == candidate.knownHosts.count,
              Set(candidate.snapshots.map(\.hostID)).count == candidate.snapshots.count,
              Set(candidate.commandSnippets.map(\.id)).count
                == candidate.commandSnippets.count,
              Set(candidate.commandSnippets.map {
                  CommandSnippet.normalizedName($0.name)
              }).count == candidate.commandSnippets.count else {
            throw CapsuleError.invalidBackup
        }
        let hostIDs = Set(candidate.hosts.map(\.id))
        let referenceIDs = Set(candidate.credentialReferences.map(\.id))
        guard candidate.hosts.allSatisfy({ referenceIDs.contains($0.credentialReferenceID) }),
              candidate.knownHosts.allSatisfy({ hostIDs.contains($0.hostID) }),
              candidate.snapshots.allSatisfy({ hostIDs.contains($0.hostID) }) else {
            throw CapsuleError.invalidBackup
        }
        for host in candidate.hosts {
            do {
                try HostValidator.validate(
                    host,
                    existingHosts: candidate.hosts,
                    credentialReferences: candidate.credentialReferences
                )
            } catch {
                throw CapsuleError.invalidBackup
            }
        }
        guard candidate.snapshots.allSatisfy(Self.isValidSnapshot) else {
            throw CapsuleError.invalidBackup
        }
        guard (1...60).contains(candidate.settings.probeTimeoutSeconds) else {
            throw CapsuleError.invalidBackup
        }
        do {
            try candidate.commandSnippets.forEach(CommandSnippet.validate)
        } catch {
            throw CapsuleError.invalidBackup
        }
    }

    private static func isValidSnapshot(_ snapshot: HostSnapshot) -> Bool {
        guard isNonnegative(snapshot.latencyMilliseconds),
              isPercentage(snapshot.cpuPercent),
              isPercentage(snapshot.memoryPercent),
              isPercentage(snapshot.diskPercent),
              isNonnegative(snapshot.uptimeSeconds) else {
            return false
        }
        if let sampledAt = snapshot.sampledAt {
            _ = sampledAt
            return snapshot.failure == nil || snapshot.lastAttemptedAt != nil
        }
        return snapshot.failure != nil
            && snapshot.lastAttemptedAt != nil
            && snapshot.restoredAt == nil
            && snapshot.latencyMilliseconds == nil
            && snapshot.cpuPercent == nil
            && snapshot.memoryPercent == nil
            && snapshot.diskPercent == nil
            && snapshot.uptimeSeconds == nil
            && snapshot.fieldErrors.isEmpty
    }

    private static func isPercentage(_ value: Double?) -> Bool {
        guard let value else { return true }
        return value.isFinite && (0...100).contains(value)
    }

    private static func isNonnegative(_ value: Double?) -> Bool {
        guard let value else { return true }
        return value.isFinite && value >= 0
    }

    private func update(_ mutation: (inout MetadataDocument) -> Void) throws {
        var candidate = document
        mutation(&candidate)
        do {
            try Self.validate(candidate)
        } catch {
            throw CapsuleError.storageWriteFailed
        }
        let data = try JSONEncoder.capsule.encode(candidate)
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

    private func containsSnippetName(
        _ name: String,
        excluding excludedID: UUID? = nil
    ) -> Bool {
        let normalized = CommandSnippet.normalizedName(name)
        return document.commandSnippets.contains {
            $0.id != excludedID
                && CommandSnippet.normalizedName($0.name) == normalized
        }
    }

    private func snippetAudit(
        kind: AuditKind,
        snippet: CommandSnippet,
        summary: String
    ) -> AuditRecord {
        AuditRecord(
            kind: kind,
            outcome: .success,
            summary: summary,
            details: [
                "snippetID": snippet.id.uuidString,
                "risk": snippet.riskLevel.rawValue
            ]
        )
    }

    private func applyProbeFailure(
        hostID: UUID,
        failure: ProbeFailure,
        attemptedAt: Date,
        to candidate: inout MetadataDocument
    ) {
        if let index = candidate.snapshots.firstIndex(where: { $0.hostID == hostID }) {
            candidate.snapshots[index].failure = failure
            candidate.snapshots[index].lastAttemptedAt = attemptedAt
        } else {
            candidate.snapshots.append(
                HostSnapshot(
                    hostID: hostID,
                    sampledAt: nil,
                    lastAttemptedAt: attemptedAt,
                    failure: failure
                )
            )
        }
    }
}

extension JSONEncoder {
    static var capsule: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

extension JSONDecoder {
    static var capsule: JSONDecoder {
        JSONDecoder()
    }
}
