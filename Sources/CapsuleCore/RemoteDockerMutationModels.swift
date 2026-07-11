import Foundation

public struct RemoteDockerImageIdentity: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let id: String
    public let reference: String

    public init(
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        id: String,
        reference: String
    ) {
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.id = id
        self.reference = reference
    }
}

public enum RemoteDockerMutationAction: Equatable, Sendable {
    case containerStart(RemoteDockerContainerIdentity)
    case containerStop(RemoteDockerContainerIdentity, timeoutSeconds: Int?)
    case containerRestart(RemoteDockerContainerIdentity, timeoutSeconds: Int?)
    case containerKill(RemoteDockerContainerIdentity, signal: String)
    case containerRemove(
        RemoteDockerContainerIdentity,
        force: Bool,
        removeVolumes: Bool
    )
    case containerExec(
        RemoteDockerContainerIdentity,
        executable: String,
        arguments: [String]
    )
    case imagePull(reference: String)
    case imageTag(RemoteDockerImageIdentity, target: String)
    case imageRemove(
        RemoteDockerImageIdentity,
        force: Bool,
        pruneChildren: Bool
    )
    case imagePrune(allUnused: Bool)
    case composePull(
        RemoteDockerComposeProjectIdentity,
        services: [String]
    )
    case composeUp(
        RemoteDockerComposeProjectIdentity,
        services: [String],
        forceRecreate: Bool,
        removeOrphans: Bool
    )
    case composeDown(
        RemoteDockerComposeProjectIdentity,
        removeVolumes: Bool,
        removeOrphans: Bool
    )
    case composeStart(
        RemoteDockerComposeProjectIdentity,
        services: [String]
    )
    case composeStop(
        RemoteDockerComposeProjectIdentity,
        services: [String],
        timeoutSeconds: Int?
    )
    case composeRestart(
        RemoteDockerComposeProjectIdentity,
        services: [String],
        timeoutSeconds: Int?
    )
    case composeLogs(
        RemoteDockerComposeProjectIdentity,
        services: [String],
        tail: Int
    )
}

public struct RemoteDockerMutationIntent: Equatable, Sendable {
    public let id: UUID
    public let host: Host
    public let action: RemoteDockerMutationAction
    public let timeoutSeconds: Int

    public init(
        id: UUID = UUID(),
        host: Host,
        action: RemoteDockerMutationAction,
        timeoutSeconds: Int
    ) throws {
        try HostValidator.validateConnection(host)
        guard RemoteCommandPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw RemoteDockerFailure.invalidRequest
        }
        guard action.hostID == nil || action.hostID == host.id else {
            throw RemoteDockerFailure.hostMismatch
        }
        self.id = id
        self.host = host
        self.action = action
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct RemoteDockerMutationRequest: Equatable, Sendable {
    public let id: UUID
    public let host: Host
    public var hostID: UUID { host.id }
    public let action: RemoteDockerMutationAction
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let baselineSampledAt: Date
    public let timeoutSeconds: Int
    public let outputPolicy: RemoteCommandOutputPolicy

    public init(
        id: UUID = UUID(),
        host: Host,
        action: RemoteDockerMutationAction,
        capabilityVersion: RemoteDockerCapabilityVersion,
        baselineSampledAt: Date,
        timeoutSeconds: Int
    ) throws {
        try HostValidator.validateConnection(host)
        guard RemoteCommandPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw RemoteDockerFailure.invalidRequest
        }
        try Self.validate(
            action,
            hostID: host.id,
            capabilityVersion: capabilityVersion,
            baselineSampledAt: baselineSampledAt
        )
        self.id = id
        self.host = host
        self.action = action
        self.capabilityVersion = capabilityVersion
        self.baselineSampledAt = baselineSampledAt
        self.timeoutSeconds = timeoutSeconds
        outputPolicy = try Self.outputPolicy(for: action)
    }

    private static func validate(
        _ action: RemoteDockerMutationAction,
        hostID: UUID,
        capabilityVersion: RemoteDockerCapabilityVersion,
        baselineSampledAt: Date
    ) throws {
        let required = requiredCapability(for: action)
        guard capabilityVersion.capabilities.contains(required) else {
            throw RemoteDockerFailure.unsupportedCapability(required)
        }
        switch action {
        case .containerStart(let identity):
            try validate(identity, hostID, capabilityVersion, baselineSampledAt)
        case .containerStop(let identity, let timeout),
             .containerRestart(let identity, let timeout):
            try validate(identity, hostID, capabilityVersion, baselineSampledAt)
            try validateActionTimeout(timeout)
        case .containerKill(let identity, let signal):
            try validate(identity, hostID, capabilityVersion, baselineSampledAt)
            guard validName(signal, maximumBytes: 64) else {
                throw RemoteDockerFailure.invalidRequest
            }
        case .containerRemove(let identity, _, _):
            try validate(identity, hostID, capabilityVersion, baselineSampledAt)
        case .containerExec(let identity, let executable, let arguments):
            try validate(identity, hostID, capabilityVersion, baselineSampledAt)
            guard validExecToken(executable),
                  !executable.hasPrefix("-"),
                  arguments.count <= 256,
                  arguments.allSatisfy(validExecToken) else {
                throw RemoteDockerFailure.invalidRequest
            }
        case .imagePull(let reference):
            guard validImageReference(reference) else {
                throw RemoteDockerFailure.invalidRequest
            }
        case .imageTag(let identity, let target):
            try validate(identity, hostID, capabilityVersion, baselineSampledAt)
            guard validImageReference(target) else {
                throw RemoteDockerFailure.invalidRequest
            }
        case .imageRemove(let identity, _, _):
            try validate(identity, hostID, capabilityVersion, baselineSampledAt)
        case .imagePrune:
            break
        case .composePull(let project, let services),
             .composeStart(let project, let services):
            try validate(project, hostID, capabilityVersion, baselineSampledAt)
            try validateServices(services)
        case .composeUp(let project, let services, _, _):
            try validate(project, hostID, capabilityVersion, baselineSampledAt)
            try validateServices(services)
        case .composeDown(let project, _, _):
            try validate(project, hostID, capabilityVersion, baselineSampledAt)
        case .composeStop(let project, let services, let timeout),
             .composeRestart(let project, let services, let timeout):
            try validate(project, hostID, capabilityVersion, baselineSampledAt)
            try validateServices(services)
            try validateActionTimeout(timeout)
        case .composeLogs(let project, let services, let tail):
            try validate(project, hostID, capabilityVersion, baselineSampledAt)
            try validateServices(services)
            guard (1...10_000).contains(tail) else {
                throw RemoteDockerFailure.invalidRequest
            }
        }
    }

    private static func validate(
        _ identity: RemoteDockerContainerIdentity,
        _ hostID: UUID,
        _ capabilityVersion: RemoteDockerCapabilityVersion,
        _ baselineSampledAt: Date
    ) throws {
        guard identity.hostID == hostID else {
            throw RemoteDockerFailure.hostMismatch
        }
        guard identity.sampledAt == baselineSampledAt,
              identity.capabilityVersion == capabilityVersion else {
            throw RemoteDockerFailure.requestStale
        }
        guard validIdentifier(identity.id, maximumBytes: 256) else {
            throw RemoteDockerFailure.invalidRequest
        }
    }

    private static func validate(
        _ identity: RemoteDockerImageIdentity,
        _ hostID: UUID,
        _ capabilityVersion: RemoteDockerCapabilityVersion,
        _ baselineSampledAt: Date
    ) throws {
        guard identity.hostID == hostID else {
            throw RemoteDockerFailure.hostMismatch
        }
        guard identity.sampledAt == baselineSampledAt,
              identity.capabilityVersion == capabilityVersion else {
            throw RemoteDockerFailure.requestStale
        }
        guard validIdentifier(identity.id, maximumBytes: 256),
              validImageReference(identity.reference) else {
            throw RemoteDockerFailure.invalidRequest
        }
    }

    private static func validate(
        _ identity: RemoteDockerComposeProjectIdentity,
        _ hostID: UUID,
        _ capabilityVersion: RemoteDockerCapabilityVersion,
        _ baselineSampledAt: Date
    ) throws {
        guard identity.hostID == hostID else {
            throw RemoteDockerFailure.hostMismatch
        }
        guard identity.sampledAt == baselineSampledAt,
              identity.capabilityVersion == capabilityVersion else {
            throw RemoteDockerFailure.requestStale
        }
        guard validName(identity.name, maximumBytes: 255),
              !identity.configFiles.isEmpty,
              identity.configFiles.allSatisfy({ validToken($0, maximumBytes: 4_096) }) else {
            throw RemoteDockerFailure.invalidRequest
        }
    }

    private static func validateServices(_ services: [String]) throws {
        guard services.count <= 256,
              Set(services).count == services.count,
              services.allSatisfy({ validName($0, maximumBytes: 255) }) else {
            throw RemoteDockerFailure.invalidRequest
        }
    }

    private static func validateActionTimeout(_ value: Int?) throws {
        guard value.map({ (0...600).contains($0) }) ?? true else {
            throw RemoteDockerFailure.invalidRequest
        }
    }

    private static func requiredCapability(
        for action: RemoteDockerMutationAction
    ) -> RemoteDockerCapability {
        switch action {
        case .containerStart, .containerStop, .containerRestart,
             .containerKill, .containerRemove:
            .containerMutations
        case .containerExec:
            .containerExec
        case .imagePull, .imageTag, .imageRemove:
            .imageMutations
        case .imagePrune:
            .imagePrune
        case .composePull, .composeUp, .composeDown, .composeStart,
             .composeStop, .composeRestart:
            .composeMutations
        case .composeLogs:
            .composeLogs
        }
    }

    private static func validIdentifier(
        _ value: String,
        maximumBytes: Int
    ) -> Bool {
        validToken(value, maximumBytes: maximumBytes) && !value.hasPrefix("-")
    }

    private static func validName(_ value: String, maximumBytes: Int) -> Bool {
        validIdentifier(value, maximumBytes: maximumBytes)
            && value.unicodeScalars.allSatisfy {
                CharacterSet.alphanumerics.contains($0)
                    || "._-".unicodeScalars.contains($0)
            }
    }

    private static func validImageReference(_ value: String) -> Bool {
        validIdentifier(value, maximumBytes: 4_096)
            && !value.unicodeScalars.contains(where: CharacterSet.whitespacesAndNewlines.contains)
    }

    private static func validExecToken(_ value: String) -> Bool {
        validToken(value, maximumBytes: 4_096)
    }

    private static func validToken(_ value: String, maximumBytes: Int) -> Bool {
        let bytes = value.utf8.count
        return (1...maximumBytes).contains(bytes)
            && value.unicodeScalars.allSatisfy { scalar in
                scalar.value >= 0x20
                    && scalar.value != 0x7F
                    && !(0x80...0x9F).contains(scalar.value)
            }
    }

    private static func outputPolicy(
        for action: RemoteDockerMutationAction
    ) throws -> RemoteCommandOutputPolicy {
        switch action {
        case .containerExec, .imagePull, .composePull, .composeUp, .composeLogs:
            try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 8 * 1_024 * 1_024,
                maximumStandardErrorBytes: 8 * 1_024 * 1_024,
                maximumCombinedOutputBytes: 16 * 1_024 * 1_024
            )
        default:
            try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 2 * 1_024 * 1_024,
                maximumStandardErrorBytes: 2 * 1_024 * 1_024,
                maximumCombinedOutputBytes: 4 * 1_024 * 1_024
            )
        }
    }
}

public struct RemoteDockerMutationRemoteResult: Equatable, Sendable {
    public let requestID: UUID
    public let hostID: UUID
    public let standardOutput: String
    public let standardError: String
    public let exitStatus: Int
    public let durationMilliseconds: Double

    public init(
        requestID: UUID,
        hostID: UUID,
        standardOutput: String,
        standardError: String,
        exitStatus: Int,
        durationMilliseconds: Double
    ) {
        self.requestID = requestID
        self.hostID = hostID
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.exitStatus = exitStatus
        self.durationMilliseconds = durationMilliseconds
    }
}

public enum RemoteDockerMutationDispatchState: Equatable, Sendable {
    case notDispatched
    case outcomeUnknown
}

public struct RemoteDockerMutationExecutionFailure: Error, Equatable, Sendable {
    public let failure: RemoteDockerFailure
    public let dispatchState: RemoteDockerMutationDispatchState

    public init(
        failure: RemoteDockerFailure,
        dispatchState: RemoteDockerMutationDispatchState
    ) {
        self.failure = failure
        self.dispatchState = dispatchState
    }
}

public enum RemoteDockerMutationVerification: Equatable, Sendable {
    case notDispatched(RemoteDockerFailure)
    case verified(RemoteDockerSnapshot)
    case executedUnconfirmed(RemoteDockerFailure)
    case outcomeUnknown(
        refresh: RemoteDockerSnapshot?,
        failure: RemoteDockerFailure
    )
}

public struct RemoteDockerMutationOutcome: Equatable, Sendable {
    public let requestID: UUID
    public let hostID: UUID
    public let remoteResult: RemoteDockerMutationRemoteResult?
    public let verification: RemoteDockerMutationVerification
    public let auditPersistenceFailed: Bool

    public init(
        requestID: UUID,
        hostID: UUID,
        remoteResult: RemoteDockerMutationRemoteResult?,
        verification: RemoteDockerMutationVerification,
        auditPersistenceFailed: Bool
    ) {
        self.requestID = requestID
        self.hostID = hostID
        self.remoteResult = remoteResult
        self.verification = verification
        self.auditPersistenceFailed = auditPersistenceFailed
    }
}

extension RemoteDockerMutationAction {
    var hostID: UUID? {
        switch self {
        case .containerStart(let identity),
             .containerStop(let identity, _),
             .containerRestart(let identity, _),
             .containerKill(let identity, _),
             .containerRemove(let identity, _, _),
             .containerExec(let identity, _, _):
            identity.hostID
        case .imageTag(let identity, _),
             .imageRemove(let identity, _, _):
            identity.hostID
        case .composePull(let project, _),
             .composeUp(let project, _, _, _),
             .composeDown(let project, _, _),
             .composeStart(let project, _),
             .composeStop(let project, _, _),
             .composeRestart(let project, _, _),
             .composeLogs(let project, _, _):
            project.hostID
        case .imagePull, .imagePrune:
            nil
        }
    }
}
