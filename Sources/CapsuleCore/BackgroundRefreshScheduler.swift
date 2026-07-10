import Foundation

public actor BackgroundRefreshScheduler {
    private struct Loop {
        let id: UUID
        let task: Task<Void, Never>
    }

    private let cadence: Duration
    private var loop: Loop?
    private var requestedOperation: (@Sendable () async -> Void)?
    private var isStopping = false
    private var acceptedStopRequests = 0
    private var pendingCleanups: [@Sendable () async -> Void] = []
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []

    public init(cadence: Duration) {
        self.cadence = cadence
    }

    public func start(
        operation: @escaping @Sendable () async -> Void
    ) {
        guard loop == nil || isStopping else { return }
        requestedOperation = operation
        guard loop == nil, !isStopping else { return }
        launch(operation)
    }

    private func launch(_ operation: @escaping @Sendable () async -> Void) {
        let task = Task { [cadence] in
            while !Task.isCancelled {
                await operation()
                do {
                    try await Task.sleep(for: cadence)
                } catch {
                    break
                }
            }
        }
        loop = Loop(id: UUID(), task: task)
    }

    public func stop(
        cleanup: @escaping @Sendable () async -> Void = {}
    ) async {
        acceptedStopRequests += 1
        requestedOperation = nil
        pendingCleanups.append(cleanup)
        if isStopping {
            await withCheckedContinuation { stopWaiters.append($0) }
            return
        }

        isStopping = true
        let activeLoop = loop
        activeLoop?.task.cancel()
        if let activeLoop { _ = await activeLoop.task.value }
        while !pendingCleanups.isEmpty {
            let cleanups = pendingCleanups
            pendingCleanups = []
            for cleanup in cleanups { await cleanup() }
        }
        if activeLoop == nil || loop?.id == activeLoop?.id {
            loop = nil
        }
        isStopping = false
        let waiters = stopWaiters
        stopWaiters = []
        waiters.forEach { $0.resume() }
        if loop == nil, let operation = requestedOperation {
            launch(operation)
        }
    }

    public func isRunning() -> Bool {
        loop != nil
    }

    func stopRequestCount() -> Int {
        acceptedStopRequests
    }
}
