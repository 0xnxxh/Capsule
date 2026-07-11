import Foundation
import NIOCore
@preconcurrency import NIOSSH

extension SSHTerminalService {
    public func close(requestID: UUID) async {
        await requestTermination(
            requestID: requestID,
            reason: .localClose
        )
    }

    public func cancel(requestID: UUID) async {
        await requestTermination(
            requestID: requestID,
            reason: .localCancel
        )
    }

    public func cancelAll() async {
        guard let operation else { return }
        await cancel(requestID: operation.request.id)
    }

    func run(
        _ operation: Operation,
        authentication: SSHAuthenticationBox,
        knownHost: KnownHostRecord?
    ) async {
        do {
            let channel = try await connector(
                operation.request.host,
                authentication,
                knownHost,
                operation.request.connectionTimeoutSeconds,
                operation.request.keepalivePolicy,
                SSHConnectionRuntime.maximumPacketSize(
                    for: operation.request.streamPolicy
                ),
                operation.connection
            )
            guard isCurrent(operation), !operation.finishing else {
                _ = await operation.connection.closeAndWaitReportingFailure()
                return
            }
            try await allocateTerminal(on: channel, for: operation)
            let termination = try await operation.handler?.termination.get()
            await completeFromWorker(
                operation,
                channelTermination: termination,
                error: nil
            )
        } catch {
            let mapped = SSHConnectionRuntime.map(error, fallbackStage: .transport)
            await completeFromWorker(
                operation,
                channelTermination: nil,
                error: mapped
            )
        }
    }

    func allocateTerminal(
        on transport: Channel,
        for operation: Operation
    ) async throws {
        try transition(.transportConnected, for: operation)
        let child = try await makeTerminalChannel(
            on: transport,
            for: operation
        )
        operation.sessionChannel = child
        operation.connection.setSessionChannel(child)
        let handler = try await child.pipeline.handler(
            type: SSHTerminalChannelHandler.self
        ).get()
        operation.handler = handler

        let size = operation.request.initialSize
        let ptyReply = handler.expectRequestReply(
            failure: .terminalPTYAllocationFailed
        )
        try await child.triggerUserOutboundEvent(
            SSHChannelRequestEvent.PseudoTerminalRequest(
                wantReply: true,
                term: operation.request.terminalType,
                terminalCharacterWidth: size.columns,
                terminalRowHeight: size.rows,
                terminalPixelWidth: 0,
                terminalPixelHeight: 0,
                terminalModes: SSHTerminalModes([:])
            )
        ).get()
        try await ptyReply.get()

        let shellReply = handler.expectRequestReply(
            failure: .terminalShellStartupFailed
        )
        try await child.triggerUserOutboundEvent(
            SSHChannelRequestEvent.ShellRequest(wantReply: true)
        ).get()
        try await shellReply.get()

        try transition(.activated, for: operation)
        operation.connectionTimeoutTask?.cancel()
        resetWatchdog(for: operation)
        try await handler.startReading().get()
        if operation.pendingResize != nil { scheduleResize(for: operation) }
    }

    func makeTerminalChannel(
        on transport: Channel,
        for operation: Operation
    ) async throws -> Channel {
        try await transport.eventLoop.flatSubmit {
            let sshHandler: NIOSSHHandler
            do {
                sshHandler = try transport.pipeline.syncOperations.handler(
                    type: NIOSSHHandler.self
                )
            } catch {
                return transport.eventLoop.makeFailedFuture(error)
                    as EventLoopFuture<Channel>
            }
            let promise = transport.eventLoop.makePromise(of: Channel.self)
            sshHandler.createChannel(promise, channelType: .session) { child, _ in
                let handler = SSHTerminalChannelHandler(
                    eventLoop: child.eventLoop,
                    policy: operation.request.streamPolicy
                ) { chunk in
                    Task {
                        await self.receiveOutput(
                            requestID: operation.request.id,
                            chunk: chunk
                        )
                    }
                }
                return child.setOption(
                    ChannelOptions.autoRead,
                    value: false
                ).flatMap {
                    child.pipeline.addHandler(handler)
                }
            }
            return promise.futureResult
        }.get()
    }

    func receiveOutput(
        requestID: UUID,
        chunk: SSHTerminalOutputChunk
    ) async {
        guard let operation, operation.request.id == requestID else { return }
        resetWatchdog(for: operation)
        guard emit(.output(chunk), for: operation) else {
            await requestFailure(.terminalEventStreamOverflow, for: operation)
            return
        }
    }

    func requestTermination(
        requestID: UUID,
        reason: SSHTerminalTerminationReason
    ) async {
        guard let operation, operation.request.id == requestID else { return }
        if operation.requestedReason == nil { operation.requestedReason = reason }
        if !operation.finishing {
            try? transition(.closeRequested, for: operation)
        }
        operation.watchdog?.cancel()
        operation.connectionTimeoutTask?.cancel()
        operation.resizeTask?.cancel()
        operation.pendingResize = nil
        operation.worker?.cancel()
        try? await operation.handler?.abort(CapsuleError.operationCancelled).get()
        _ = await operation.connection.cancelAndWaitReportingFailure(.user)
        await operation.worker?.value
    }

    func requestFailure(
        _ error: CapsuleError,
        for operation: Operation
    ) async {
        guard isCurrent(operation), operation.forcedError == nil else { return }
        operation.forcedError = error
        operation.connectionTimeoutTask?.cancel()
        operation.worker?.cancel()
        try? await operation.handler?.abort(error).get()
        _ = await operation.connection.cancelAndWaitReportingFailure(.user)
    }

    func completeFromWorker(
        _ operation: Operation,
        channelTermination: SSHTerminalChannelTermination?,
        error: CapsuleError?
    ) async {
        guard isCurrent(operation), !operation.finishing else { return }
        operation.finishing = true
        operation.watchdog?.cancel()
        operation.connectionTimeoutTask?.cancel()
        operation.resizeTask?.cancel()
        operation.pendingResize = nil
        let cleanupSucceeded = await operation.connection
            .closeAndWaitReportingFailure()

        if let reason = operation.requestedReason, cleanupSucceeded {
            finishCompleted(
                operation,
                exitStatus: channelTermination?.exitStatus,
                reason: reason
            )
            return
        }
        if let termination = channelTermination,
           termination.reason == .remoteExit,
           cleanupSucceeded,
           operation.forcedError == nil {
            finishCompleted(
                operation,
                exitStatus: termination.exitStatus,
                reason: .remoteExit
            )
            return
        }
        if let termination = channelTermination,
           termination.reason == .networkDisconnect,
           cleanupSucceeded,
           operation.forcedError == nil,
           error == nil {
            finishFailed(
                operation,
                error: .connectionFailed(.transport),
                failure: .networkDisconnected,
                exitStatus: termination.exitStatus,
                reason: .networkDisconnect
            )
            return
        }

        let terminalError: CapsuleError
        if !cleanupSucceeded {
            terminalError = .terminalCleanupFailed
        } else {
            terminalError = operation.forcedError
                ?? error
                ?? CapsuleError.connectionFailed(.transport)
        }
        finishFailed(operation, error: terminalError)
    }

    func finishCompleted(
        _ operation: Operation,
        exitStatus: Int?,
        reason: SSHTerminalTerminationReason
    ) {
        if case .closing = operation.stateMachine.state {
            try? transition(.cleanupSucceeded, for: operation)
        } else {
            try? transition(.closeRequested, for: operation)
            try? transition(.cleanupSucceeded, for: operation)
        }
        let result = SSHTerminalResult(
            requestID: operation.request.id,
            exitStatus: exitStatus,
            terminationReason: reason,
            durationMilliseconds: operation.startedAt.duration(to: .now)
                .capsuleMilliseconds
        )
        publishTerminal(.completed(result), for: operation)
    }

    func finishFailed(
        _ operation: Operation,
        error: CapsuleError,
        failure: SSHTerminalFailure? = nil,
        exitStatus: Int? = nil,
        reason: SSHTerminalTerminationReason? = nil
    ) {
        let failure = failure ?? terminalFailure(for: error)
        if case .trustRequired = error {
            try? transition(.trustRequired, for: operation)
        } else if error == .credentialPassphraseRequired {
            try? transition(.credentialRequired, for: operation)
        }
        try? transition(.fail(failure), for: operation)
        let reason = reason ?? (error == .terminalKeepaliveTimedOut
            ? .keepaliveFailure
            : .failed(failure))
        let result = SSHTerminalFailureResult(
            requestID: operation.request.id,
            failure: failure,
            error: error,
            exitStatus: exitStatus,
            terminationReason: reason,
            durationMilliseconds: operation.startedAt.duration(to: .now)
                .capsuleMilliseconds
        )
        publishTerminal(.failed(result), for: operation)
    }

    func publishTerminal(
        _ outcome: SSHTerminalOutcome,
        for operation: Operation
    ) {
        if isCurrent(operation) { self.operation = nil }
        _ = operation.continuation.yield(.terminated(outcome))
        operation.continuation.finish()
    }
}
