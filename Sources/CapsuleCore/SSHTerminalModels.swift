import Foundation

public struct TerminalSize: Equatable, Sendable {
    public static let standard = TerminalSize(columns: 80, rows: 24, validated: ())

    public let columns: Int
    public let rows: Int

    public init(columns: Int, rows: Int) throws {
        guard (2...500).contains(columns), (1...300).contains(rows) else {
            throw CapsuleError.invalidTerminalSize
        }
        self.columns = columns
        self.rows = rows
    }

    private init(columns: Int, rows: Int, validated: Void) {
        self.columns = columns
        self.rows = rows
    }
}

public struct TerminalKeepalivePolicy: Equatable, Sendable {
    public static let standard = TerminalKeepalivePolicy(
        tcpEnabled: true,
        idleSeconds: 30,
        intervalSeconds: 10,
        probeCount: 3,
        inactivityTimeoutSeconds: 300,
        validated: ()
    )

    public let tcpEnabled: Bool
    public let idleSeconds: Int
    public let intervalSeconds: Int
    public let probeCount: Int
    public let inactivityTimeoutSeconds: Int

    public init(
        tcpEnabled: Bool,
        idleSeconds: Int,
        intervalSeconds: Int,
        probeCount: Int,
        inactivityTimeoutSeconds: Int
    ) throws {
        guard tcpEnabled,
              (1...7_200).contains(idleSeconds),
              (1...600).contains(intervalSeconds),
              (1...20).contains(probeCount),
              (10...86_400).contains(inactivityTimeoutSeconds) else {
            throw CapsuleError.invalidTerminalKeepalivePolicy
        }
        self.tcpEnabled = tcpEnabled
        self.idleSeconds = idleSeconds
        self.intervalSeconds = intervalSeconds
        self.probeCount = probeCount
        self.inactivityTimeoutSeconds = inactivityTimeoutSeconds
    }

    private init(
        tcpEnabled: Bool,
        idleSeconds: Int,
        intervalSeconds: Int,
        probeCount: Int,
        inactivityTimeoutSeconds: Int,
        validated: Void
    ) {
        self.tcpEnabled = tcpEnabled
        self.idleSeconds = idleSeconds
        self.intervalSeconds = intervalSeconds
        self.probeCount = probeCount
        self.inactivityTimeoutSeconds = inactivityTimeoutSeconds
    }
}

public struct TerminalStreamPolicy: Equatable, Sendable {
    public static let standard = TerminalStreamPolicy(
        maximumInboundChunkBytes: 16 * 1_024,
        maximumPendingInboundBytes: 256 * 1_024,
        maximumOutboundChunkBytes: 16 * 1_024,
        maximumInputBytes: 64 * 1_024,
        maximumQueuedOutboundBytes: 256 * 1_024,
        validated: ()
    )

    public let maximumInboundChunkBytes: Int
    public let maximumPendingInboundBytes: Int
    public let maximumOutboundChunkBytes: Int
    public let maximumInputBytes: Int
    public let maximumQueuedOutboundBytes: Int

    public init(
        maximumInboundChunkBytes: Int,
        maximumPendingInboundBytes: Int,
        maximumOutboundChunkBytes: Int,
        maximumInputBytes: Int,
        maximumQueuedOutboundBytes: Int
    ) throws {
        let maximumChunkBytes = 64 * 1_024
        let maximumPendingBytes = 1 * 1_024 * 1_024
        let minimumPendingInboundBytes = max(
            maximumInboundChunkBytes,
            128 * 1_024
        )
        guard (1...maximumChunkBytes).contains(maximumInboundChunkBytes),
              (minimumPendingInboundBytes...maximumPendingBytes)
                .contains(maximumPendingInboundBytes),
              (1...maximumChunkBytes).contains(maximumOutboundChunkBytes),
              (1...maximumChunkBytes).contains(maximumInputBytes),
              maximumOutboundChunkBytes <= maximumInputBytes,
              (maximumInputBytes...maximumPendingBytes)
                .contains(maximumQueuedOutboundBytes),
              maximumOutboundChunkBytes <= maximumQueuedOutboundBytes else {
            throw CapsuleError.invalidTerminalStreamPolicy
        }
        self.maximumInboundChunkBytes = maximumInboundChunkBytes
        self.maximumPendingInboundBytes = maximumPendingInboundBytes
        self.maximumOutboundChunkBytes = maximumOutboundChunkBytes
        self.maximumInputBytes = maximumInputBytes
        self.maximumQueuedOutboundBytes = maximumQueuedOutboundBytes
    }

    private init(
        maximumInboundChunkBytes: Int,
        maximumPendingInboundBytes: Int,
        maximumOutboundChunkBytes: Int,
        maximumInputBytes: Int,
        maximumQueuedOutboundBytes: Int,
        validated: Void
    ) {
        self.maximumInboundChunkBytes = maximumInboundChunkBytes
        self.maximumPendingInboundBytes = maximumPendingInboundBytes
        self.maximumOutboundChunkBytes = maximumOutboundChunkBytes
        self.maximumInputBytes = maximumInputBytes
        self.maximumQueuedOutboundBytes = maximumQueuedOutboundBytes
    }
}

public enum TerminalEncoding: String, Equatable, Sendable {
    case utf8
}

public struct SSHTerminalSessionRequest: Equatable, Sendable {
    public let id: UUID
    public let host: Host
    public let credentialReferenceID: UUID
    public let terminalType: String
    public let initialSize: TerminalSize
    public let encoding: TerminalEncoding
    public let keepalivePolicy: TerminalKeepalivePolicy
    public let streamPolicy: TerminalStreamPolicy
    public let connectionTimeoutSeconds: Int
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        host: Host,
        terminalType: String = "xterm-256color",
        initialSize: TerminalSize = .standard,
        encoding: TerminalEncoding = .utf8,
        keepalivePolicy: TerminalKeepalivePolicy = .standard,
        streamPolicy: TerminalStreamPolicy = .standard,
        connectionTimeoutSeconds: Int = 30,
        createdAt: Date = Date()
    ) throws {
        try HostValidator.validateConnection(host)
        guard Self.isValidTerminalType(terminalType) else {
            throw CapsuleError.invalidTerminalType
        }
        guard (1...60).contains(connectionTimeoutSeconds) else {
            throw CapsuleError.invalidTerminalConnectionTimeout
        }
        self.id = id
        self.host = host
        credentialReferenceID = host.credentialReferenceID
        self.terminalType = terminalType
        self.initialSize = initialSize
        self.encoding = encoding
        self.keepalivePolicy = keepalivePolicy
        self.streamPolicy = streamPolicy
        self.connectionTimeoutSeconds = connectionTimeoutSeconds
        self.createdAt = createdAt
    }

    private static func isValidTerminalType(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        return (1...64).contains(bytes.count)
            && bytes.allSatisfy { (0x21...0x7E).contains($0) }
    }
}

public enum SSHTerminalFailure: String, Equatable, Sendable {
    case validation
    case trust
    case credential
    case authentication
    case transport
    case ptyAllocation = "pty_allocation"
    case shellStartup = "shell_startup"
    case networkDisconnected = "network_disconnected"
    case keepalive
    case resize
    case encoding
    case emulation
    case streamBackpressure = "stream_backpressure"
    case cleanup
    case persistence
}

public enum SSHTerminalTerminationReason: Equatable, Sendable {
    case localClose
    case localCancel
    case remoteExit
    case networkDisconnect
    case keepaliveFailure
    case failed(SSHTerminalFailure)
}

public struct SSHTerminalResult: Equatable, Sendable {
    public let requestID: UUID
    public let exitStatus: Int?
    public let terminationReason: SSHTerminalTerminationReason
    public let durationMilliseconds: Double

    public init(
        requestID: UUID,
        exitStatus: Int?,
        terminationReason: SSHTerminalTerminationReason,
        durationMilliseconds: Double
    ) {
        self.requestID = requestID
        self.exitStatus = exitStatus
        self.terminationReason = terminationReason
        self.durationMilliseconds = durationMilliseconds
    }
}

public struct SSHTerminalFailureResult: Equatable, Sendable {
    public let requestID: UUID
    public let failure: SSHTerminalFailure
    public let error: CapsuleError
    public let exitStatus: Int?
    public let terminationReason: SSHTerminalTerminationReason
    public let durationMilliseconds: Double

    public init(
        requestID: UUID,
        failure: SSHTerminalFailure,
        error: CapsuleError,
        exitStatus: Int?,
        terminationReason: SSHTerminalTerminationReason,
        durationMilliseconds: Double
    ) {
        self.requestID = requestID
        self.failure = failure
        self.error = error
        self.exitStatus = exitStatus
        self.terminationReason = terminationReason
        self.durationMilliseconds = durationMilliseconds
    }
}

public enum SSHTerminalOutcome: Equatable, Sendable {
    case completed(SSHTerminalResult)
    case failed(SSHTerminalFailureResult)
}

public struct SSHTerminalOutputChunk: Equatable, Sendable {
    public let token: UInt64
    public let bytes: Data

    public init(token: UInt64, bytes: Data) {
        self.token = token
        self.bytes = bytes
    }
}

public enum SSHTerminalEvent: Equatable, Sendable {
    case state(SSHTerminalState)
    case output(SSHTerminalOutputChunk)
    case terminated(SSHTerminalOutcome)
}

public struct SSHTerminalActivity: Equatable, Sendable {
    public let activeOperations: Int
    public let transportChannels: Int
    public let sessionChannels: Int
    public let pendingReads: Int
    public let pendingWrites: Int
    public let peakOperations: Int

    public init(
        activeOperations: Int,
        transportChannels: Int,
        sessionChannels: Int,
        pendingReads: Int,
        pendingWrites: Int,
        peakOperations: Int
    ) {
        self.activeOperations = activeOperations
        self.transportChannels = transportChannels
        self.sessionChannels = sessionChannels
        self.pendingReads = pendingReads
        self.pendingWrites = pendingWrites
        self.peakOperations = peakOperations
    }
}
