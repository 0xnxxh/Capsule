import Foundation
import NIOCore
@preconcurrency import NIOSSH

struct SSHTerminalChannelActivity: Equatable, Sendable {
    let pendingInboundBytes: Int
    let pendingReads: Int
}

struct SSHTerminalChannelTermination: Equatable, Sendable {
    let exitStatus: Int?
    let reason: SSHTerminalTerminationReason
}

final class SSHTerminalChannelHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData

    let eventLoop: EventLoop
    let termination: EventLoopFuture<SSHTerminalChannelTermination>

    private let policy: TerminalStreamPolicy
    private let onOutput: @Sendable (SSHTerminalOutputChunk) -> Void
    private let terminationPromise: EventLoopPromise<SSHTerminalChannelTermination>
    private var context: ChannelHandlerContext?
    private var pending = ByteBufferAllocator().buffer(capacity: 0)
    private var unacknowledged: SSHTerminalOutputChunk?
    private var nextToken: UInt64 = 1
    private var exitStatus: Int?
    private var receivedRemoteTermination = false
    private var readingStarted = false
    private var readPending = false
    private var remoteClosed = false
    private var requestReply: (
        promise: EventLoopPromise<Void>,
        failure: CapsuleError
    )?
    private var completed = false

    init(
        eventLoop: EventLoop,
        policy: TerminalStreamPolicy,
        onOutput: @escaping @Sendable (SSHTerminalOutputChunk) -> Void
    ) {
        let promise = eventLoop.makePromise(of: SSHTerminalChannelTermination.self)
        self.eventLoop = eventLoop
        self.policy = policy
        self.onOutput = onOutput
        terminationPromise = promise
        termination = promise.futureResult
    }

    func handlerAdded(context: ChannelHandlerContext) {
        self.context = context
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        readPending = false
        let channelData = unwrapInboundIn(data)
        guard case .byteBuffer(let bytes) = channelData.data else { return }
        let incomingCount = bytes.readableBytes
        guard pendingInboundBytes + incomingCount
                <= policy.maximumPendingInboundBytes else {
            fail(CapsuleError.terminalStreamBackpressure, context: context)
            return
        }
        pending.writeBytes(bytes.readableBytesView)
        deliverNextOrRead()
    }

    func userInboundEventTriggered(
        context: ChannelHandlerContext,
        event: Any
    ) {
        switch event {
        case is ChannelSuccessEvent:
            resolveRequestReply(.success(()))
        case is ChannelFailureEvent where requestReply != nil:
            guard let failure = requestReply?.failure else { return }
            resolveRequestReply(.failure(failure))
        case let status as SSHChannelRequestEvent.ExitStatus:
            guard !receivedRemoteTermination else {
                fail(CapsuleError.terminalDuplicateExitStatus, context: context)
                return
            }
            receivedRemoteTermination = true
            exitStatus = status.exitStatus
        case is SSHChannelRequestEvent.ExitSignal:
            guard !receivedRemoteTermination else {
                fail(CapsuleError.terminalDuplicateExitStatus, context: context)
                return
            }
            receivedRemoteTermination = true
        case is ChannelFailureEvent:
            fail(CapsuleError.connectionFailed(.transport), context: context)
        default:
            context.fireUserInboundEventTriggered(event)
        }
    }

    func channelInactive(context: ChannelHandlerContext) {
        remoteClosed = true
        readPending = false
        failPendingRequestReply()
        finishRemoteCloseIfDrained()
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        guard readingStarted else {
            fail(error, context: context)
            return
        }
        remoteClosed = true
        readPending = false
        failPendingRequestReply()
        context.close(promise: nil)
        finishRemoteCloseIfDrained()
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        guard !completed else { return }
        remoteClosed = true
        readPending = false
        failPendingRequestReply()
        finishRemoteCloseIfDrained()
    }

    func startReading() -> EventLoopFuture<Void> {
        eventLoop.submit {
            self.readingStarted = true
            self.deliverNextOrRead()
        }
    }

    func acknowledgeOutput(token: UInt64) -> EventLoopFuture<Void> {
        eventLoop.submit {
            guard self.unacknowledged?.token == token else {
                throw CapsuleError.invalidTerminalOutputAcknowledgement
            }
            self.unacknowledged = nil
            self.deliverNextOrRead()
        }
    }

    func expectRequestReply(failure: CapsuleError) -> EventLoopFuture<Void> {
        let promise = eventLoop.makePromise(of: Void.self)
        eventLoop.execute {
            guard self.requestReply == nil else {
                promise.fail(CapsuleError.terminalRequestReplyInProgress)
                return
            }
            self.requestReply = (promise, failure)
        }
        return promise.futureResult
    }

    func abort(_ error: Error) -> EventLoopFuture<Void> {
        eventLoop.submit {
            guard !self.completed else { return }
            self.complete(.failure(error))
            self.context?.close(promise: nil)
        }
    }

    func activity() -> EventLoopFuture<SSHTerminalChannelActivity> {
        eventLoop.submit {
            SSHTerminalChannelActivity(
                pendingInboundBytes: self.pendingInboundBytes,
                pendingReads: self.readPending ? 1 : 0
            )
        }
    }

    private var pendingInboundBytes: Int {
        pending.readableBytes + (unacknowledged?.bytes.count ?? 0)
    }

    private func deliverNextOrRead() {
        guard !completed, unacknowledged == nil else { return }
        if pending.readableBytes > 0 {
            let count = min(
                policy.maximumInboundChunkBytes,
                pending.readableBytes
            )
            guard let bytes = pending.readBytes(length: count) else { return }
            let chunk = SSHTerminalOutputChunk(
                token: nextToken,
                bytes: Data(bytes)
            )
            nextToken &+= 1
            unacknowledged = chunk
            onOutput(chunk)
            return
        }
        if remoteClosed {
            finishRemoteCloseIfDrained()
            return
        }
        guard !readPending, let context else { return }
        readPending = true
        context.read()
    }

    private func fail(_ error: Error, context: ChannelHandlerContext) {
        complete(.failure(error))
        context.close(promise: nil)
    }

    private func complete(
        _ result: Result<SSHTerminalChannelTermination, Error>
    ) {
        guard !completed else { return }
        completed = true
        pending.clear()
        unacknowledged = nil
        readPending = false
        requestReply?.promise.fail(ChannelError.eof)
        requestReply = nil
        terminationPromise.completeWith(result)
    }

    private func resolveRequestReply(_ result: Result<Void, Error>) {
        guard let requestReply else { return }
        self.requestReply = nil
        requestReply.promise.completeWith(result)
    }

    private func failPendingRequestReply() {
        guard let requestReply else { return }
        self.requestReply = nil
        requestReply.promise.fail(ChannelError.eof)
    }

    private func finishRemoteCloseIfDrained() {
        guard remoteClosed,
              pending.readableBytes == 0,
              unacknowledged == nil,
              !completed else { return }
        let reason: SSHTerminalTerminationReason = receivedRemoteTermination
            ? .remoteExit
            : .networkDisconnect
        complete(
            .success(
                SSHTerminalChannelTermination(
                    exitStatus: exitStatus,
                    reason: reason
                )
            )
        )
    }
}
