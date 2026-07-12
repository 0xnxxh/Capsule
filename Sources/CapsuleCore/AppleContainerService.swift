import Foundation

public protocol AppleContainerReading: Sendable {
    func execute(_ request: AppleContainerReadRequest) async throws -> AppleContainerReadPayload
    func cancelAll() async
}

public actor AppleContainerService: AppleContainerReading {
    private let adapter: AppleContainerAdapter
    private let runner: any LocalProcessRunning

    public init(
        adapter: AppleContainerAdapter = AppleContainerAdapter(),
        runner: any LocalProcessRunning = LocalProcessRunner()
    ) {
        self.adapter = adapter
        self.runner = runner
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
