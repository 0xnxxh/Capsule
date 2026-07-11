import Foundation

extension AppModel {
    func exportMetadataBackup() async -> Data? {
        do {
            return try await backupService.exportMetadata()
        } catch {
            show(error)
            return nil
        }
    }

    func restoreMetadataBackup(_ data: Data) async -> Bool {
        guard beginLocalDataRestore() else { return false }
        await stopBackgroundRefresh()
        await cancelTerminal()
        await cancelAllRemoteCommands()
        await cancelRemoteDocker()
        do {
            try await backupService.restoreMetadata(data)
            await reload()
            endLocalDataRestore()
            await updateBackgroundRefresh()
            return true
        } catch {
            await reload()
            endLocalDataRestore()
            await updateBackgroundRefresh()
            show(error)
            return false
        }
    }

    func exportEncryptedVaultBackup() async -> Data? {
        do {
            return try await backupService.exportEncryptedVault()
        } catch {
            show(error)
            return nil
        }
    }

    func restoreEncryptedVaultBackup(
        _ data: Data,
        masterPassword: String
    ) async -> Bool {
        guard beginLocalDataRestore() else { return false }
        await stopBackgroundRefresh()
        await cancelTerminal()
        await cancelAllRemoteCommands()
        await cancelRemoteDocker()
        do {
            try await backupService.restoreEncryptedVault(
                data,
                masterPassword: Data(masterPassword.utf8)
            )
            await reload()
            endLocalDataRestore()
            await updateBackgroundRefresh()
            return true
        } catch {
            await reload()
            endLocalDataRestore()
            await updateBackgroundRefresh()
            show(error)
            return false
        }
    }
}
