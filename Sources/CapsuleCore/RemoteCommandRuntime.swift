import Foundation
import NIOCore
@preconcurrency import NIOSSH

final class RemoteCommandOutputHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData

    let result: EventLoopFuture<RemoteCommandCapturedOutput>
    private let promise: EventLoopPromise<RemoteCommandCapturedOutput>
    private var accumulator: RemoteCommandOutputAccumulator
    private var completed = false
    private var pendingFailure: Error?

    init(eventLoop: EventLoop, policy: RemoteCommandOutputPolicy) {
        let promise = eventLoop.makePromise(of: RemoteCommandCapturedOutput.self)
        self.promise = promise
        result = promise.futureResult
        accumulator = RemoteCommandOutputAccumulator(policy: policy)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard pendingFailure == nil, !completed else { return }
        let channelData = unwrapInboundIn(data)
        guard case .byteBuffer(let bytes) = channelData.data else { return }
        do {
            let data = Data(bytes.readableBytesView)
            switch channelData.type {
            case .channel: try accumulator.appendStandardOutput(data)
            case .stdErr: try accumulator.appendStandardError(data)
            default: break
            }
        } catch {
            pendingFailure = error
        }
    }

    func channelReadComplete(context: ChannelHandlerContext) {
        context.fireChannelReadComplete()
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case let status as SSHChannelRequestEvent.ExitStatus:
            apply(context: context) {
                try accumulator.receiveExitStatus(status.exitStatus)
            }
        case is ChannelFailureEvent:
            complete(.failure(CapsuleError.connectionFailed(.transport)))
            context.close(promise: nil)
        default:
            context.fireUserInboundEventTriggered(event)
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        complete(.failure(error))
        context.close(promise: nil)
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        if let pendingFailure {
            complete(.failure(pendingFailure))
            return
        }
        do {
            complete(.success(try accumulator.finish()))
        } catch {
            complete(.failure(error))
        }
    }

    private func apply(
        context: ChannelHandlerContext,
        operation: () throws -> Void
    ) {
        guard pendingFailure == nil, !completed else { return }
        do {
            try operation()
        } catch {
            pendingFailure = error
        }
    }

    private func complete(
        _ result: Result<RemoteCommandCapturedOutput, Error>
    ) {
        guard !completed else { return }
        completed = true
        promise.completeWith(result)
    }
}
