import Crypto
import Foundation
import NIOConcurrencyHelpers
import NIOCore
@preconcurrency import NIOSSH

enum TrustValidationError: Error, Sendable {
    case required(HostKeyPresentation)
    case changed(previous: HostKeyPresentation, presented: HostKeyPresentation)
}

final class HostKeyValidator: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private let expected: KnownHostRecord?

    init(expected: KnownHostRecord?) {
        self.expected = expected
    }

    func validateHostKey(
        hostKey: NIOSSHPublicKey,
        validationCompletePromise: EventLoopPromise<Void>
    ) {
        let presented = Self.presentation(for: hostKey)
        guard let expected else {
            validationCompletePromise.fail(TrustValidationError.required(presented))
            return
        }
        guard expected.openSSHKey == presented.openSSHKey else {
            validationCompletePromise.fail(
                TrustValidationError.changed(
                    previous: HostKeyPresentation(
                        algorithm: expected.algorithm,
                        openSSHKey: expected.openSSHKey,
                        fingerprint: expected.fingerprint
                    ),
                    presented: presented
                )
            )
            return
        }
        validationCompletePromise.succeed(())
    }

    private static func presentation(for key: NIOSSHPublicKey) -> HostKeyPresentation {
        let openSSHKey = String(openSSHPublicKey: key)
        let fields = openSSHKey.split(separator: " ")
        let algorithm = fields.first.map(String.init) ?? "unknown"
        let fingerprint: String
        if fields.count >= 2, let blob = Data(base64Encoded: String(fields[1])) {
            fingerprint = "SHA256:" + Data(SHA256.hash(data: blob))
                .base64EncodedString()
                .replacingOccurrences(of: "=", with: "")
        } else {
            fingerprint = "invalid"
        }
        return HostKeyPresentation(
            algorithm: algorithm,
            openSSHKey: openSSHKey,
            fingerprint: fingerprint
        )
    }
}

final class SSHHandshakeHandler: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = Any

    let authenticated: EventLoopFuture<Void>
    private let promise: EventLoopPromise<Void>
    private var completed = false

    init(eventLoop: EventLoop) {
        let promise = eventLoop.makePromise(of: Void.self)
        self.promise = promise
        authenticated = promise.futureResult
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is UserAuthSuccessEvent { complete(.success(())) }
        context.fireUserInboundEventTriggered(event)
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        complete(.failure(error))
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        complete(.failure(ChannelError.eof))
        context.fireChannelInactive()
    }

    func handlerRemoved(context: ChannelHandlerContext) {
        complete(.failure(ChannelError.eof))
    }

    private func complete(_ result: Result<Void, Error>) {
        guard !completed else { return }
        completed = true
        promise.completeWith(result)
    }
}

final class ProbeOutputHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData

    let result: EventLoopFuture<ByteBuffer>
    private let promise: EventLoopPromise<ByteBuffer>
    private var accumulator: ProbeOutputAccumulator
    private var completed = false
    private var pendingFailure: Error?

    init(eventLoop: EventLoop, maximumBytes: Int) {
        let promise = eventLoop.makePromise(of: ByteBuffer.self)
        self.promise = promise
        result = promise.futureResult
        accumulator = ProbeOutputAccumulator(maximumBytes: maximumBytes)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard pendingFailure == nil, !completed else { return }
        let channelData = unwrapInboundIn(data)
        guard case .byteBuffer(let bytes) = channelData.data else { return }
        do {
            switch channelData.type {
            case .channel: try accumulator.appendStdout(Data(bytes.readableBytesView))
            case .stdErr: try accumulator.receiveStderr(Data(bytes.readableBytesView))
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
            apply(context: context) { try accumulator.receiveExitStatus(status.exitStatus) }
        case is ChannelFailureEvent:
            complete(.failure(CapsuleError.connectionFailed(.probe)))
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
            let data = try accumulator.finish()
            var buffer = context.channel.allocator.buffer(capacity: data.count)
            buffer.writeBytes(data)
            complete(.success(buffer))
        } catch {
            complete(.failure(error))
        }
    }

    private func apply(context: ChannelHandlerContext, operation: () throws -> Void) {
        guard pendingFailure == nil, !completed else { return }
        do {
            try operation()
        } catch {
            pendingFailure = error
        }
    }

    private func complete(_ result: Result<ByteBuffer, Error>) {
        guard !completed else { return }
        completed = true
        promise.completeWith(result)
    }
}

enum CancellationReason: Sendable {
    case timeout
    case user
}

final class SSHConnectionBox: @unchecked Sendable {
    private struct State {
        var transportChannel: Channel?
        var sessionChannel: Channel?
        var cancellationReason: CancellationReason?
    }

    private let state = NIOLockedValueBox(State())

    var cancellationReason: CancellationReason? {
        state.withLockedValue { $0.cancellationReason }
    }

    var hasTransportChannel: Bool {
        state.withLockedValue { $0.transportChannel != nil }
    }

    var hasSessionChannel: Bool {
        state.withLockedValue { $0.sessionChannel != nil }
    }

    func setChannel(_ channel: Channel) {
        set(channel, keyPath: \.transportChannel)
    }

    func setSessionChannel(_ channel: Channel) {
        set(channel, keyPath: \.sessionChannel)
    }

    func cancelAndWait(_ reason: CancellationReason) async {
        _ = await cancelAndWaitReportingFailure(reason)
    }

    func cancelAndWaitReportingFailure(
        _ reason: CancellationReason
    ) async -> Bool {
        let channels = channelsForCancellation(reason)
        return await Self.awaitClose(channels.0, channels.1)
    }

    func closeAndWait() async {
        _ = await closeAndWaitReportingFailure()
    }

    func closeAndWaitReportingFailure() async -> Bool {
        let channels = state.withLockedValue { ($0.sessionChannel, $0.transportChannel) }
        return await Self.awaitClose(channels.0, channels.1)
    }

    private func set(_ channel: Channel, keyPath: WritableKeyPath<State, Channel?>) {
        let shouldClose = state.withLockedValue { state in
            state[keyPath: keyPath] = channel
            return state.cancellationReason != nil
        }
        if shouldClose { channel.close(promise: nil) }
    }

    private static func closeFuture(_ channel: Channel) -> EventLoopFuture<Void> {
        guard channel.isActive else {
            return channel.eventLoop.makeSucceededVoidFuture()
        }
        let promise = channel.eventLoop.makePromise(of: Void.self)
        channel.close(promise: promise)
        return promise.futureResult
    }

    private static func awaitClose(
        _ session: Channel?,
        _ transport: Channel?
    ) async -> Bool {
        let sessionClose = session.map { ($0, closeFuture($0)) }
        let transportClose = transport.map { ($0, closeFuture($0)) }
        let sessionClosed = await confirmInactive(sessionClose)
        let transportClosed = await confirmInactive(transportClose)
        return sessionClosed && transportClosed
    }

    private static func confirmInactive(
        _ close: (Channel, EventLoopFuture<Void>)?
    ) async -> Bool {
        guard let (channel, future) = close else { return true }
        do {
            try await future.get()
            return true
        } catch {
            return !channel.isActive
        }
    }

    private func channelsForCancellation(
        _ reason: CancellationReason
    ) -> (Channel?, Channel?) {
        state.withLockedValue { state in
            if state.cancellationReason == nil { state.cancellationReason = reason }
            return (state.sessionChannel, state.transportChannel)
        }
    }
}

final class SSHOperationRace<Value: Sendable>: @unchecked Sendable {
    private struct State {
        var continuation: CheckedContinuation<Value, Error>?
        var tasks: [Task<Void, Never>] = []
        var result: Result<Value, Error>?
        var resolved = false
    }

    private let state = NIOLockedValueBox(State())

    func install(_ continuation: CheckedContinuation<Value, Error>) {
        let result = state.withLockedValue { state -> Result<Value, Error>? in
            if let result = state.result { return result }
            state.continuation = continuation
            return nil
        }
        if let result { continuation.resume(with: result) }
    }

    func track(_ tasks: [Task<Void, Never>]) {
        let shouldCancel = state.withLockedValue { state in
            guard !state.resolved else { return true }
            state.tasks = tasks
            return false
        }
        if shouldCancel { tasks.forEach { $0.cancel() } }
    }

    func resolve(_ result: sending Result<Value, Error>) {
        let completion = state.withLockedValue { state -> (
            CheckedContinuation<Value, Error>?,
            [Task<Void, Never>]
        )? in
            guard !state.resolved else { return nil }
            state.resolved = true
            guard let continuation = state.continuation else {
                state.result = result
                return nil
            }
            let completion = (continuation, state.tasks)
            state.continuation = nil
            state.tasks = []
            return completion
        }
        guard let completion else { return }
        completion.0?.resume(with: result)
        completion.1.forEach { $0.cancel() }
    }
}
