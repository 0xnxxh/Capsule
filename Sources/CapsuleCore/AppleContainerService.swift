import Foundation

public protocol AppleContainerReading: Sendable {
    func execute(_ request: AppleContainerReadRequest) async throws -> AppleContainerReadPayload
    func cancelAll() async
}

public protocol AppleContainerResourceReading: Sendable {
    func execute(
        _ request: AppleContainerResourceReadRequest
    ) async throws -> AppleContainerResourceReadPayload
    func cancelAll() async
}

public actor AppleContainerService: AppleContainerReading, AppleContainerResourceReading {
    private let adapter: AppleContainerAdapter
    private let resourceAdapter: AppleContainerResourceAdapter
    private let runner: any LocalProcessRunning

    public init(
        adapter: AppleContainerAdapter = AppleContainerAdapter(),
        resourceAdapter: AppleContainerResourceAdapter = AppleContainerResourceAdapter(),
        runner: any LocalProcessRunning = LocalProcessRunner()
    ) {
        self.adapter = adapter
        self.resourceAdapter = resourceAdapter
        self.runner = runner
    }

    public func execute(
        _ request: AppleContainerResourceReadRequest
    ) async throws -> AppleContainerResourceReadPayload {
        do {
            let result = try await runner.execute(resourceAdapter.render(request))
            return try resourceAdapter.parse(result, for: request)
        } catch let failure as AppleContainerFailure {
            throw failure
        } catch let failure as LocalProcessFailure {
            throw AppleContainerFailure.localProcess(failure)
        }
    }

    public func execute(
        _ request: AppleContainerReadRequest
    ) async throws -> AppleContainerReadPayload {
        do {
            let result = try await runner.execute(adapter.render(request))
            return try adapter.parse(result, for: request)
        } catch let failure as AppleContainerFailure {
            throw failure
        } catch let failure as LocalProcessFailure {
            throw AppleContainerFailure.localProcess(failure)
        }
    }

    public func cancelAll() async {
        await runner.cancelAll()
    }
}
