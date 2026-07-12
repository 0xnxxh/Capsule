import Darwin
import Foundation

public actor OneShotRegistrySecret: Sendable {
    private var value: Data?

    public init(_ value: String) throws {
        let data = Data(value.utf8)
        guard (1...64 * 1_024).contains(data.count), !data.contains(0) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        self.value = data
    }

    public func take() throws -> Data {
        guard let value else { throw LocalRuntimeActionFailure.requestStale }
        self.value = nil
        return value
    }
}

public struct LocalRegistrySecretInputRequest: Sendable,
    CustomStringConvertible, CustomDebugStringConvertible {
    public let base: LocalProcessRequest
    let secret: OneShotRegistrySecret

    init(base: LocalProcessRequest, secret: OneShotRegistrySecret) {
        self.base = base
        self.secret = secret
    }

    public var description: String {
        "LocalRegistrySecretInputRequest(id: \(base.id), secret: <redacted>)"
    }

    public var debugDescription: String { description }
}

public actor LocalRegistrySecretInputRunner {
    private struct Operation {
        let process: Process
        let input: FileHandle
        var terminalFailure: LocalProcessFailure?
    }

    private var operations: [UUID: Operation] = [:]
    private var peakOperations = 0

    public init() {}

    public func execute(
        _ request: LocalRegistrySecretInputRequest
    ) async throws -> LocalProcessResult {
        let runtime = makeRuntime(for: request.base)
        let startedAt = ContinuousClock.now
        var secret = try await request.secret.take()
        defer { secret.resetBytes(in: secret.startIndex..<secret.endIndex) }
        try start(runtime.process, input: runtime.input.fileHandleForWriting, requestID: request.base.id)
        do {
            try runtime.input.fileHandleForWriting.write(contentsOf: secret)
            try runtime.input.fileHandleForWriting.close()
        } catch {
            stop(requestID: request.base.id, failure: .ioFailure)
        }
        let outputTask = Task {
            try await self.captureOutput(
                requestID: request.base.id,
                standardOutput: runtime.standardOutput.fileHandleForReading,
                standardError: runtime.standardError.fileHandleForReading,
                policy: request.base.outputPolicy
            )
        }
        let timeoutTask = timeoutTask(for: request.base)
        let termination = await waitForTermination(
            runtime.termination,
            requestID: request.base.id
        )
        timeoutTask.cancel()
        let captured = try await finishOutput(outputTask, requestID: request.base.id)
        let failure = operations.removeValue(forKey: request.base.id)?.terminalFailure
        if let failure { throw failure }
        guard let termination else { throw LocalProcessFailure.ioFailure }
        return makeResult(
            request: request.base,
            captured: captured,
            termination: termination,
            duration: startedAt.duration(to: .now)
        )
    }

    public func cancel(requestID: UUID) {
        stop(requestID: requestID, failure: .cancelled)
    }

    public func cancelAll() {
        for id in operations.keys { stop(requestID: id, failure: .cancelled) }
    }

    public func activity() -> LocalProcessActivity {
        .init(activeOperations: operations.count, peakOperations: peakOperations)
    }

    private struct Runtime {
        let process: Process
        let input: Pipe
        let standardOutput: Pipe
        let standardError: Pipe
        let termination: AsyncStream<(Process.TerminationReason, Int32)>
    }

    private func makeRuntime(for request: LocalProcessRequest) -> Runtime {
        let process = Process()
        let input = Pipe()
        let standardOutput = Pipe()
        let standardError = Pipe()
        process.executableURL = request.executableURL
        process.arguments = request.arguments
        process.environment = request.environment.values
        process.standardInput = input
        process.standardOutput = standardOutput
        process.standardError = standardError
        let termination = AsyncStream<(Process.TerminationReason, Int32)> { continuation in
            process.terminationHandler = { process in
                continuation.yield((process.terminationReason, process.terminationStatus))
                continuation.finish()
            }
        }
        return .init(
            process: process,
            input: input,
            standardOutput: standardOutput,
            standardError: standardError,
            termination: termination
        )
    }

    private func start(
        _ process: Process,
        input: FileHandle,
        requestID: UUID
    ) throws {
        do { try process.run() } catch { throw LocalProcessFailure.launchFailed }
        operations[requestID] = Operation(
            process: process,
            input: input,
            terminalFailure: nil
        )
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
        _ stream: AsyncStream<(Process.TerminationReason, Int32)>,
        requestID: UUID
    ) async -> (Process.TerminationReason, Int32)? {
        await withTaskCancellationHandler {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next()
        } onCancel: {
            Task { await self.cancel(requestID: requestID) }
        }
    }

    private func finishOutput(
        _ task: Task<(String, String), Error>,
        requestID: UUID
    ) async throws -> (String, String) {
        do { return try await task.value }
        catch let failure as LocalProcessFailure {
            stop(requestID: requestID, failure: failure)
            operations.removeValue(forKey: requestID)
            throw failure
        } catch {
            stop(requestID: requestID, failure: .ioFailure)
            operations.removeValue(forKey: requestID)
            throw LocalProcessFailure.ioFailure
        }
    }

    private func stop(requestID: UUID, failure: LocalProcessFailure) {
        guard var operation = operations[requestID] else { return }
        if operation.terminalFailure == nil {
            operation.terminalFailure = failure
            operations[requestID] = operation
        }
        try? operation.input.close()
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
            limit: policy.maximumStandardOutputBytes
        )
        async let error = Self.read(
            standardError,
            stream: .standardError,
            limit: policy.maximumStandardErrorBytes
        )
        do {
            let data = try await (output, error)
            guard data.0.count + data.1.count <= policy.maximumCombinedOutputBytes else {
                throw LocalProcessFailure.outputLimitExceeded(.combined)
            }
            guard let outputText = String(data: data.0, encoding: .utf8),
                  let errorText = String(data: data.1, encoding: .utf8) else {
                throw LocalProcessFailure.invalidEncoding(.combined)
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
        limit: Int
    ) async throws -> Data {
        try await Task.detached {
            var data = Data()
            while let chunk = try handle.read(upToCount: 8 * 1_024), !chunk.isEmpty {
                guard chunk.count <= limit - data.count else {
                    throw LocalProcessFailure.outputLimitExceeded(stream)
                }
                data.append(chunk)
            }
            return data
        }.value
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
            durationMilliseconds: duration.registryMilliseconds
        )
    }
}

private extension Duration {
    var registryMilliseconds: Double {
        let components = self.components
        return Double(components.seconds) * 1_000
            + Double(components.attoseconds) / 1_000_000_000_000_000
    }
}
