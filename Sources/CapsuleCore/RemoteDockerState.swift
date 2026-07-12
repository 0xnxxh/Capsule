import Foundation

public struct RemoteDockerSnapshot: Equatable, Sendable {
    public enum ComposeAvailability: Equatable, Sendable {
        case available(RemoteDockerSemanticVersion)
        case unavailable(RemoteDockerFailure)
    }

    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let images: [RemoteDockerImage]
    public let containers: [RemoteDockerContainer]
    public let stats: [RemoteDockerStats]
    public let composeProjects: [RemoteDockerComposeProject]
    public let composeServices: [RemoteDockerComposeService]
    public let composeContainers: [RemoteDockerContainer]
    public let composeAvailability: ComposeAvailability

    public init(
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        images: [RemoteDockerImage],
        containers: [RemoteDockerContainer],
        stats: [RemoteDockerStats],
        composeProjects: [RemoteDockerComposeProject],
        composeServices: [RemoteDockerComposeService],
        composeContainers: [RemoteDockerContainer],
        composeAvailability: ComposeAvailability
    ) {
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.images = images
        self.containers = containers
        self.stats = stats
        self.composeProjects = composeProjects
        self.composeServices = composeServices
        self.composeContainers = composeContainers
        self.composeAvailability = composeAvailability
    }

    public static func empty(
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion
    ) -> Self {
        Self(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: capabilityVersion,
            images: [],
            containers: [],
            stats: [],
            composeProjects: [],
            composeServices: [],
            composeContainers: [],
            composeAvailability: .unavailable(.composeUnavailable)
        )
    }
}

public struct RemoteDockerRefreshOutcome: Equatable, Sendable {
    public let requestID: UUID
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let state: RemoteDockerRuntimeState
    public let terminalFailure: RemoteDockerFailure?
    public let auditPersistenceFailed: Bool

    public init(
        requestID: UUID,
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        state: RemoteDockerRuntimeState,
        terminalFailure: RemoteDockerFailure? = nil,
        auditPersistenceFailed: Bool
    ) {
        self.requestID = requestID
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.state = state
        self.terminalFailure = terminalFailure
        self.auditPersistenceFailed = auditPersistenceFailed
    }
}

public enum RemoteDockerRuntimeState: Equatable, Sendable {
    case neverRefreshed
    case success(RemoteDockerSnapshot, lastAttemptedAt: Date)
    case failure(
        lastSuccess: RemoteDockerSnapshot?,
        attemptedAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        failure: RemoteDockerFailure
    )

    public static func reducing(
        _ state: Self,
        event: RemoteDockerRuntimeEvent
    ) -> Self {
        switch event {
        case .succeeded(let snapshot, let attemptedAt):
            .success(snapshot, lastAttemptedAt: attemptedAt)
        case .failed(let failure, let attemptedAt):
            .failure(
                lastSuccess: state.lastSuccess,
                attemptedAt: attemptedAt,
                capabilityVersion: state.capabilityVersion,
                failure: failure
            )
        case .cancelled:
            state
        }
    }

    public var lastSuccess: RemoteDockerSnapshot? {
        switch self {
        case .neverRefreshed:
            nil
        case .success(let snapshot, _):
            snapshot
        case .failure(let snapshot, _, _, _):
            snapshot
        }
    }

    public var capabilityVersion: RemoteDockerCapabilityVersion {
        switch self {
        case .neverRefreshed:
            .undetected
        case .success(let snapshot, _):
            snapshot.capabilityVersion
        case .failure(_, _, let capabilityVersion, _):
            capabilityVersion
        }
    }
}

public enum RemoteDockerRuntimeEvent: Equatable, Sendable {
    case succeeded(RemoteDockerSnapshot, attemptedAt: Date)
    case failed(RemoteDockerFailure, attemptedAt: Date)
    case cancelled
}

public struct RemoteDockerSnapshotFreshness: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case neverRefreshed
        case fresh
        case stale
        case lastKnown
        case unavailable
    }

    public let state: State
    public let sampledAt: Date?
    public let lastAttemptedAt: Date?
    public let failure: RemoteDockerFailure?

    public init(
        state runtime: RemoteDockerRuntimeState,
        now: Date = Date(),
        staleInterval: TimeInterval = HostRefreshPolicy.staleInterval
    ) {
        switch runtime {
        case .neverRefreshed:
            state = .neverRefreshed
            sampledAt = nil
            lastAttemptedAt = nil
            failure = nil
        case .success(let snapshot, let attemptedAt):
            sampledAt = snapshot.sampledAt
            lastAttemptedAt = attemptedAt
            failure = nil
            let age = now.timeIntervalSince(snapshot.sampledAt)
            state = (0...staleInterval).contains(age) ? .fresh : .stale
        case .failure(
            let snapshot,
            let attemptedAt,
            _,
            let failureValue
        ):
            sampledAt = snapshot?.sampledAt
            lastAttemptedAt = attemptedAt
            failure = failureValue
            state = snapshot == nil ? .unavailable : .lastKnown
        }
    }
}
