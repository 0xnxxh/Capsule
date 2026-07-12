import Foundation

public struct LocalRuntimeActionAdapter: Sendable {
    private let outputPolicy: LocalProcessOutputPolicy

    public init(outputPolicy: LocalProcessOutputPolicy = .standard) {
        self.outputPolicy = outputPolicy
    }

    public func render(
        _ request: LocalRuntimeActionRequest
    ) throws -> LocalProcessRequest {
        try LocalProcessRequest(
            id: request.id,
            executableURL: request.executableURL,
            arguments: arguments(for: request.action),
            environment: .empty,
            timeoutSeconds: request.timeoutSeconds,
            outputPolicy: outputPolicy
        )
    }

    public func preview(
        _ request: LocalRuntimeActionRequest
    ) throws -> LocalRuntimeActionCommandPreview {
        let rendered = try render(request)
        return LocalRuntimeActionCommandPreview(
            executableURL: rendered.executableURL,
            arguments: rendered.arguments
        )
    }

    public func validate(
        _ result: LocalProcessResult,
        for request: LocalRuntimeActionRequest
    ) throws {
        let expected = try render(request)
        guard result.requestID == request.id,
              result.executableURL.standardizedFileURL
                == expected.executableURL.standardizedFileURL,
              result.arguments == expected.arguments else {
            throw LocalRuntimeActionFailure.requestMismatch
        }
    }

    private func arguments(for action: LocalContainerAction) -> [String] {
        switch action {
        case .containerRun(let options):
            return [
                "run", "--detach", "--name", options.id.rawValue,
                "--progress", "plain", options.image.reference.rawValue
            ] + options.initArguments
        case .containerStart(let identity):
            return ["start", identity.id.rawValue]
        case .containerStop(let identity, let timeout):
            var values = ["stop"]
            if let timeout {
                values.append(contentsOf: ["--time", String(timeout)])
            }
            values.append(identity.id.rawValue)
            return values
        case .containerKill(let identity):
            return ["kill", identity.id.rawValue]
        case .containerDelete(let identity, let force):
            return ["delete"] + (force ? ["--force"] : [])
                + [identity.id.rawValue]
        }
    }
}

public actor LocalRuntimeActionService: LocalRuntimeActionExecuting {
    private let adapter: LocalRuntimeActionAdapter
    private let runner: any LocalProcessRunning

    public init(
        adapter: LocalRuntimeActionAdapter = LocalRuntimeActionAdapter(),
        runner: any LocalProcessRunning = LocalProcessRunner()
    ) {
        self.adapter = adapter
        self.runner = runner
    }

    public func execute(
        _ request: LocalRuntimeActionRequest
    ) async throws -> LocalProcessResult {
        guard !Task.isCancelled else {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(.cancelled),
                dispatchState: .notDispatched
            )
        }
        do {
            let result = try await runner.execute(adapter.render(request))
            try adapter.validate(result, for: request)
            return result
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

    public func cancelAll() async { await runner.cancelAll() }
}
