import Foundation
import NIOCore
import NIOEmbedded
@preconcurrency import NIOSSH
import XCTest
@testable import CapsuleCore

final class SSHTerminalChannelHandlerTests: XCTestCase {
    private struct SimulatedTransportError: Error {}

    func testMergesPTYDataAndDeliversOneAcknowledgedChunkAtATime() throws {
        let recorder = TerminalChunkRecorder()
        let policy = try makePolicy(chunkBytes: 3, pendingBytes: 12)
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: policy,
            onOutput: recorder.record
        )
        let channel = try makeChannel(handler: handler)
        defer { XCTAssertNoThrow(try channel.finish()) }

        _ = try resolve(handler.startReading(), on: channel)
        XCTAssertEqual(
            try resolve(handler.activity(), on: channel).pendingReads,
            1
        )

        XCTAssertNoThrow(
            try channel.writeInbound(channelData("abcdef", type: .channel))
        )
        XCTAssertNoThrow(
            try channel.writeInbound(channelData("ghi", type: .stdErr))
        )

        XCTAssertEqual(recorder.snapshot(), [chunk(1, "abc")])
        XCTAssertEqual(
            try resolve(handler.activity(), on: channel).pendingInboundBytes,
            9
        )
        XCTAssertEqual(
            try resolve(handler.activity(), on: channel).pendingReads,
            0
        )

        _ = try resolve(handler.acknowledgeOutput(token: 1), on: channel)
        XCTAssertEqual(recorder.snapshot(), [chunk(1, "abc"), chunk(2, "def")])

        _ = try resolve(handler.acknowledgeOutput(token: 2), on: channel)
        XCTAssertEqual(
            recorder.snapshot(),
            [chunk(1, "abc"), chunk(2, "def"), chunk(3, "ghi")]
        )

        _ = try resolve(handler.acknowledgeOutput(token: 3), on: channel)
        XCTAssertEqual(
            try resolve(handler.activity(), on: channel).pendingInboundBytes,
            0
        )
        XCTAssertEqual(
            try resolve(handler.activity(), on: channel).pendingReads,
            1
        )
    }

    func testWrongOrDuplicateAcknowledgementFailsWithoutReleasingBytes() throws {
        let recorder = TerminalChunkRecorder()
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 3, pendingBytes: 12),
            onOutput: recorder.record
        )
        let channel = try makeChannel(handler: handler)
        defer { XCTAssertNoThrow(try channel.finish()) }

        _ = try resolve(handler.startReading(), on: channel)
        XCTAssertNoThrow(try channel.writeInbound(channelData("abcdef")))

        XCTAssertThrowsError(
            try resolve(handler.acknowledgeOutput(token: 2), on: channel)
        ) {
            XCTAssertEqual(
                $0 as? CapsuleError,
                .invalidTerminalOutputAcknowledgement
            )
        }
        XCTAssertEqual(recorder.snapshot(), [chunk(1, "abc")])
        XCTAssertEqual(
            try resolve(handler.activity(), on: channel).pendingInboundBytes,
            6
        )

        _ = try resolve(handler.acknowledgeOutput(token: 1), on: channel)
        XCTAssertThrowsError(
            try resolve(handler.acknowledgeOutput(token: 1), on: channel)
        ) {
            XCTAssertEqual(
                $0 as? CapsuleError,
                .invalidTerminalOutputAcknowledgement
            )
        }
        XCTAssertEqual(recorder.snapshot(), [chunk(1, "abc"), chunk(2, "def")])
    }

    func testPendingInboundOverflowFailsAndClosesTheChannel() throws {
        let recorder = TerminalChunkRecorder()
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 2, pendingBytes: 4),
            onOutput: recorder.record
        )
        let channel = try makeChannel(handler: handler)
        defer { _ = try? channel.finish() }

        _ = try resolve(handler.startReading(), on: channel)
        XCTAssertNoThrow(
            try channel.writeInbound(
                channelData(Data(repeating: 0x61, count: 128 * 1_024 + 1))
            )
        )

        XCTAssertThrowsError(try handler.termination.wait()) {
            XCTAssertEqual($0 as? CapsuleError, .terminalStreamBackpressure)
        }
        XCTAssertEqual(recorder.snapshot(), [])
        XCTAssertFalse(channel.isActive)
    }

    func testExitStatusIsSeparateFromPTYBytes() throws {
        let recorder = TerminalChunkRecorder()
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 16, pendingBytes: 32),
            onOutput: recorder.record
        )
        let channel = try makeChannel(handler: handler)
        defer { _ = try? channel.finish() }

        _ = try resolve(handler.startReading(), on: channel)
        XCTAssertNoThrow(try channel.writeInbound(channelData("logout\r\n")))
        channel.pipeline.fireUserInboundEventTriggered(
            SSHChannelRequestEvent.ExitStatus(exitStatus: 7)
        )
        channel.pipeline.fireChannelInactive()

        XCTAssertEqual(recorder.snapshot(), [chunk(1, "logout\r\n")])
        _ = try resolve(handler.acknowledgeOutput(token: 1), on: channel)
        XCTAssertEqual(
            try handler.termination.wait(),
            SSHTerminalChannelTermination(
                exitStatus: 7,
                reason: .remoteExit
            )
        )
    }

    func testCloseWithoutRemoteExitIsNetworkDisconnect() throws {
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 16, pendingBytes: 32),
            onOutput: { _ in }
        )
        let channel = try makeChannel(handler: handler)
        defer { _ = try? channel.finish() }

        _ = try resolve(handler.startReading(), on: channel)
        channel.pipeline.fireChannelInactive()

        XCTAssertEqual(
            try handler.termination.wait(),
            SSHTerminalChannelTermination(
                exitStatus: nil,
                reason: .networkDisconnect
            )
        )
    }

    func testActiveTransportErrorIsNetworkDisconnectAfterBufferedOutput() throws {
        let recorder = TerminalChunkRecorder()
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 3, pendingBytes: 12),
            onOutput: recorder.record
        )
        let channel = try makeChannel(handler: handler)
        defer { _ = try? channel.finish() }

        _ = try resolve(handler.startReading(), on: channel)
        XCTAssertNoThrow(try channel.writeInbound(channelData("abcdef")))
        channel.eventLoop.execute {
            channel.pipeline.fireErrorCaught(
                SimulatedTransportError()
            )
        }
        runLoop(channel)

        XCTAssertEqual(recorder.snapshot(), [chunk(1, "abc")])
        _ = try resolve(handler.acknowledgeOutput(token: 1), on: channel)
        XCTAssertEqual(recorder.snapshot(), [chunk(1, "abc"), chunk(2, "def")])
        _ = try resolve(handler.acknowledgeOutput(token: 2), on: channel)
        XCTAssertEqual(
            try handler.termination.wait(),
            SSHTerminalChannelTermination(
                exitStatus: nil,
                reason: .networkDisconnect
            )
        )
    }

    func testRemoteCloseWaitsForAllBufferedBytesToBeAcknowledged() throws {
        let recorder = TerminalChunkRecorder()
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 3, pendingBytes: 12),
            onOutput: recorder.record
        )
        let completion = TerminalCompletionRecorder()
        handler.termination.whenComplete(completion.record)
        let channel = try makeChannel(handler: handler)
        defer { _ = try? channel.finish() }

        _ = try resolve(handler.startReading(), on: channel)
        XCTAssertNoThrow(try channel.writeInbound(channelData("abcdef")))
        channel.pipeline.fireUserInboundEventTriggered(
            SSHChannelRequestEvent.ExitStatus(exitStatus: 0)
        )
        channel.pipeline.fireChannelInactive()

        XCTAssertEqual(recorder.snapshot(), [chunk(1, "abc")])
        XCTAssertFalse(completion.isComplete)

        _ = try resolve(handler.acknowledgeOutput(token: 1), on: channel)
        XCTAssertEqual(recorder.snapshot(), [chunk(1, "abc"), chunk(2, "def")])
        XCTAssertFalse(completion.isComplete)

        _ = try resolve(handler.acknowledgeOutput(token: 2), on: channel)
        XCTAssertEqual(
            try handler.termination.wait(),
            SSHTerminalChannelTermination(
                exitStatus: 0,
                reason: .remoteExit
            )
        )
    }

    func testExplicitAbortEndsPendingAcknowledgementWait() throws {
        let recorder = TerminalChunkRecorder()
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 3, pendingBytes: 12),
            onOutput: recorder.record
        )
        let channel = try makeChannel(handler: handler)
        defer { _ = try? channel.finish() }

        _ = try resolve(handler.startReading(), on: channel)
        XCTAssertNoThrow(try channel.writeInbound(channelData("abcdef")))
        _ = try resolve(
            handler.abort(CapsuleError.operationCancelled),
            on: channel
        )

        XCTAssertThrowsError(try handler.termination.wait()) {
            XCTAssertEqual($0 as? CapsuleError, .operationCancelled)
        }
        XCTAssertFalse(channel.isActive)
    }

    func testDuplicateExitStatusFailsExplicitly() throws {
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 16, pendingBytes: 32),
            onOutput: { _ in }
        )
        let channel = try makeChannel(handler: handler)
        defer { _ = try? channel.finish() }

        channel.pipeline.fireUserInboundEventTriggered(
            SSHChannelRequestEvent.ExitStatus(exitStatus: 0)
        )
        channel.pipeline.fireUserInboundEventTriggered(
            SSHChannelRequestEvent.ExitStatus(exitStatus: 1)
        )

        XCTAssertThrowsError(try handler.termination.wait()) {
            XCTAssertEqual($0 as? CapsuleError, .terminalDuplicateExitStatus)
        }
        XCTAssertFalse(channel.isActive)
    }

    func testExitSignalIsRemoteExitWithoutFabricatedStatus() throws {
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 16, pendingBytes: 32),
            onOutput: { _ in }
        )
        let channel = try makeChannel(handler: handler)
        defer { _ = try? channel.finish() }

        channel.pipeline.fireUserInboundEventTriggered(
            SSHChannelRequestEvent.ExitSignal(
                signalName: "TERM",
                errorMessage: "terminated",
                language: "en",
                dumpedCore: false
            )
        )
        channel.pipeline.fireChannelInactive()

        XCTAssertEqual(
            try handler.termination.wait(),
            SSHTerminalChannelTermination(
                exitStatus: nil,
                reason: .remoteExit
            )
        )
    }

    func testPTYAndShellRepliesAreAcknowledgedExplicitly() throws {
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 16, pendingBytes: 32),
            onOutput: { _ in }
        )
        let channel = try makeChannel(handler: handler)
        defer { XCTAssertNoThrow(try channel.finish()) }

        let ptyReply = handler.expectRequestReply(
            failure: .terminalPTYAllocationFailed
        )
        runLoop(channel)
        channel.pipeline.fireUserInboundEventTriggered(ChannelSuccessEvent())
        XCTAssertNoThrow(try resolve(ptyReply, on: channel))

        let shellReply = handler.expectRequestReply(
            failure: .terminalShellStartupFailed
        )
        runLoop(channel)
        channel.pipeline.fireUserInboundEventTriggered(ChannelFailureEvent())
        XCTAssertThrowsError(try resolve(shellReply, on: channel)) {
            XCTAssertEqual($0 as? CapsuleError, .terminalShellStartupFailed)
        }
    }

    func testOverlappingRequestRepliesFailBeforeSending() throws {
        let handler = SSHTerminalChannelHandler(
            eventLoop: EmbeddedEventLoop(),
            policy: try makePolicy(chunkBytes: 16, pendingBytes: 32),
            onOutput: { _ in }
        )
        let channel = try makeChannel(handler: handler)
        defer { XCTAssertNoThrow(try channel.finish()) }

        let first = handler.expectRequestReply(
            failure: .terminalPTYAllocationFailed
        )
        runLoop(channel)
        let second = handler.expectRequestReply(
            failure: .terminalShellStartupFailed
        )

        XCTAssertThrowsError(try resolve(second, on: channel)) {
            XCTAssertEqual($0 as? CapsuleError, .terminalRequestReplyInProgress)
        }
        channel.pipeline.fireUserInboundEventTriggered(ChannelSuccessEvent())
        XCTAssertNoThrow(try resolve(first, on: channel))
    }

    private func makeChannel(
        handler: SSHTerminalChannelHandler
    ) throws -> EmbeddedChannel {
        let loop = try XCTUnwrap(handler.eventLoop as? EmbeddedEventLoop)
        let channel = EmbeddedChannel(loop: loop)
        try channel.setOption(ChannelOptions.autoRead, value: false).wait()
        try channel.pipeline.syncOperations.addHandler(handler)
        return channel
    }

    private func makePolicy(
        chunkBytes: Int,
        pendingBytes: Int
    ) throws -> TerminalStreamPolicy {
        try TerminalStreamPolicy(
            maximumInboundChunkBytes: chunkBytes,
            maximumPendingInboundBytes: max(pendingBytes, 128 * 1_024),
            maximumOutboundChunkBytes: chunkBytes,
            maximumInputBytes: max(chunkBytes, 8),
            maximumQueuedOutboundBytes: max(pendingBytes, 8)
        )
    }

    private func resolve<Value: Sendable>(
        _ future: EventLoopFuture<Value>,
        on channel: EmbeddedChannel
    ) throws -> Value {
        let loop = try XCTUnwrap(channel.eventLoop as? EmbeddedEventLoop)
        loop.run()
        return try future.wait()
    }

    private func runLoop(_ channel: EmbeddedChannel) {
        (channel.eventLoop as? EmbeddedEventLoop)?.run()
    }

    private func channelData(
        _ value: String,
        type: SSHChannelData.DataType = .channel
    ) -> SSHChannelData {
        channelData(Data(value.utf8), type: type)
    }

    private func channelData(
        _ value: Data,
        type: SSHChannelData.DataType = .channel
    ) -> SSHChannelData {
        SSHChannelData(
            type: type,
            data: .byteBuffer(ByteBuffer(bytes: value))
        )
    }

    private func chunk(_ token: UInt64, _ value: String) -> SSHTerminalOutputChunk {
        SSHTerminalOutputChunk(token: token, bytes: Data(value.utf8))
    }
}

private final class TerminalChunkRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var chunks: [SSHTerminalOutputChunk] = []

    func record(_ chunk: SSHTerminalOutputChunk) {
        lock.lock()
        chunks.append(chunk)
        lock.unlock()
    }

    func snapshot() -> [SSHTerminalOutputChunk] {
        lock.lock()
        defer { lock.unlock() }
        return chunks
    }
}

private final class TerminalCompletionRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var complete = false

    var isComplete: Bool {
        lock.lock()
        defer { lock.unlock() }
        return complete
    }

    func record(_ result: Result<SSHTerminalChannelTermination, Error>) {
        lock.lock()
        complete = true
        lock.unlock()
    }
}
