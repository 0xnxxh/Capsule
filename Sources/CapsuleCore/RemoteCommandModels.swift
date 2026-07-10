import Foundation

public enum RemoteCommandPolicy {
    public static let defaultTimeoutSeconds = 120
    public static let timeoutRange = 1...900
    public static let maximumCommandBytes = 16 * 1_024
}

public enum CommandRiskLevel: String, Codable, CaseIterable, Sendable {
    case low
    case medium
    case high
}

public enum RemoteCommandFailureCategory: String, Equatable, Sendable {
    case nonZeroExit
    case timeout
    case cancellation
    case transport
    case authentication
    case trust
    case outputLimit
    case encoding
    case missingExitStatus
    case credential
    case validation
    case persistence
}

public struct RemoteCommandConfirmation: Equatable, Sendable {
    public let previewConfirmed: Bool
    public let elevatedConfirmed: Bool

    public init(previewConfirmed: Bool, elevatedConfirmed: Bool) {
        self.previewConfirmed = previewConfirmed
        self.elevatedConfirmed = elevatedConfirmed
    }

    public static func validate(
        request: RemoteCommandExecutionRequest,
        confirmation: RemoteCommandConfirmation
    ) throws {
        guard confirmation.previewConfirmed,
              !request.requiresElevatedConfirmation
                || confirmation.elevatedConfirmed else {
            throw CapsuleError.remoteCommandConfirmationRequired
        }
    }
}

public enum RemoteCommandSource: Equatable, Sendable {
    case manual
    case snippet(UUID)
}

public enum RemoteCommandOutputStream: String, Equatable, Sendable {
    case standardOutput
    case standardError
    case combined

    var label: String {
        switch self {
        case .standardOutput: "standard output"
        case .standardError: "standard error"
        case .combined: "combined output"
        }
    }
}

public struct RemoteCommandOutputPolicy: Equatable, Sendable {
    public static let standard = RemoteCommandOutputPolicy(
        maximumStandardOutputBytes: 1 * 1_024 * 1_024,
        maximumStandardErrorBytes: 1 * 1_024 * 1_024,
        maximumCombinedOutputBytes: 2 * 1_024 * 1_024,
        validated: ()
    )

    public let maximumStandardOutputBytes: Int
    public let maximumStandardErrorBytes: Int
    public let maximumCombinedOutputBytes: Int

    public init(
        maximumStandardOutputBytes: Int,
        maximumStandardErrorBytes: Int,
        maximumCombinedOutputBytes: Int
    ) throws {
        let maximumStreamBytes = 8 * 1_024 * 1_024
        let maximumCombinedBytes = 16 * 1_024 * 1_024
        guard (1...maximumStreamBytes).contains(maximumStandardOutputBytes),
              (1...maximumStreamBytes).contains(maximumStandardErrorBytes),
              (1...maximumCombinedBytes).contains(maximumCombinedOutputBytes),
              maximumCombinedOutputBytes >= maximumStandardOutputBytes,
              maximumCombinedOutputBytes >= maximumStandardErrorBytes else {
            throw CapsuleError.invalidRemoteCommandOutputPolicy
        }
        self.maximumStandardOutputBytes = maximumStandardOutputBytes
        self.maximumStandardErrorBytes = maximumStandardErrorBytes
        self.maximumCombinedOutputBytes = maximumCombinedOutputBytes
    }

    private init(
        maximumStandardOutputBytes: Int,
        maximumStandardErrorBytes: Int,
        maximumCombinedOutputBytes: Int,
        validated: Void
    ) {
        self.maximumStandardOutputBytes = maximumStandardOutputBytes
        self.maximumStandardErrorBytes = maximumStandardErrorBytes
        self.maximumCombinedOutputBytes = maximumCombinedOutputBytes
    }
}

public struct RemoteCommandExecutionRequest: Equatable, Sendable {
    public let id: UUID
    public let host: Host
    public let command: String
    public let displayCommand: String
    public let timeoutSeconds: Int
    public let outputPolicy: RemoteCommandOutputPolicy
    public let riskLevel: CommandRiskLevel
    public let allowedEnvironments: Set<HostEnvironment>
    public let source: RemoteCommandSource
    public let operationSummary: String
    public let requiresElevatedConfirmation: Bool

    public init(
        id: UUID = UUID(),
        host: Host,
        command: String,
        displayCommand: String,
        timeoutSeconds: Int,
        outputPolicy: RemoteCommandOutputPolicy,
        riskLevel: CommandRiskLevel,
        allowedEnvironments: Set<HostEnvironment>,
        source: RemoteCommandSource,
        operationSummary: String,
        requiresElevatedConfirmation: Bool
    ) throws {
        try HostValidator.validateConnection(host)
        guard Self.isValidCommand(command),
              Self.isValidCommand(displayCommand) else {
            throw CapsuleError.invalidRemoteCommand
        }
        guard RemoteCommandPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw CapsuleError.invalidRemoteCommandTimeout
        }
        guard !allowedEnvironments.isEmpty,
              allowedEnvironments.contains(host.environment) else {
            throw CapsuleError.remoteCommandEnvironmentBlocked
        }
        self.id = id
        self.host = host
        self.command = command
        self.displayCommand = displayCommand
        self.timeoutSeconds = timeoutSeconds
        self.outputPolicy = outputPolicy
        self.riskLevel = riskLevel
        self.allowedEnvironments = allowedEnvironments
        self.source = source
        self.operationSummary = operationSummary
        self.requiresElevatedConfirmation = requiresElevatedConfirmation
    }

    private static func isValidCommand(_ command: String) -> Bool {
        let byteCount = command.utf8.count
        guard (1...RemoteCommandPolicy.maximumCommandBytes).contains(byteCount) else {
            return false
        }
        return command.unicodeScalars.allSatisfy { scalar in
            let value = scalar.value
            return value > 0x1F && value != 0x7F && !(0x80...0x9F).contains(value)
        }
    }
}

public struct RemoteCommandPreview: Equatable, Sendable {
    public let request: RemoteCommandExecutionRequest

    public init(request: RemoteCommandExecutionRequest) {
        self.request = request
    }
}

public struct RemoteCommandResult: Equatable, Sendable {
    public let requestID: UUID
    public let standardOutput: String
    public let standardError: String
    public let exitStatus: Int
    public let durationMilliseconds: Double

    public init(
        requestID: UUID,
        standardOutput: String,
        standardError: String,
        exitStatus: Int,
        durationMilliseconds: Double
    ) {
        self.requestID = requestID
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.exitStatus = exitStatus
        self.durationMilliseconds = durationMilliseconds
    }
}

public struct RemoteCommandActivity: Equatable, Sendable {
    public let activeOperations: Int
    public let transportChannels: Int
    public let sessionChannels: Int
    public let peakOperations: Int

    public init(
        activeOperations: Int,
        transportChannels: Int,
        sessionChannels: Int,
        peakOperations: Int
    ) {
        self.activeOperations = activeOperations
        self.transportChannels = transportChannels
        self.sessionChannels = sessionChannels
        self.peakOperations = peakOperations
    }
}

public enum RemoteCommandTerminalOutcome: Equatable, Sendable {
    case succeeded(RemoteCommandResult)
    case failed(CapsuleError)
}

public struct RemoteCommandExecutionOutcome: Equatable, Sendable {
    public let terminal: RemoteCommandTerminalOutcome
    public let auditPersistenceFailed: Bool

    public init(
        terminal: RemoteCommandTerminalOutcome,
        auditPersistenceFailed: Bool
    ) {
        self.terminal = terminal
        self.auditPersistenceFailed = auditPersistenceFailed
    }
}

struct RemoteCommandCapturedOutput: Equatable, Sendable {
    let standardOutput: String
    let standardError: String
    let exitStatus: Int
}
