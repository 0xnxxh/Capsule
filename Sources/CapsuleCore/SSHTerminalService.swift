import Foundation
import NIOCore

public actor SSHTerminalService {
    typealias Connector = @Sendable (
        Host,
        SSHAuthenticationBox,
        KnownHostRecord?,
        Int,
        TerminalKeepalivePolicy,
        Int,
        SSHConnectionBox
    ) async throws -> Channel

    final class Operation: @unchecked Sendable {
        let request: SSHTerminalSessionRequest
        let connection: SSHConnectionBox
        let continuation: AsyncStream<SSHTerminalEvent>.Continuation
        let startedAt: ContinuousClock.Instant
        var stateMachine = SSHTerminalStateMachine()
        var worker: Task<Void, Never>?
        var handler: SSHTerminalChannelHandler?
        var sessionChannel: Channel?
        var watchdog: Task<Void, Never>?
        var connectionTimeoutTask: Task<Void, Never>?
        var resizeTask: Task<Void, Never>?
        var pendingResize: TerminalSize?
        var resizeInFlight = false
        var pendingWrites = 0
        var pendingWriteBytes = 0
        var requestedReason: SSHTerminalTerminationReason?
        var forcedError: CapsuleError?
        var finishing = false

        init(
            request: SSHTerminalSessionRequest,
            continuation: AsyncStream<SSHTerminalEvent>.Continuation
        ) {
            self.request = request
            self.continuation = continuation
            connection = SSHConnectionBox()
            startedAt = .now
        }
    }

    let connector: Connector
    var operation: Operation?
    var peakOperations = 0

    public init() {
        connector = {
            host,
            authentication,
            knownHost,
            timeout,
            keepalive,
            maximumPacketSize,
            connection in
            try await SSHConnectionRuntime.connect(
                host: host,
                authentication: authentication,
                knownHost: knownHost,
                timeoutSeconds: timeout,
                keepalivePolicy: keepalive,
                maximumPacketSize: maximumPacketSize,
                connection: connection
            )
        }
    }

    init(_ connector: @escaping Connector) {
        self.connector = connector
    }

    public func start(
        request: SSHTerminalSessionRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data? = nil,
        knownHost: KnownHostRecord?
    ) throws -> AsyncStream<SSHTerminalEvent> {
        let authentication = try SSHConnectionRuntime.makeAuthentication(
            host: request.host,
            credential: credential,
            unsavedPassphrase: unsavedPassphrase,
            knownHost: knownHost
        )
        guard !Task.isCancelled else { throw CapsuleError.operationCancelled }
        if let operation {
            throw operation.request.id == request.id
                ? CapsuleError.terminalDuplicateSessionRequest
                : CapsuleError.terminalSessionAlreadyActive
        }

        let pair = AsyncStream.makeStream(
            of: SSHTerminalEvent.self,
            bufferingPolicy: .bufferingOldest(16)
        )
        let operation = Operation(
            request: request,
            continuation: pair.continuation
        )
        try operation.stateMachine.apply(.start)
        self.operation = operation
        peakOperations = max(peakOperations, 1)
        emit(.state(.connecting), for: operation)
        pair.continuation.onTermination = { [weak self] _ in
            Task { await self?.cancel(requestID: request.id) }
        }
        operation.worker = Task {
            await self.run(
                operation,
                authentication: authentication,
                knownHost: knownHost
            )
        }
        operation.connectionTimeoutTask = Task {
            do {
                try await Task.sleep(
                    for: .seconds(request.connectionTimeoutSeconds)
                )
            } catch {
                return
            }
            await self.connectionTimedOut(requestID: request.id)
        }
        return pair.stream
    }

    public func activity() async -> SSHTerminalActivity {
        guard let operation else {
            return SSHTerminalActivity(
                activeOperations: 0,
                transportChannels: 0,
                sessionChannels: 0,
                pendingReads: 0,
                pendingWrites: 0,
                peakOperations: peakOperations
            )
        }
        let pendingReads: Int
        if let handler = operation.handler,
           let activity = try? await handler.activity().get() {
            pendingReads = activity.pendingReads
        } else {
            pendingReads = 0
        }
        return SSHTerminalActivity(
            activeOperations: 1,
            transportChannels: operation.connection.hasTransportChannel ? 1 : 0,
            sessionChannels: operation.connection.hasSessionChannel ? 1 : 0,
            pendingReads: pendingReads,
            pendingWrites: operation.pendingWrites,
            peakOperations: peakOperations
        )
    }

    func currentOperation(requestID: UUID) throws -> Operation {
        guard let operation, operation.request.id == requestID else {
            throw CapsuleError.terminalSessionNotFound
        }
        return operation
    }

    func activeOperation(requestID: UUID) throws -> Operation {
        let operation = try currentOperation(requestID: requestID)
        guard case .active = operation.stateMachine.state else {
            throw CapsuleError.terminalSessionNotActive
        }
        return operation
    }

    func isCurrent(_ operation: Operation) -> Bool {
        self.operation === operation
    }

    func transition(
        _ event: SSHTerminalStateEvent,
        for operation: Operation
    ) throws {
        let state = try operation.stateMachine.apply(event)
        emit(.state(state), for: operation)
    }

    @discardableResult
    func emit(
        _ event: SSHTerminalEvent,
        for operation: Operation
    ) -> Bool {
        switch operation.continuation.yield(event) {
        case .enqueued:
            true
        case .dropped, .terminated:
            false
        @unknown default:
            false
        }
    }
}
