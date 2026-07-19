import Foundation

public enum LocalProcessPolicy {
    public static let timeoutRange = 0.05...900.0
    public static let maximumArgumentBytes = 16 * 1_024
    public static let maximumEnvironmentValueBytes = 4 * 1_024
}

public enum LocalProcessOutputStream: String, Equatable, Sendable {
    case standardOutput
    case standardError
    case combined
}

public enum LocalProcessFailure: Error, Equatable, Sendable {
    case invalidRequest
    case forbiddenExecutable
    case invalidEnvironment
    case invalidOutputPolicy
    case launchFailed
    case timedOut
    case cancelled
    case outputLimitExceeded(LocalProcessOutputStream)
    case invalidEncoding(LocalProcessOutputStream)
    case ioFailure
}

public struct LocalProcessEnvironment: Equatable, Sendable {
    private static let allowedKeys: Set<String> = [
        "HOME", "LANG", "LC_ALL", "LC_CTYPE", "LOGNAME", "TMPDIR", "USER"
    ]

    public let values: [String: String]

    public static let empty = LocalProcessEnvironment(values: [:], validated: ())

    public init(values: [String: String] = [:]) throws {
        guard values.count <= Self.allowedKeys.count else {
            throw LocalProcessFailure.invalidEnvironment
        }
        for (key, value) in values {
            guard Self.allowedKeys.contains(key),
                  value.utf8.count <= LocalProcessPolicy.maximumEnvironmentValueBytes,
                  Self.isSafe(value) else {
                throw LocalProcessFailure.invalidEnvironment
            }
        }
        self.values = values
    }

    public static func system(
        from source: [String: String] = ProcessInfo.processInfo.environment
    ) -> Self {
        let values = Self.allowedKeys.reduce(into: [String: String]()) { result, key in
            if let value = source[key] {
                result[key] = value
            }
        }
        return (try? Self(values: values)) ?? .empty
    }

    private init(values: [String: String], validated: Void) {
        self.values = values
    }

    private static func isSafe(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { scalar in
            scalar.value != 0 && scalar.value != 0x0A && scalar.value != 0x0D
        }
    }
}

public struct LocalProcessOutputPolicy: Equatable, Sendable {
    public static let standard = LocalProcessOutputPolicy(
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
            throw LocalProcessFailure.invalidOutputPolicy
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

public struct LocalProcessRequest: Equatable, Sendable {
    private static let forbiddenExecutableNames: Set<String> = [
        "bash", "csh", "dash", "env", "fish", "installer", "ksh", "osascript",
        "sh", "sudo", "tcsh", "zsh"
    ]
    public let id: UUID
    public let executableURL: URL
    public let arguments: [String]
    public let environment: LocalProcessEnvironment
    public let timeoutSeconds: Double
    public let outputPolicy: LocalProcessOutputPolicy

    public init(
        id: UUID = UUID(),
        executableURL: URL,
        arguments: [String],
        environment: LocalProcessEnvironment? = nil,
        timeoutSeconds: Double,
        outputPolicy: LocalProcessOutputPolicy = .standard
    ) throws {
        let resolvedEnvironment = try environment ?? LocalProcessEnvironment()
        let resolvedExecutableURL = executableURL.resolvingSymlinksInPath()
        guard !Self.forbiddenExecutableNames.contains(executableURL.lastPathComponent),
              !Self.forbiddenExecutableNames.contains(
                resolvedExecutableURL.lastPathComponent
              ) else {
            throw LocalProcessFailure.forbiddenExecutable
        }
        guard executableURL.isFileURL,
              executableURL.path.hasPrefix("/"),
              Self.isSafe(executableURL.path),
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds),
              arguments.count <= 256,
              arguments.allSatisfy(Self.isValidArgument),
              arguments.reduce(0, { $0 + $1.utf8.count })
                <= LocalProcessPolicy.maximumArgumentBytes else {
            throw LocalProcessFailure.invalidRequest
        }
        self.id = id
        self.executableURL = executableURL.standardizedFileURL
        self.arguments = arguments
        self.environment = resolvedEnvironment
        self.timeoutSeconds = timeoutSeconds
        self.outputPolicy = outputPolicy
    }

    private static func isValidArgument(_ value: String) -> Bool {
        value.utf8.count <= LocalProcessPolicy.maximumArgumentBytes && isSafe(value)
    }

    private static func isSafe(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { scalar in
            let code = scalar.value
            return code != 0 && code != 0x0A && code != 0x0D
        }
    }
}

public enum LocalProcessTerminationReason: String, Equatable, Sendable {
    case exit
    case signal
}

public struct LocalProcessResult: Equatable, Sendable {
    public let requestID: UUID
    public let executableURL: URL
    public let arguments: [String]
    public let standardOutput: String
    public let standardError: String
    public let terminationReason: LocalProcessTerminationReason
    public let terminationStatus: Int32
    public let durationMilliseconds: Double

    public init(
        requestID: UUID,
        executableURL: URL,
        arguments: [String],
        standardOutput: String,
        standardError: String,
        terminationReason: LocalProcessTerminationReason,
        terminationStatus: Int32,
        durationMilliseconds: Double
    ) {
        self.requestID = requestID
        self.executableURL = executableURL
        self.arguments = arguments
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.terminationReason = terminationReason
        self.terminationStatus = terminationStatus
        self.durationMilliseconds = durationMilliseconds
    }
}

public struct LocalProcessActivity: Equatable, Sendable {
    public let activeOperations: Int
    public let peakOperations: Int

    public init(activeOperations: Int, peakOperations: Int) {
        self.activeOperations = activeOperations
        self.peakOperations = peakOperations
    }
}

public protocol LocalProcessRunning: Sendable {
    func execute(_ request: LocalProcessRequest) async throws -> LocalProcessResult
    func cancel(requestID: UUID) async
    func cancelAll() async
}
