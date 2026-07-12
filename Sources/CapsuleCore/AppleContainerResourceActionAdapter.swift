import Foundation

public struct AppleContainerResourceActionAdapter: Sendable {
    private let outputPolicy: LocalProcessOutputPolicy

    public init(outputPolicy: LocalProcessOutputPolicy = .standard) {
        self.outputPolicy = outputPolicy
    }

    public func render(_ request: LocalResourceActionRequest) throws -> LocalProcessRequest {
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
        _ request: LocalResourceActionRequest
    ) throws -> LocalRuntimeActionCommandPreview {
        let process = try render(request)
        return LocalRuntimeActionCommandPreview(
            executableURL: process.executableURL,
            arguments: process.arguments
        )
    }

    public func validate(
        _ result: LocalProcessResult,
        for request: LocalResourceActionRequest
    ) throws {
        let expected = try render(request)
        guard result.requestID == request.id,
              result.executableURL.standardizedFileURL
                == expected.executableURL.standardizedFileURL,
              result.arguments == expected.arguments else {
            throw LocalRuntimeActionFailure.requestMismatch
        }
    }

    private func arguments(for action: LocalResourceAction) -> [String] {
        switch action {
        case .volumeCreate(let options): volumeCreateArguments(options)
        case .volumeDelete(let identity): ["volume", "delete", identity.id.rawValue]
        case .volumePrune: ["volume", "prune"]
        case .networkCreate(let options): networkCreateArguments(options)
        case .networkDelete(let identity): ["network", "delete", identity.id.rawValue]
        case .networkPrune: ["network", "prune"]
        }
    }

    private func volumeCreateArguments(_ options: LocalVolumeCreateOptions) -> [String] {
        var values = ["volume", "create"]
        append(options.labels, flag: "--label", to: &values)
        append(options.driverOptions, flag: "--opt", to: &values)
        if let size = options.sizeBytes {
            values.append(contentsOf: ["-s", String(size)])
        }
        values.append(options.id.rawValue)
        return values
    }

    private func networkCreateArguments(_ options: LocalNetworkCreateOptions) -> [String] {
        var values = ["network", "create"]
        if options.hostOnly { values.append("--internal") }
        append(options.labels, flag: "--label", to: &values)
        append(options.options, flag: "--option", to: &values)
        if let subnet = options.ipv4Subnet {
            values.append(contentsOf: ["--subnet", subnet])
        }
        if let subnet = options.ipv6Subnet {
            values.append(contentsOf: ["--subnet-v6", subnet])
        }
        values.append(options.id.rawValue)
        return values
    }

    private func append(
        _ options: [String: String],
        flag: String,
        to arguments: inout [String]
    ) {
        for key in options.keys.sorted() {
            arguments.append(contentsOf: [flag, "\(key)=\(options[key]!)"])
        }
    }
}

public actor AppleContainerResourceActionService: LocalResourceActionExecuting {
    private let adapter: AppleContainerResourceActionAdapter
    private let runner: any LocalProcessRunning

    public init(
        adapter: AppleContainerResourceActionAdapter = AppleContainerResourceActionAdapter(),
        runner: any LocalProcessRunning = LocalProcessRunner()
    ) {
        self.adapter = adapter
        self.runner = runner
    }

    public func execute(
        _ request: LocalResourceActionRequest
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
                dispatchState: failure == .launchFailed ? .notDispatched : .outcomeUnknown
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
