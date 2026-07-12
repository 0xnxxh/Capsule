import Foundation

public enum LocalRuntimeImageExecutionResult: Equatable, Sendable {
    case oneShot(LocalProcessResult)
    case streaming(LocalStreamingProcessResult)

    public var failure: LocalProcessFailure? {
        switch self {
        case .oneShot: nil
        case .streaming(let result): result.failure
        }
    }

    public var terminationReason: LocalProcessTerminationReason {
        switch self {
        case .oneShot(let result): result.terminationReason
        case .streaming(let result): result.terminationReason
        }
    }

    public var terminationStatus: Int32 {
        switch self {
        case .oneShot(let result): result.terminationStatus
        case .streaming(let result): result.terminationStatus
        }
    }

    public var durationMilliseconds: Double {
        switch self {
        case .oneShot(let result): result.durationMilliseconds
        case .streaming(let result): result.durationMilliseconds
        }
    }

    public var summary: LocalRuntimeActionProcessSummary {
        switch self {
        case .oneShot(let result):
            LocalRuntimeActionProcessSummary(
                failure: nil,
                terminationReason: result.terminationReason,
                terminationStatus: result.terminationStatus,
                durationMilliseconds: result.durationMilliseconds,
                truncatedStreams: []
            )
        case .streaming(let result):
            LocalRuntimeActionProcessSummary(
                failure: result.failure,
                terminationReason: result.terminationReason,
                terminationStatus: result.terminationStatus,
                durationMilliseconds: result.durationMilliseconds,
                truncatedStreams: result.truncatedStreams
            )
        }
    }
}

public protocol LocalRuntimeImageActionExecuting: Sendable {
    func execute(
        _ request: LocalRuntimeImageActionRequest,
        onEvent: @escaping @Sendable (LocalProcessStreamEvent) async -> Void
    ) async throws -> LocalRuntimeImageExecutionResult
}

public actor AppleContainerImageActionService: LocalRuntimeImageActionExecuting {
    private let adapter: AppleContainerImageActionAdapter
    private let runner: any LocalProcessRunning
    private let streamingRunner: any LocalStreamingProcessRunning

    public init(
        adapter: AppleContainerImageActionAdapter = AppleContainerImageActionAdapter(),
        runner: any LocalProcessRunning = LocalProcessRunner(),
        streamingRunner: any LocalStreamingProcessRunning = LocalStreamingProcessRunner()
    ) {
        self.adapter = adapter
        self.runner = runner
        self.streamingRunner = streamingRunner
    }

    public func execute(
        _ request: LocalRuntimeImageActionRequest,
        onEvent: @escaping @Sendable (LocalProcessStreamEvent) async -> Void
    ) async throws -> LocalRuntimeImageExecutionResult {
        guard !Task.isCancelled else {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(.cancelled),
                dispatchState: .notDispatched
            )
        }
        do {
            if request.action.requiresStreaming {
                let session = try await streamingRunner.start(
                    adapter.renderStreaming(request)
                )
                while let event = await session.nextEvent() {
                    await onEvent(event)
                }
                let result = await session.result()
                try validate(result, for: request)
                return .streaming(result)
            }
            let result = try await runner.execute(adapter.renderOneShot(request))
            try validate(result, for: request)
            return .oneShot(result)
        } catch let failure as LocalRuntimeActionExecutionFailure {
            throw failure
        } catch let failure as LocalRuntimeActionFailure {
            throw LocalRuntimeActionExecutionFailure(
                failure: failure,
                dispatchState: .notDispatched
            )
        } catch let failure as LocalProcessFailure {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(failure),
                dispatchState: failure == .launchFailed
                    ? .notDispatched
                    : .outcomeUnknown
            )
        } catch is CancellationError {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(.cancelled),
                dispatchState: .outcomeUnknown
            )
        } catch {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(.ioFailure),
                dispatchState: .outcomeUnknown
            )
        }
    }

    public func cancelAll() async {
        await runner.cancelAll()
        await streamingRunner.cancelAll()
    }

    private func validate(
        _ result: LocalProcessResult,
        for request: LocalRuntimeImageActionRequest
    ) throws {
        let expected = try adapter.renderOneShot(request)
        guard result.requestID == request.id,
              result.executableURL == expected.executableURL,
              result.arguments == expected.arguments else {
            throw LocalRuntimeActionFailure.requestMismatch
        }
    }

    private func validate(
        _ result: LocalStreamingProcessResult,
        for request: LocalRuntimeImageActionRequest
    ) throws {
        let expected = try adapter.renderStreaming(request)
        guard result.requestID == request.id,
              result.executableURL == expected.executableURL,
              result.arguments == expected.arguments else {
            throw LocalRuntimeActionFailure.requestMismatch
        }
    }
}
