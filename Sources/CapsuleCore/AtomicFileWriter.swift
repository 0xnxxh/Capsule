import Darwin
import Foundation

enum AtomicFileWriter {
    static func write(_ data: Data, to destination: URL) throws {
        let fileManager = FileManager.default
        let directory = destination.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: NSNumber(value: Int16(0o700))]
            )
            try fileManager.setAttributes(
                [.posixPermissions: NSNumber(value: Int16(0o700))],
                ofItemAtPath: directory.path
            )
            let temporary = directory.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
            defer { try? fileManager.removeItem(at: temporary) }

            try data.write(to: temporary, options: .withoutOverwriting)
            try fileManager.setAttributes(
                [.posixPermissions: NSNumber(value: Int16(0o600))],
                ofItemAtPath: temporary.path
            )
            try synchronizeFile(at: temporary)
            guard rename(temporary.path, destination.path) == 0 else {
                throw CapsuleError.storageWriteFailed
            }
            try synchronizeDirectory(at: directory)
        } catch let error as CapsuleError {
            throw error
        } catch {
            throw CapsuleError.storageWriteFailed
        }
    }

    private static func synchronizeFile(at url: URL) throws {
        let descriptor = open(url.path, O_RDONLY)
        guard descriptor >= 0 else { throw CapsuleError.storageWriteFailed }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else { throw CapsuleError.storageWriteFailed }
    }

    private static func synchronizeDirectory(at url: URL) throws {
        let descriptor = open(url.path, O_RDONLY)
        guard descriptor >= 0 else { throw CapsuleError.storageWriteFailed }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else { throw CapsuleError.storageWriteFailed }
    }
}
