import Foundation
import XCTest
@testable import CapsuleCore

actor PlanningExecutor: RemoteDockerExecuting {
    private let reads: SuccessfulRemoteDockerExecutor
    private let hostID: UUID
    private var containerID = "container1"
    private var containerState = "running"
    private var imageID = "sha256:image"
    private var mountSource = "volume-data"
    private var composeServices = ["web"]
    private var composeNetworks = ["default"]
    private var composeVolumes = ["data"]
    private var mutations: [RemoteDockerMutationRequest] = []

    init(hostID: UUID) {
        self.hostID = hostID
        reads = SuccessfulRemoteDockerExecutor(hostID: hostID)
    }

    func setMountSource(_ value: String) { mountSource = value }
    func setContainerID(_ value: String) { containerID = value }
    func setContainerState(_ value: String) { containerState = value }
    func setImageID(_ value: String) { imageID = value }
    func mutationCount() -> Int { mutations.count }
    func lastMutation() -> RemoteDockerMutationRequest? { mutations.last }

    func removeContainerMutationCapability() async {
        await reads.setFailure(
            .unsupportedOutput,
            operation: .capabilityProbe(.containerMutations)
        )
    }

    func setComposeResources(
        services: [String],
        networks: [String],
        volumes: [String]
    ) {
        composeServices = services
        composeNetworks = networks
        composeVolumes = volumes
    }

    func execute(
        request: RemoteDockerReadRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerReadResult {
        switch request.operation {
        case .containerInspect(let identity):
            return inspect(request, identity)
        case .composeConfig(let project):
            return config(request, project)
        default:
            let result = try await reads.execute(
                request: request,
                credential: credential,
                unsavedPassphrase: unsavedPassphrase,
                knownHost: knownHost
            )
            return replacingResources(result)
        }
    }

    func execute(
        request: RemoteDockerMutationRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerMutationRemoteResult {
        mutations.append(request)
        return RemoteDockerMutationRemoteResult(
            requestID: request.id,
            hostID: request.hostID,
            standardOutput: "",
            standardError: "",
            exitStatus: 0,
            durationMilliseconds: 1
        )
    }

    func cancel(requestID: UUID) async {}
    func cancelAll() async {}
    func activity() async -> RemoteDockerActivity { await reads.activity() }

    private func inspect(
        _ request: RemoteDockerReadRequest,
        _ identity: RemoteDockerContainerIdentity
    ) -> RemoteDockerReadResult {
        RemoteDockerReadResult(
            requestID: request.id,
            hostID: request.hostID,
            sampledAt: request.sampledAt,
            capabilityVersion: request.capabilityVersion,
            durationMilliseconds: 1,
            payload: .inspect(
                RemoteDockerInspect(
                    hostID: hostID,
                    sampledAt: request.sampledAt,
                    capabilityVersion: request.capabilityVersion,
                    id: containerID,
                    name: identity.name,
                    image: "nginx:latest",
                    imageID: imageID,
                    state: containerState,
                    running: containerState == "running",
                    networkMode: "demo_default",
                    labels: ["com.docker.compose.project": "demo"],
                    mounts: [
                        RemoteDockerMount(
                            type: "volume",
                            source: mountSource,
                            destination: "/data",
                            mode: "rw",
                            readWrite: true
                        )
                    ]
                )
            )
        )
    }

    private func config(
        _ request: RemoteDockerReadRequest,
        _ project: RemoteDockerComposeProjectIdentity
    ) -> RemoteDockerReadResult {
        RemoteDockerReadResult(
            requestID: request.id,
            hostID: request.hostID,
            sampledAt: request.sampledAt,
            capabilityVersion: request.capabilityVersion,
            durationMilliseconds: 1,
            payload: .composeConfig(
                RemoteDockerComposeConfigSummary(
                    hostID: hostID,
                    sampledAt: request.sampledAt,
                    capabilityVersion: request.capabilityVersion,
                    projectName: project.name,
                    services: composeServices,
                    networks: composeNetworks,
                    volumes: composeVolumes
                )
            )
        )
    }

    private func replacingResources(
        _ result: RemoteDockerReadResult
    ) -> RemoteDockerReadResult {
        let payload: RemoteDockerReadPayload
        switch result.payload {
        case .containers(let values):
            payload = .containers(values.map(replacingContainer))
        case .composeContainers(let values):
            payload = .composeContainers(values.map(replacingContainer))
        default:
            return result
        }
        return RemoteDockerReadResult(
            requestID: result.requestID,
            hostID: result.hostID,
            sampledAt: result.sampledAt,
            capabilityVersion: result.capabilityVersion,
            durationMilliseconds: result.durationMilliseconds,
            standardError: result.standardError,
            payload: payload
        )
    }

    private func replacingContainer(
        _ value: RemoteDockerContainer
    ) -> RemoteDockerContainer {
        RemoteDockerContainer(
            hostID: value.hostID,
            sampledAt: value.sampledAt,
            capabilityVersion: value.capabilityVersion,
            id: containerID,
            name: value.name,
            image: value.image,
            command: value.command,
            createdAt: value.createdAt,
            status: containerState == "running" ? "Up" : "Exited",
            state: containerState,
            ports: value.ports,
            composeProject: value.composeProject,
            composeService: value.composeService,
            composeWorkingDirectory: value.composeWorkingDirectory,
            composeConfigFiles: value.composeConfigFiles
        )
    }
}

struct PlanningFixture {
    let core: RemoteDockerCoordinatorFixture
    let host: CapsuleCore.Host
    let executor: PlanningExecutor
    let coordinator: RemoteDockerCoordinator
    let baseline: RemoteDockerSnapshot

    init() async throws {
        core = try await RemoteDockerCoordinatorFixture()
        host = core.host
        executor = PlanningExecutor(hostID: host.id)
        coordinator = RemoteDockerCoordinator(
            store: core.store,
            vault: core.vault,
            executor: executor
        )
        let refreshed = try await coordinator.refresh(
            request: RemoteDockerRefreshRequest(
                host: host,
                sampledAt: Date(timeIntervalSince1970: 700),
                timeoutSeconds: 30
            )
        )
        baseline = try XCTUnwrap(refreshed.state.lastSuccess)
    }

    func intent(
        _ action: RemoteDockerMutationAction
    ) throws -> RemoteDockerMutationIntent {
        try RemoteDockerMutationIntent(
            host: host,
            action: action,
            timeoutSeconds: 30
        )
    }
}
