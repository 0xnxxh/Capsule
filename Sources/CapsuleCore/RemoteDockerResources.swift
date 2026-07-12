import Foundation

public struct RemoteDockerCommand: Equatable, Sendable {
    public let requestID: UUID
    public let hostID: UUID
    public let command: String
    public let outputPolicy: RemoteCommandOutputPolicy
}

public struct RemoteDockerClientInfo: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let version: RemoteDockerSemanticVersion
    public let apiVersion: String?
}

public typealias RemoteDockerEngineInfo = RemoteDockerClientInfo
public typealias RemoteDockerComposeInfo = RemoteDockerClientInfo

public struct RemoteDockerImage: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let id: String
    public let repository: String
    public let tag: String
    public let digest: String
    public let createdAt: String
    public let size: String

    public var identity: RemoteDockerImageIdentity {
        RemoteDockerImageIdentity(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: capabilityVersion,
            id: id,
            reference: repository == "<none>" || tag == "<none>"
                ? id
                : "\(repository):\(tag)"
        )
    }
}

public struct RemoteDockerContainer: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let id: String
    public let name: String
    public let image: String
    public let command: String
    public let createdAt: String
    public let status: String
    public let state: String
    public let ports: String
    public let composeProject: String?
    public let composeService: String?
    public let composeWorkingDirectory: String?
    public let composeConfigFiles: [String]

    public var identity: RemoteDockerContainerIdentity {
        RemoteDockerContainerIdentity(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: capabilityVersion,
            id: id,
            name: name
        )
    }
}

public struct RemoteDockerStats: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let containerID: String
    public let name: String
    public let cpuPercent: Double?
    public let memoryUsage: String
    public let memoryPercent: Double?
    public let networkIO: String
    public let blockIO: String
    public let pids: Int?
}

public struct RemoteDockerComposeProject: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let name: String
    public let status: String
    public let configFiles: [String]

    public var identity: RemoteDockerComposeProjectIdentity {
        RemoteDockerComposeProjectIdentity(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: capabilityVersion,
            name: name,
            configFiles: configFiles
        )
    }
}

public struct RemoteDockerComposeService: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let projectName: String
    public let name: String
    public let containerIDs: [String]

    public init(
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        projectName: String,
        name: String,
        containerIDs: [String]
    ) {
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.projectName = projectName
        self.name = name
        self.containerIDs = containerIDs
    }
}

public struct RemoteDockerMount: Equatable, Sendable {
    public let type: String
    public let source: String
    public let destination: String
    public let mode: String
    public let readWrite: Bool
}

public struct RemoteDockerInspect: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let id: String
    public let name: String
    public let image: String
    public let imageID: String
    public let state: String
    public let running: Bool
    public let networkMode: String
    public let labels: [String: String]
    public let mounts: [RemoteDockerMount]

    public init(
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        id: String,
        name: String,
        image: String,
        imageID: String = "",
        state: String,
        running: Bool,
        networkMode: String,
        labels: [String: String],
        mounts: [RemoteDockerMount]
    ) {
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.id = id
        self.name = name
        self.image = image
        self.imageID = imageID
        self.state = state
        self.running = running
        self.networkMode = networkMode
        self.labels = labels
        self.mounts = mounts
    }
}

public struct RemoteDockerPortBinding: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let containerID: String
    public let containerPort: Int
    public let protocolName: String
    public let hostIP: String?
    public let hostPort: Int?
}

public struct RemoteDockerComposeConfigSummary: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let projectName: String
    public let services: [String]
    public let networks: [String]
    public let volumes: [String]
}

public struct RemoteDockerLogs: Equatable, Sendable {
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let containerID: String
    public let standardOutput: String
    public let standardError: String
}

public enum RemoteDockerReadPayload: Equatable, Sendable {
    case dockerClient(RemoteDockerClientInfo)
    case dockerEngine(RemoteDockerEngineInfo)
    case compose(RemoteDockerComposeInfo)
    case capability(RemoteDockerCapability)
    case images([RemoteDockerImage])
    case containers([RemoteDockerContainer])
    case stats([RemoteDockerStats])
    case logs(RemoteDockerLogs)
    case inspect(RemoteDockerInspect)
    case ports([RemoteDockerPortBinding])
    case composeProjects([RemoteDockerComposeProject])
    case composeContainers([RemoteDockerContainer])
    case composeConfig(RemoteDockerComposeConfigSummary)
}

public struct RemoteDockerReadResult: Equatable, Sendable {
    public let requestID: UUID
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let durationMilliseconds: Double
    public let standardError: String
    public let payload: RemoteDockerReadPayload

    public init(
        requestID: UUID,
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        durationMilliseconds: Double,
        standardError: String = "",
        payload: RemoteDockerReadPayload
    ) {
        self.requestID = requestID
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.durationMilliseconds = durationMilliseconds
        self.standardError = standardError
        self.payload = payload
    }
}

public enum RemoteDockerReadTerminalOutcome: Equatable, Sendable {
    case succeeded(RemoteDockerReadResult)
    case failed(RemoteDockerFailure)
}

public struct RemoteDockerReadOutcome: Equatable, Sendable {
    public let requestID: UUID
    public let hostID: UUID
    public let sampledAt: Date
    public let capabilityVersion: RemoteDockerCapabilityVersion
    public let terminal: RemoteDockerReadTerminalOutcome
    public let auditPersistenceFailed: Bool

    public init(
        requestID: UUID,
        hostID: UUID,
        sampledAt: Date,
        capabilityVersion: RemoteDockerCapabilityVersion,
        terminal: RemoteDockerReadTerminalOutcome,
        auditPersistenceFailed: Bool
    ) {
        self.requestID = requestID
        self.hostID = hostID
        self.sampledAt = sampledAt
        self.capabilityVersion = capabilityVersion
        self.terminal = terminal
        self.auditPersistenceFailed = auditPersistenceFailed
    }
}

public struct RemoteDockerActivity: Equatable, Sendable {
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
