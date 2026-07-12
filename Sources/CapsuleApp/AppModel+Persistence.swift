import CapsuleCore
import Foundation

extension AppModel {
    func saveSettings(_ settings: AppSettings) async {
        guard ensureWritable() else { return }
        await perform { try await store.updateSettings(settings) }
    }

    func clearAudit() async {
        guard ensureWritable() else { return }
        await perform { try await store.clearAudit() }
    }

    func clearLocalRuntimeHistory() async {
        guard ensureWritable() else { return }
        await perform { try await store.clearLocalRuntimeHistory() }
    }

    func updateLocalRuntimeHistoryRetention(_ limit: Int) async {
        guard ensureWritable() else { return }
        await perform {
            try await store.updateLocalRuntimePreferences(
                LocalRuntimePreferences(historyRetentionLimit: limit)
            )
        }
    }

    func createLocalRuntimePreset(
        name: String,
        payload: LocalRuntimePresetPayload
    ) async {
        guard ensureWritable() else { return }
        await perform {
            try await store.createLocalRuntimePreset(
                LocalRuntimePreset(name: name, payload: payload)
            )
        }
    }

    func deleteLocalRuntimePreset(id: UUID) async {
        guard ensureWritable() else { return }
        await perform { try await store.deleteLocalRuntimePreset(id: id) }
    }

    func show(_ error: Error) {
        alertMessage = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }

    @discardableResult
    func ensureWritable() -> Bool {
        guard !localDataRestoreInProgress else {
            alertMessage = "Wait for the current local data restore to finish."
            return false
        }
        guard startupBlocker == nil else {
            alertMessage = startupBlocker
            return false
        }
        return true
    }

    func beginLocalDataRestore() -> Bool {
        guard ensureWritable() else { return false }
        localDataRestoreInProgress = true
        return true
    }

    func endLocalDataRestore() {
        localDataRestoreInProgress = false
    }

    func perform(_ operation: () async throws -> Void) async {
        do {
            try await operation()
            await reload()
        } catch {
            show(error)
        }
    }
}
