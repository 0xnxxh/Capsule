import Foundation

public protocol LocalStreamingProcessRunning: Sendable {
    func start(
        _ request: LocalStreamingProcessRequest
    ) async throws -> LocalStreamingProcessSession
    func cancel(requestID: UUID) async
    func cancelAll() async
}

public struct LocalStreamingProcessPolicy: Equatable, Sendable {
    public static let standard = LocalStreamingProcessPolicy(
        chunkBytes: 8 * 1_024,
        maximumBufferedEvents: 8,
        maximumStandardOutputBytes: 8 * 1_024 * 1_024,
        maximumStandardErrorBytes: 8 * 1_024 * 1_024,
        maximumCombinedOutputBytes: 16 * 1_024 * 1_024,
        validated: ()
    )

    public let chunkBytes: Int
    public let maximumBufferedEvents: Int
    public let maximumStandardOutputBytes: Int
    public let maximumStandardErrorBytes: Int
    public let maximumCombinedOutputBytes: Int

    public init(
        chunkBytes: Int,
        maximumBufferedEvents: Int,
        maximumStandardOutputBytes: Int,
        maximumStandardErrorBytes: Int,
        maximumCombinedOutputBytes: Int
    ) throws {
        guard (1...64 * 1_024).contains(chunkBytes),
              (1...64).contains(maximumBufferedEvents),
              (1...64 * 1_024 * 1_024).contains(maximumStandardOutputBytes),
              (1...64 * 1_024 * 1_024).contains(maximumStandardErrorBytes),
              (1...128 * 1_024 * 1_024).contains(maximumCombinedOutputBytes),
              maximumCombinedOutputBytes >= maximumStandardOutputBytes,
              maximumCombinedOutputBytes >= maximumStandardErrorBytes else {
            throw LocalProcessFailure.invalidOutputPolicy
        }
        self.chunkBytes = chunkBytes
        self.maximumBufferedEvents = maximumBufferedEvents
        self.maximumStandardOutputBytes = maximumStandardOutputBytes
        self.maximumStandardErrorBytes = maximumStandardErrorBytes
        self.maximumCombinedOutputBytes = maximumCombinedOutputBytes
    }

    private init(
        chunkBytes: Int,
        maximumBufferedEvents: Int,
        maximumStandardOutputBytes: Int,
        maximumStandardErrorBytes: Int,
        maximumCombinedOutputBytes: Int,
        validated: Void
    ) {
        self.chunkBytes = chunkBytes
        self.maximumBufferedEvents = maximumBufferedEvents
        self.maximumStandardOutputBytes = maximumStandardOutputBytes
        self.maximumStandardErrorBytes = maximumStandardErrorBytes
        self.maximumCombinedOutputBytes = maximumCombinedOutputBytes
    }
}

public struct LocalStreamingProcessRequest: Equatable, Sendable {
    public let base: LocalProcessRequest
    public let policy: LocalStreamingProcessPolicy

    public var id: UUID { base.id }
    public var executableURL: URL { base.executableURL }
    public var arguments: [String] { base.arguments }
    public var environment: LocalProcessEnvironment { base.environment }
    public var timeoutSeconds: Double { base.timeoutSeconds }

    public init(
        base: LocalProcessRequest,
        policy: LocalStreamingProcessPolicy = .standard
    ) {
        self.base = base
        self.policy = policy
    }
}

public struct LocalProcessStreamChunk: Equatable, Sendable {
    public let sequence: Int
    public let stream: LocalProcessOutputStream
    public let bytes: Data

    public init(sequence: Int, stream: LocalProcessOutputStream, bytes: Data) {
        self.sequence = sequence
        self.stream = stream
        self.bytes = bytes
    }
}

public struct LocalProcessStreamTruncation: Equatable, Sendable {
    public let sequence: Int
    public let stream: LocalProcessOutputStream

    public init(sequence: Int, stream: LocalProcessOutputStream) {
        self.sequence = sequence
        self.stream = stream
    }
}

public enum LocalProcessStreamEvent: Equatable, Sendable {
    case chunk(LocalProcessStreamChunk)
    case truncated(LocalProcessStreamTruncation)
}

public struct LocalStreamingProcessResult: Equatable, Sendable {
    public let requestID: UUID
    public let executableURL: URL
    public let arguments: [String]
    public let failure: LocalProcessFailure?
    public let terminationReason: LocalProcessTerminationReason
    public let terminationStatus: Int32
    public let durationMilliseconds: Double
    public let standardOutputBytes: Int
    public let standardErrorBytes: Int
    public let truncatedStreams: Set<LocalProcessOutputStream>

    public init(
        requestID: UUID,
        executableURL: URL,
        arguments: [String],
        failure: LocalProcessFailure?,
        terminationReason: LocalProcessTerminationReason,
        terminationStatus: Int32,
        durationMilliseconds: Double,
        standardOutputBytes: Int,
        standardErrorBytes: Int,
        truncatedStreams: Set<LocalProcessOutputStream>
    ) {
        self.requestID = requestID
        self.executableURL = executableURL
        self.arguments = arguments
        self.failure = failure
        self.terminationReason = terminationReason
        self.terminationStatus = terminationStatus
        self.durationMilliseconds = durationMilliseconds
        self.standardOutputBytes = standardOutputBytes
        self.standardErrorBytes = standardErrorBytes
        self.truncatedStreams = truncatedStreams
    }
}

public struct LocalStreamingProcessActivity: Equatable, Sendable {
    public let activeOperations: Int
    public let peakOperations: Int
    public let cleanupCompletions: Int

    public init(
        activeOperations: Int,
        peakOperations: Int,
        cleanupCompletions: Int
    ) {
        self.activeOperations = activeOperations
        self.peakOperations = peakOperations
        self.cleanupCompletions = cleanupCompletions
    }
}

public struct LocalStreamingProcessSession: Sendable {
    let requestID: UUID
    let state: LocalStreamingProcessState
    let runner: LocalStreamingProcessRunner

    init(
        requestID: UUID,
        state: LocalStreamingProcessState,
        runner: LocalStreamingProcessRunner
    ) {
        self.requestID = requestID
        self.state = state
        self.runner = runner
    }

    public func nextEvent() async -> LocalProcessStreamEvent? {
        await withTaskCancellationHandler {
            await state.nextEvent()
        } onCancel: {
            Task { await runner.cancel(requestID: requestID) }
        }
    }

    public func result() async -> LocalStreamingProcessResult {
        await withTaskCancellationHandler {
            await state.result()
        } onCancel: {
            Task { await runner.cancel(requestID: requestID) }
        }
    }

    public func cancel() async {
        await runner.cancel(requestID: requestID)
    }

    public func pendingEventCount() async -> Int {
        await state.pendingEventCount()
    }
}
