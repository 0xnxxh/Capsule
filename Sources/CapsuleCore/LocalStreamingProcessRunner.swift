import Darwin
import Foundation

public actor LocalStreamingProcessRunner: LocalStreamingProcessRunning {
    private struct Operation {
        let process: Process
        let state: LocalStreamingProcessState
        let standardOutput: FileHandle
        let standardError: FileHandle
        var terminalFailure: LocalProcessFailure?
    }

    private var operations: [UUID: Operation] = [:]
    private var peakOperations = 0
    private var cleanupCompletions = 0

    public init() {}

    public func start(
        _ request: LocalStreamingProcessRequest
    ) async throws -> LocalStreamingProcessSession {
        guard !Task.isCancelled else { throw LocalProcessFailure.cancelled }
        let runtime = makeRuntime(request)
        let state = LocalStreamingProcessState(policy: request.policy)
        do {
            try runtime.process.run()
        } catch {
            throw LocalProcessFailure.launchFailed
        }
        operations[request.id] = Operation(
            process: runtime.process,
            state: state,
            standardOutput: runtime.standardOutput.fileHandleForReading,
            standardError: runtime.standardError.fileHandleForReading,
            terminalFailure: nil
        )
        peakOperations = max(peakOperations, operations.count)
        Task {
            await monitor(
                request: request,
                runtime: runtime,
                state: state,
                startedAt: .now
            )
        }
        return LocalStreamingProcessSession(
            requestID: request.id,
            state: state,
            runner: self
        )
    }

    public func cancel(requestID: UUID) async {
        await stop(requestID: requestID, failure: .cancelled)
    }

    public func cancelAll() async {
        for requestID in operations.keys {
            await stop(requestID: requestID, failure: .cancelled)
        }
    }

    public func activity() -> LocalStreamingProcessActivity {
        LocalStreamingProcessActivity(
            activeOperations: operations.count,
            peakOperations: peakOperations,
            cleanupCompletions: cleanupCompletions
        )
    }

    private struct Runtime {
        let process: Process
        let standardOutput: Pipe
        let standardError: Pipe
        let termination: AsyncStream<(Process.TerminationReason, Int32)>
    }

    private func makeRuntime(_ request: LocalStreamingProcessRequest) -> Runtime {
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

    private func monitor(
        request: LocalStreamingProcessRequest,
        runtime: Runtime,
        state: LocalStreamingProcessState,
        startedAt: ContinuousClock.Instant
    ) async {
        let outputTask = readerTask(
            requestID: request.id,
            handle: runtime.standardOutput.fileHandleForReading,
            stream: .standardOutput,
            chunkBytes: request.policy.chunkBytes,
            state: state
        )
        let errorTask = readerTask(
            requestID: request.id,
            handle: runtime.standardError.fileHandleForReading,
            stream: .standardError,
            chunkBytes: request.policy.chunkBytes,
            state: state
        )
        let timeoutTask = Task {
            do {
                try await Task.sleep(for: .seconds(request.timeoutSeconds))
                await stop(requestID: request.id, failure: .timedOut)
            } catch {}
        }
        var iterator = runtime.termination.makeAsyncIterator()
        let termination = await iterator.next()
        timeoutTask.cancel()
        let outputFailure = await outputTask.value
        let errorFailure = await errorTask.value
        let operation = operations.removeValue(forKey: request.id)
        cleanupCompletions += 1
        let failure = operation?.terminalFailure ?? outputFailure ?? errorFailure
        let counts = await state.counts()
        let terminal = termination ?? (.exit, -1)
        let result = LocalStreamingProcessResult(
            requestID: request.id,
            executableURL: request.executableURL,
            arguments: request.arguments,
            failure: failure ?? (termination == nil ? .ioFailure : nil),
            terminationReason: terminal.0 == .exit ? .exit : .signal,
            terminationStatus: terminal.1,
            durationMilliseconds: startedAt.duration(to: .now).milliseconds,
            standardOutputBytes: counts.standardOutputBytes,
            standardErrorBytes: counts.standardErrorBytes,
            truncatedStreams: counts.truncatedStreams
        )
        await state.finish(result)
    }

    private func readerTask(
        requestID: UUID,
        handle: FileHandle,
        stream: LocalProcessOutputStream,
        chunkBytes: Int,
        state: LocalStreamingProcessState
    ) -> Task<LocalProcessFailure?, Never> {
        Task {
            let failure = await Self.read(
                handle: handle,
                stream: stream,
                chunkBytes: chunkBytes,
                state: state
            )
            if let failure {
                await stop(requestID: requestID, failure: failure)
            }
            return failure
        }
    }

    private nonisolated static func read(
        handle: FileHandle,
        stream: LocalProcessOutputStream,
        chunkBytes: Int,
        state: LocalStreamingProcessState
    ) async -> LocalProcessFailure? {
        await Task.detached {
            do {
                while let data = try handle.read(upToCount: chunkBytes), !data.isEmpty {
                    guard await state.admit(stream: stream, bytes: data) else { return nil }
                }
                return nil
            } catch {
                return LocalProcessFailure.ioFailure
            }
        }.value
    }

    private func stop(
        requestID: UUID,
        failure: LocalProcessFailure
    ) async {
        guard var operation = operations[requestID] else { return }
        if operation.terminalFailure == nil {
            operation.terminalFailure = failure
            operations[requestID] = operation
        }
        await operation.state.stopAccepting()
        try? operation.standardOutput.close()
        try? operation.standardError.close()
        guard operation.process.isRunning else { return }
        operation.process.terminate()
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            forceKill(requestID: requestID)
        }
    }

    private func forceKill(requestID: UUID) {
        guard let process = operations[requestID]?.process, process.isRunning else { return }
        kill(process.processIdentifier, SIGKILL)
    }
}

actor LocalStreamingProcessState {
    struct Counts: Sendable {
        let standardOutputBytes: Int
        let standardErrorBytes: Int
        let truncatedStreams: Set<LocalProcessOutputStream>
    }

    private struct PendingProducer {
        let event: LocalProcessStreamEvent
        let continuation: CheckedContinuation<Bool, Never>
    }

    private let policy: LocalStreamingProcessPolicy
    private var events: [LocalProcessStreamEvent] = []
    private var pendingProducers: [PendingProducer] = []
    private var consumer: CheckedContinuation<LocalProcessStreamEvent?, Never>?
    private var resultWaiters: [CheckedContinuation<LocalStreamingProcessResult, Never>] = []
    private var terminalResult: LocalStreamingProcessResult?
    private var accepting = true
    private var finished = false
    private var nextSequence = 0
    private var standardOutputBytes = 0
    private var standardErrorBytes = 0
    private var truncatedStreams: Set<LocalProcessOutputStream> = []

    init(policy: LocalStreamingProcessPolicy) {
        self.policy = policy
    }

    func admit(stream: LocalProcessOutputStream, bytes: Data) async -> Bool {
        guard accepting else { return false }
        let admitted = admittedByteCount(stream: stream, requested: bytes.count)
        if admitted > 0 {
            record(stream: stream, byteCount: admitted)
            let chunk = LocalProcessStreamEvent.chunk(
                LocalProcessStreamChunk(
                    sequence: takeSequence(),
                    stream: stream,
                    bytes: Data(bytes.prefix(admitted))
                )
            )
            guard await enqueue(chunk) else { return false }
        }
        if admitted < bytes.count, !truncatedStreams.contains(stream) {
            truncatedStreams.insert(stream)
            let event = LocalProcessStreamEvent.truncated(
                LocalProcessStreamTruncation(
                    sequence: takeSequence(),
                    stream: stream
                )
            )
            return await enqueue(event)
        }
        return accepting
    }

    func nextEvent() async -> LocalProcessStreamEvent? {
        if !events.isEmpty {
            let event = events.removeFirst()
            admitPendingProducerIfPossible()
            return event
        }
        if finished { return nil }
        return await withCheckedContinuation { continuation in
            consumer = continuation
        }
    }

    func result() async -> LocalStreamingProcessResult {
        if let terminalResult { return terminalResult }
        return await withCheckedContinuation { continuation in
            resultWaiters.append(continuation)
        }
    }

    func pendingEventCount() -> Int { events.count }

    func counts() -> Counts {
        Counts(
            standardOutputBytes: standardOutputBytes,
            standardErrorBytes: standardErrorBytes,
            truncatedStreams: truncatedStreams
        )
    }

    func stopAccepting() {
        guard accepting else { return }
        accepting = false
        for producer in pendingProducers {
            producer.continuation.resume(returning: false)
        }
        pendingProducers.removeAll()
    }

    func finish(_ result: LocalStreamingProcessResult) {
        stopAccepting()
        terminalResult = result
        finished = true
        for waiter in resultWaiters { waiter.resume(returning: result) }
        resultWaiters.removeAll()
        if events.isEmpty, let consumer {
            self.consumer = nil
            consumer.resume(returning: nil)
        }
    }

    private func enqueue(_ event: LocalProcessStreamEvent) async -> Bool {
        guard accepting else { return false }
        if events.isEmpty, let consumer {
            self.consumer = nil
            consumer.resume(returning: event)
            return true
        }
        if events.count < policy.maximumBufferedEvents {
            events.append(event)
            return true
        }
        return await withCheckedContinuation { continuation in
            pendingProducers.append(
                PendingProducer(event: event, continuation: continuation)
            )
        }
    }

    private func admitPendingProducerIfPossible() {
        guard accepting, events.count < policy.maximumBufferedEvents,
              !pendingProducers.isEmpty else { return }
        let producer = pendingProducers.removeFirst()
        events.append(producer.event)
        producer.continuation.resume(returning: true)
    }

    private func admittedByteCount(
        stream: LocalProcessOutputStream,
        requested: Int
    ) -> Int {
        let streamBytes = stream == .standardOutput
            ? standardOutputBytes
            : standardErrorBytes
        let streamLimit = stream == .standardOutput
            ? policy.maximumStandardOutputBytes
            : policy.maximumStandardErrorBytes
        let combined = standardOutputBytes + standardErrorBytes
        return max(
            0,
            min(
                requested,
                streamLimit - streamBytes,
                policy.maximumCombinedOutputBytes - combined
            )
        )
    }

    private func record(stream: LocalProcessOutputStream, byteCount: Int) {
        if stream == .standardOutput {
            standardOutputBytes += byteCount
        } else {
            standardErrorBytes += byteCount
        }
    }

    private func takeSequence() -> Int {
        defer { nextSequence += 1 }
        return nextSequence
    }
}

private extension Duration {
    var milliseconds: Double {
        let components = self.components
        return Double(components.seconds) * 1_000
            + Double(components.attoseconds) / 1_000_000_000_000_000
    }
}
