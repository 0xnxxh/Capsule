import Foundation

struct ProbeOutputAccumulator {
    private let maximumBytes: Int
    private var output = Data()
    private var exitStatus: Int?

    init(maximumBytes: Int) {
        precondition(maximumBytes > 0)
        self.maximumBytes = maximumBytes
    }

    mutating func appendStdout(_ data: Data) throws {
        guard output.count + data.count <= maximumBytes else {
            throw CapsuleError.probeOutputTooLarge
        }
        output.append(data)
    }

    mutating func receiveStderr(_ data: Data) throws {
        guard data.isEmpty else { throw CapsuleError.probeStandardError }
    }

    mutating func receiveExitStatus(_ status: Int) throws {
        exitStatus = status
        guard status == 0 else { throw CapsuleError.probeRemoteExit(status) }
    }

    func finish() throws -> Data {
        guard exitStatus == 0 else { throw CapsuleError.probeMissingExitStatus }
        return output
    }
}
