import Foundation
import XCTest
@testable import CapsuleCore

final class SSHTerminalRequestTests: XCTestCase {
    func testRequestKeepsExactImmutableConnectionAndTerminalPolicy() throws {
        let id = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        let host = makeHost()
        let size = try TerminalSize(columns: 132, rows: 43)
        let keepalive = try TerminalKeepalivePolicy(
            tcpEnabled: true,
            idleSeconds: 30,
            intervalSeconds: 10,
            probeCount: 3,
            inactivityTimeoutSeconds: 300
        )
        let stream = try TerminalStreamPolicy(
            maximumInboundChunkBytes: 16 * 1_024,
            maximumPendingInboundBytes: 256 * 1_024,
            maximumOutboundChunkBytes: 16 * 1_024,
            maximumInputBytes: 64 * 1_024,
            maximumQueuedOutboundBytes: 256 * 1_024
        )

        let request = try SSHTerminalSessionRequest(
            id: id,
            host: host,
            terminalType: "xterm-256color",
            initialSize: size,
            encoding: .utf8,
            keepalivePolicy: keepalive,
            streamPolicy: stream,
            connectionTimeoutSeconds: 30,
            createdAt: createdAt
        )

        XCTAssertEqual(request.id, id)
        XCTAssertEqual(request.host, host)
        XCTAssertEqual(request.credentialReferenceID, host.credentialReferenceID)
        XCTAssertEqual(request.terminalType, "xterm-256color")
        XCTAssertEqual(request.initialSize, size)
        XCTAssertEqual(request.encoding, .utf8)
        XCTAssertEqual(request.keepalivePolicy, keepalive)
        XCTAssertEqual(request.streamPolicy, stream)
        XCTAssertEqual(request.connectionTimeoutSeconds, 30)
        XCTAssertEqual(request.createdAt, createdAt)
    }

    func testReconnectRequestGetsANewIdentity() throws {
        let host = makeHost()

        let first = try SSHTerminalSessionRequest(host: host)
        let second = try SSHTerminalSessionRequest(host: host)

        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(first.host, second.host)
        XCTAssertEqual(first.keepalivePolicy, .standard)
        XCTAssertEqual(first.streamPolicy, .standard)
    }

    func testTerminalSizeUsesStrictCharacterBounds() {
        XCTAssertNoThrow(try TerminalSize(columns: 2, rows: 1))
        XCTAssertNoThrow(try TerminalSize(columns: 500, rows: 300))

        for (columns, rows) in [(1, 24), (501, 24), (80, 0), (80, 301)] {
            XCTAssertThrowsError(
                try TerminalSize(columns: columns, rows: rows)
            ) { error in
                XCTAssertEqual(error as? CapsuleError, .invalidTerminalSize)
            }
        }
    }

    func testKeepalivePolicyRejectsUnsafeOrUnboundedValues() {
        let invalidValues = [
            (0, 10, 3, 300),
            (7_201, 10, 3, 300),
            (30, 0, 3, 300),
            (30, 601, 3, 300),
            (30, 10, 0, 300),
            (30, 10, 21, 300),
            (30, 10, 3, 9),
            (30, 10, 3, 86_401)
        ]

        for value in invalidValues {
            XCTAssertThrowsError(
                try TerminalKeepalivePolicy(
                    tcpEnabled: true,
                    idleSeconds: value.0,
                    intervalSeconds: value.1,
                    probeCount: value.2,
                    inactivityTimeoutSeconds: value.3
                )
            ) { error in
                XCTAssertEqual(
                    error as? CapsuleError,
                    .invalidTerminalKeepalivePolicy
                )
            }
        }

        XCTAssertThrowsError(
            try TerminalKeepalivePolicy(
                tcpEnabled: false,
                idleSeconds: 30,
                intervalSeconds: 10,
                probeCount: 3,
                inactivityTimeoutSeconds: 300
            )
        ) { error in
            XCTAssertEqual(
                error as? CapsuleError,
                .invalidTerminalKeepalivePolicy
            )
        }
    }

    func testStreamPolicyRejectsInvalidChunkAndQueueBudgets() {
        let invalidValues = [
            (0, 256 * 1_024, 16 * 1_024, 64 * 1_024, 256 * 1_024),
            (16 * 1_024, 128 * 1_024 - 1, 16 * 1_024, 64 * 1_024, 256 * 1_024),
            (16 * 1_024, 8 * 1_024, 16 * 1_024, 64 * 1_024, 256 * 1_024),
            (16 * 1_024, 256 * 1_024, 0, 64 * 1_024, 256 * 1_024),
            (16 * 1_024, 256 * 1_024, 16 * 1_024, 0, 256 * 1_024),
            (16 * 1_024, 256 * 1_024, 16 * 1_024, 64 * 1_024 + 1, 256 * 1_024),
            (16 * 1_024, 256 * 1_024, 16 * 1_024, 64 * 1_024, 8 * 1_024)
        ]

        for value in invalidValues {
            XCTAssertThrowsError(
                try TerminalStreamPolicy(
                    maximumInboundChunkBytes: value.0,
                    maximumPendingInboundBytes: value.1,
                    maximumOutboundChunkBytes: value.2,
                    maximumInputBytes: value.3,
                    maximumQueuedOutboundBytes: value.4
                )
            ) { error in
                XCTAssertEqual(
                    error as? CapsuleError,
                    .invalidTerminalStreamPolicy
                )
            }
        }
    }

    func testRequestRejectsInvalidTerminalTypeAndConnectionTimeout() throws {
        for terminalType in ["", "xterm\n", String(repeating: "x", count: 65)] {
            XCTAssertThrowsError(
                try SSHTerminalSessionRequest(
                    host: makeHost(),
                    terminalType: terminalType
                )
            ) { error in
                XCTAssertEqual(error as? CapsuleError, .invalidTerminalType)
            }
        }

        for timeout in [0, 61] {
            XCTAssertThrowsError(
                try SSHTerminalSessionRequest(
                    host: makeHost(),
                    connectionTimeoutSeconds: timeout
                )
            ) { error in
                XCTAssertEqual(
                    error as? CapsuleError,
                    .invalidTerminalConnectionTimeout
                )
            }
        }
    }

    func testResultKeepsExitStatusSeparateFromTerminationReason() {
        let requestID = UUID()
        let result = SSHTerminalResult(
            requestID: requestID,
            exitStatus: 7,
            terminationReason: .remoteExit,
            durationMilliseconds: 42
        )

        XCTAssertEqual(result.requestID, requestID)
        XCTAssertEqual(result.exitStatus, 7)
        XCTAssertEqual(result.terminationReason, .remoteExit)
        XCTAssertEqual(result.durationMilliseconds, 42)
    }

    func testSSHReceiveWindowUsesNIOSSHValidatedBound() throws {
        let smallChunks = try TerminalStreamPolicy(
            maximumInboundChunkBytes: 16 * 1_024,
            maximumPendingInboundBytes: 256 * 1_024,
            maximumOutboundChunkBytes: 16 * 1_024,
            maximumInputBytes: 64 * 1_024,
            maximumQueuedOutboundBytes: 256 * 1_024
        )
        let largeChunks = try TerminalStreamPolicy(
            maximumInboundChunkBytes: 64 * 1_024,
            maximumPendingInboundBytes: 256 * 1_024,
            maximumOutboundChunkBytes: 16 * 1_024,
            maximumInputBytes: 64 * 1_024,
            maximumQueuedOutboundBytes: 256 * 1_024
        )

        XCTAssertEqual(
            SSHConnectionRuntime.maximumPacketSize(for: smallChunks),
            128 * 1_024
        )
        XCTAssertEqual(
            SSHConnectionRuntime.maximumPacketSize(for: largeChunks),
            128 * 1_024
        )
    }

    private func makeHost() -> CapsuleCore.Host {
        CapsuleCore.Host(
            name: "Terminal Host",
            hostname: "127.0.0.1",
            port: 22,
            username: "capsule",
            credentialReferenceID: UUID(),
            environment: .development
        )
    }
}
