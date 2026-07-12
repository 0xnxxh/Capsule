import Darwin
import Foundation

public actor LocalProcessRunner: LocalProcessRunning {
    private struct Operation {
        let process: Process
        var terminalFailure: LocalProcessFailure?
    }

    private var operations: [UUID: Operation] = [:]
    private var peakOperations = 0

    public init() {}

    public func execute(_ request: LocalProcessRequest) async throws -> LocalProcessResult {
        let runtime = makeRuntime(for: request)
        let startedAt = ContinuousClock.now
        try start(runtime.process, requestID: request.id)
        let outputTask = Task {
            try await self.captureOutput(
                requestID: request.id,
                standardOutput: runtime.standardOutput.fileHandleForReading,
                standardError: runtime.standardError.fileHandleForReading,
                policy: request.outputPolicy
            )
        }
        let timeoutTask = timeoutTask(for: request)
        let processTermination = await waitForTermination(
            runtime.termination,
            requestID: request.id
        )
        timeoutTask.cancel()
        let captured = try await finishOutput(outputTask, requestID: request.id)
        let terminalFailure = operations.removeValue(forKey: request.id)?.terminalFailure
        if let terminalFailure {
            throw terminalFailure
        }
        guard let processTermination else {
            throw LocalProcessFailure.ioFailure
        }
        return makeResult(
            request: request,
            captured: captured,
            termination: processTermination,
            duration: startedAt.duration(to: .now)
        )
    }

    private struct Runtime {
        let process: Process
        let standardOutput: Pipe
        let standardError: Pipe
        let termination: AsyncStream<(Process.TerminationReason, Int32)>
    }

    private func makeRuntime(for request: LocalProcessRequest) -> Runtime {
        let process = Process()
        let standardOutput = Pipe()
        let standardError = Pipe()
        process.executableURL = request.executableURL
        process.arguments = request.arguments
        process.environment = request.environment.values
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = standardOutput
        process.standardError = standardError
        let termination = AsyncStream<(Process.TerminationReason, Int32)> { continuation in
            process.terminationHandler = { process in
                continuation.yield((process.terminationReason, process.terminationStatus))
                continuation.finish()
            }
        }
        return Runtime(
            process: process,
            standardOutput: standardOutput,
            standardError: standardError,
            termination: termination
        )
    }

    private func start(_ process: Process, requestID: UUID) throws {
        do {
            try process.run()
        } catch {
            throw LocalProcessFailure.launchFailed
        }
        operations[requestID] = Operation(process: process, terminalFailure: nil)
        peakOperations = max(peakOperations, operations.count)
    }

    private func timeoutTask(for request: LocalProcessRequest) -> Task<Void, Never> {
        Task {
            do {
                try await Task.sleep(for: .seconds(request.timeoutSeconds))
                self.stop(requestID: request.id, failure: .timedOut)
            } catch {}
        }
    }

    private func waitForTermination(
        _ termination: AsyncStream<(Process.TerminationReason, Int32)>,
        requestID: UUID
    ) async -> (Process.TerminationReason, Int32)? {
        await withTaskCancellationHandler {
            var iterator = termination.makeAsyncIterator()
            return await iterator.next()
        } onCancel: {
            Task { await self.cancel(requestID: requestID) }
        }
    }

    private func finishOutput(
        _ outputTask: Task<(String, String), Error>,
        requestID: UUID
    ) async throws -> (String, String) {
        do {
            return try await outputTask.value
        } catch let failure as LocalProcessFailure {
            stop(requestID: requestID, failure: failure)
            operations.removeValue(forKey: requestID)
            throw failure
        } catch {
            stop(requestID: requestID, failure: .ioFailure)
            operations.removeValue(forKey: requestID)
            throw LocalProcessFailure.ioFailure
        }
    }

    private func makeResult(
        request: LocalProcessRequest,
        captured: (String, String),
        termination: (Process.TerminationReason, Int32),
        duration: Duration
    ) -> LocalProcessResult {
        LocalProcessResult(
            requestID: request.id,
            executableURL: request.executableURL,
            arguments: request.arguments,
            standardOutput: captured.0,
            standardError: captured.1,
            terminationReason: termination.0 == .exit ? .exit : .signal,
            terminationStatus: termination.1,
            durationMilliseconds: duration.milliseconds
        )
    }

    public func cancel(requestID: UUID) {
        stop(requestID: requestID, failure: .cancelled)
    }

    public func cancelAll() {
        for requestID in operations.keys {
            stop(requestID: requestID, failure: .cancelled)
        }
    }

    public func activity() -> LocalProcessActivity {
        LocalProcessActivity(
            activeOperations: operations.count,
            peakOperations: peakOperations
        )
    }

    private func stop(requestID: UUID, failure: LocalProcessFailure) {
        guard var operation = operations[requestID] else { return }
        if operation.terminalFailure == nil {
            operation.terminalFailure = failure
            operations[requestID] = operation
        }
        guard operation.process.isRunning else { return }
        operation.process.terminate()
        let processID = operation.process.processIdentifier
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            if self.operations[requestID]?.process.isRunning == true {
                kill(processID, SIGKILL)
            }
        }
    }

    private func captureOutput(
        requestID: UUID,
        standardOutput: FileHandle,
        standardError: FileHandle,
        policy: LocalProcessOutputPolicy
    ) async throws -> (String, String) {
        async let output = Self.read(
            standardOutput,
            stream: .standardOutput,
            streamLimit: policy.maximumStandardOutputBytes,
            combinedLimit: policy.maximumCombinedOutputBytes
        )
        async let error = Self.read(
            standardError,
            stream: .standardError,
            streamLimit: policy.maximumStandardErrorBytes,
            combinedLimit: policy.maximumCombinedOutputBytes
        )
        do {
            let data = try await (output, error)
            guard data.0.count + data.1.count <= policy.maximumCombinedOutputBytes else {
                throw LocalProcessFailure.outputLimitExceeded(.combined)
            }
            guard let outputText = String(data: data.0, encoding: .utf8) else {
                throw LocalProcessFailure.invalidEncoding(.standardOutput)
            }
            guard let errorText = String(data: data.1, encoding: .utf8) else {
                throw LocalProcessFailure.invalidEncoding(.standardError)
            }
            return (outputText, errorText)
        } catch let failure as LocalProcessFailure {
            stop(requestID: requestID, failure: failure)
            throw failure
        } catch {
            stop(requestID: requestID, failure: .ioFailure)
            throw LocalProcessFailure.ioFailure
        }
    }

    private nonisolated static func read(
        _ handle: FileHandle,
        stream: LocalProcessOutputStream,
        streamLimit: Int,
        combinedLimit: Int
    ) async throws -> Data {
        try await Task.detached {
            var data = Data()
            do {
                while let chunk = try handle.read(upToCount: 8 * 1_024), !chunk.isEmpty {
                    guard chunk.count <= streamLimit - data.count,
                          chunk.count <= combinedLimit - data.count else {
                        throw LocalProcessFailure.outputLimitExceeded(stream)
                    }
                    data.append(chunk)
                }
                return data
            } catch let failure as LocalProcessFailure {
                throw failure
            } catch {
                throw LocalProcessFailure.ioFailure
            }
        }.value
    }
}

private extension Duration {
    var milliseconds: Double {
        let components = self.components
        return Double(components.seconds) * 1_000
            + Double(components.attoseconds) / 1_000_000_000_000_000
    }
}
