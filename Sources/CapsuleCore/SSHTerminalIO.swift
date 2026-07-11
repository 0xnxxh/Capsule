import Foundation
import NIOCore
@preconcurrency import NIOSSH

extension SSHTerminalService {
    public func acknowledgeOutput(requestID: UUID, token: UInt64) async throws {
        let operation = try currentOperation(requestID: requestID)
        guard let handler = operation.handler else {
            throw CapsuleError.terminalSessionNotActive
        }
        try await handler.acknowledgeOutput(token: token).get()
        resetWatchdog(for: operation)
    }

    public func sendInput(requestID: UUID, bytes: Data) async throws {
        let operation = try currentOperation(requestID: requestID)
        let policy = operation.request.streamPolicy
        guard bytes.count <= policy.maximumInputBytes else {
            throw CapsuleError.terminalInputTooLarge
        }
        guard operation.pendingWriteBytes + bytes.count
                <= policy.maximumQueuedOutboundBytes else {
            throw CapsuleError.terminalInputQueueExceeded
        }
        guard case .active = operation.stateMachine.state else {
            throw CapsuleError.terminalSessionNotActive
        }
        guard !bytes.isEmpty else { return }
        guard let channel = operation.sessionChannel else {
            throw CapsuleError.terminalSessionNotActive
        }

        operation.pendingWrites += 1
        operation.pendingWriteBytes += bytes.count
        do {
            try await writeInput(bytes, policy: policy, to: channel)
            finishWrite(bytes.count, for: operation)
            resetWatchdog(for: operation)
        } catch {
            finishWrite(bytes.count, for: operation)
            let mapped = SSHConnectionRuntime.map(error, fallbackStage: .transport)
            await requestFailure(mapped, for: operation)
            throw mapped
        }
    }

    public func resize(requestID: UUID, size: TerminalSize) throws {
        let operation = try currentOperation(requestID: requestID)
        switch operation.stateMachine.state {
        case .connecting, .allocatingPTY:
            operation.pendingResize = size
            return
        case .active:
            break
        default:
            throw CapsuleError.terminalSessionNotActive
        }
        operation.pendingResize = size
        guard !operation.resizeInFlight else { return }
        scheduleResize(for: operation)
    }

    public func fail(requestID: UUID, error: CapsuleError) async {
        guard let operation, operation.request.id == requestID else { return }
        await requestFailure(error, for: operation)
    }

    func finishWrite(_ byteCount: Int, for operation: Operation) {
        guard isCurrent(operation) else { return }
        operation.pendingWrites = max(0, operation.pendingWrites - 1)
        operation.pendingWriteBytes = max(
            0,
            operation.pendingWriteBytes - byteCount
        )
    }

    func writeInput(
        _ bytes: Data,
        policy: TerminalStreamPolicy,
        to channel: Channel
    ) async throws {
        var future = channel.eventLoop.makeSucceededVoidFuture()
        var offset = 0
        while offset < bytes.count {
            let end = min(
                offset + policy.maximumOutboundChunkBytes,
                bytes.count
            )
            let chunk = bytes[offset..<end]
            future = future.flatMap {
                var buffer = channel.allocator.buffer(capacity: chunk.count)
                buffer.writeBytes(chunk)
                return channel.writeAndFlush(
                    SSHChannelData(type: .channel, data: .byteBuffer(buffer))
                )
            }
            offset = end
        }
        try await future.get()
    }

    func scheduleResize(for operation: Operation) {
        guard operation.resizeTask == nil else { return }
        operation.resizeTask = Task {
            do { try await Task.sleep(for: .milliseconds(75)) } catch { return }
            await self.flushResize(requestID: operation.request.id)
        }
    }

    func flushResize(requestID: UUID) async {
        guard let operation,
              operation.request.id == requestID,
              case .active = operation.stateMachine.state,
              !operation.resizeInFlight,
              let size = operation.pendingResize,
              let channel = operation.sessionChannel else { return }
        operation.resizeTask = nil
        operation.pendingResize = nil
        operation.resizeInFlight = true
        do {
            try await channel.triggerUserOutboundEvent(
                SSHChannelRequestEvent.WindowChangeRequest(
                    terminalCharacterWidth: size.columns,
                    terminalRowHeight: size.rows,
                    terminalPixelWidth: 0,
                    terminalPixelHeight: 0
                )
            ).get()
            operation.resizeInFlight = false
            resetWatchdog(for: operation)
            if operation.pendingResize != nil { scheduleResize(for: operation) }
        } catch {
            operation.resizeInFlight = false
            await requestFailure(.terminalResizeFailed, for: operation)
        }
    }

    func resetWatchdog(for operation: Operation) {
        guard isCurrent(operation), case .active = operation.stateMachine.state else {
            return
        }
        operation.watchdog?.cancel()
        let timeout = operation.request.keepalivePolicy
            .inactivityTimeoutSeconds
        operation.watchdog = Task {
            do { try await Task.sleep(for: .seconds(timeout)) } catch { return }
            await self.watchdogExpired(requestID: operation.request.id)
        }
    }

    func watchdogExpired(requestID: UUID) async {
        guard let operation, operation.request.id == requestID else { return }
        await requestFailure(.terminalKeepaliveTimedOut, for: operation)
    }

    func connectionTimedOut(requestID: UUID) async {
        guard let operation,
              operation.request.id == requestID else { return }
        switch operation.stateMachine.state {
        case .connecting, .allocatingPTY:
            await requestFailure(.operationTimedOut, for: operation)
        default:
            return
        }
    }

    func terminalFailure(for error: CapsuleError) -> SSHTerminalFailure {
        switch error {
        case .trustRequired, .hostKeyChanged, .knownHostMismatch:
            .trust
        case .credentialPassphraseRequired, .credentialMissing,
             .missingCredentialReference, .unsupportedPrivateKey,
             .vaultLocked, .vaultMissing:
            .credential
        case .authenticationFailed:
            .authentication
        case .terminalPTYAllocationFailed:
            .ptyAllocation
        case .terminalShellStartupFailed:
            .shellStartup
        case .terminalResizeFailed:
            .resize
        case .terminalKeepaliveTimedOut:
            .keepalive
        case .invalidTerminalPasteEncoding:
            .encoding
        case .terminalEmulatorBusy, .terminalEmulatorChunkTooLarge,
             .terminalEmulatorFailed, .terminalResourceMissing,
             .terminalResourceIntegrityFailed, .invalidTerminalBridgeMessage:
            .emulation
        case .terminalPasteTooLarge:
            .validation
        case .terminalStreamBackpressure,
             .terminalInputQueueExceeded,
             .terminalEventStreamOverflow:
            .streamBackpressure
        case .invalidTerminalSize, .invalidTerminalKeepalivePolicy,
             .invalidTerminalStreamPolicy, .invalidTerminalType,
             .invalidTerminalConnectionTimeout,
             .terminalSessionRequestStale,
             .invalidTerminalStateTransition,
             .invalidTerminalOutputAcknowledgement,
             .terminalInputTooLarge:
            .validation
        case .terminalCleanupFailed:
            .cleanup
        default:
            .transport
        }
    }
}
