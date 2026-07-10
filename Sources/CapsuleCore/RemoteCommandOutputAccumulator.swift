import Foundation

struct RemoteCommandOutputAccumulator {
    private let policy: RemoteCommandOutputPolicy
    private var standardOutput = Data()
    private var standardError = Data()
    private var exitStatus: Int?

    init(policy: RemoteCommandOutputPolicy) {
        self.policy = policy
    }

    mutating func appendStandardOutput(_ data: Data) throws {
        try validateAppend(
            streamCount: standardOutput.count,
            incomingCount: data.count,
            streamLimit: policy.maximumStandardOutputBytes,
            stream: .standardOutput
        )
        standardOutput.append(data)
    }

    mutating func appendStandardError(_ data: Data) throws {
        try validateAppend(
            streamCount: standardError.count,
            incomingCount: data.count,
            streamLimit: policy.maximumStandardErrorBytes,
            stream: .standardError
        )
        standardError.append(data)
    }

    mutating func receiveExitStatus(_ status: Int) throws {
        guard exitStatus == nil else {
            throw CapsuleError.connectionFailed(.transport)
        }
        exitStatus = status
    }

    func finish() throws -> RemoteCommandCapturedOutput {
        guard let exitStatus else {
            throw CapsuleError.remoteCommandMissingExitStatus
        }
        guard let decodedOutput = String(data: standardOutput, encoding: .utf8) else {
            throw CapsuleError.remoteCommandInvalidEncoding(.standardOutput)
        }
        guard let decodedError = String(data: standardError, encoding: .utf8) else {
            throw CapsuleError.remoteCommandInvalidEncoding(.standardError)
        }
        return RemoteCommandCapturedOutput(
            standardOutput: decodedOutput,
            standardError: decodedError,
            exitStatus: exitStatus
        )
    }

    private func validateAppend(
        streamCount: Int,
        incomingCount: Int,
        streamLimit: Int,
        stream: RemoteCommandOutputStream
    ) throws {
        guard incomingCount <= streamLimit - streamCount else {
            throw CapsuleError.remoteCommandOutputLimitExceeded(stream)
        }
        let combinedCount = standardOutput.count + standardError.count
        guard incomingCount <= policy.maximumCombinedOutputBytes - combinedCount else {
            throw CapsuleError.remoteCommandOutputLimitExceeded(.combined)
        }
    }
}
