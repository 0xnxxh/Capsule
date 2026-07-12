import Foundation

extension AppleContainerImageActionCoordinator {
    func begin(_ id: UUID) throws {
        guard activeRequestIDs.insert(id).inserted else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
    }

    func appendRequiredAudit(_ record: AuditRecord) async throws {
        do {
            try await auditStore.appendAudit(record)
        } catch {
            throw LocalRuntimeActionFailure.auditPersistenceFailed
        }
    }
}
