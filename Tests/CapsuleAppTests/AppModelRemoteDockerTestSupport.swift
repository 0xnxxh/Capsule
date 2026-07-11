import CapsuleCore
import Foundation
@testable import CapsuleApp

actor AppModelRemoteDockerExecutor: RemoteDockerExecuting {
    private var requests: [RemoteDockerReadRequest] = []
    private var mutationRequests: [RemoteDockerMutationRequest] = []
    private var capturedPassphrases: [Data?] = []
    private var nextFailure: RemoteDockerFailure?
    private var nextMutationFailure: RemoteDockerMutationExecutionFailure?
    private var containerState = "running"
    private var shouldBlock = false
    private var blockedContinuation: CheckedContinuation<Void, Never>?
    private var cancellationRequested = false
    private var activeOperations = 0
    private var peakOperations = 0

    func execute(
        request: RemoteDockerReadRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerReadResult {
        requests.append(request)
        capturedPassphrases.append(unsavedPassphrase)
        activeOperations += 1
        peakOperations = max(peakOperations, activeOperations)
        defer { activeOperations -= 1 }
        if shouldBlock {
            shouldBlock = false
            await withCheckedContinuation { blockedContinuation = $0 }
        }
        if let failure = nextFailure {
            nextFailure = nil
            throw failure
        }
        return try result(for: request)
    }

    func cancel(requestID: UUID) {
        cancellationRequested = true
    }

    func cancelAll() {
        cancellationRequested = true
    }

    func execute(
        request: RemoteDockerMutationRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerMutationRemoteResult {
        mutationRequests.append(request)
        capturedPassphrases.append(unsavedPassphrase)
        if let failure = nextMutationFailure {
            nextMutationFailure = nil
            throw failure
        }
        if let failure = nextFailure {
            nextFailure = nil
            throw failure
        }
        switch request.action {
        case .containerStart, .containerRestart:
            containerState = "running"
        case .containerStop, .containerKill:
            containerState = "exited"
        case .containerRemove:
            containerState = "removed"
        default:
            break
        }
        return RemoteDockerMutationRemoteResult(
            requestID: request.id,
            hostID: request.hostID,
            standardOutput: "fixture mutation output",
            standardError: "",
            exitStatus: 0,
            durationMilliseconds: 1
        )
    }

    func activity() -> RemoteDockerActivity {
        RemoteDockerActivity(
            activeOperations: activeOperations,
            transportChannels: activeOperations,
            sessionChannels: activeOperations,
            peakOperations: peakOperations
        )
    }

    func blockNextExecution() { shouldBlock = true }
    func failNext(_ failure: RemoteDockerFailure) { nextFailure = failure }
    func failNextMutation(_ failure: RemoteDockerMutationExecutionFailure) {
        nextMutationFailure = failure
    }

    func releaseBlockedExecution() {
        blockedContinuation?.resume()
        blockedContinuation = nil
    }

    func waitForExecutionCount(_ count: Int) async {
        while requests.count < count { await Task.yield() }
    }

    func waitForCancellation() async {
        while !cancellationRequested { await Task.yield() }
    }

    func requestIDs() -> [UUID] { requests.map(\.id) }
    func mutationRequestIDs() -> [UUID] { mutationRequests.map(\.id) }
    func passphrases() -> [Data?] { capturedPassphrases }

    private func result(
        for request: RemoteDockerReadRequest
    ) throws -> RemoteDockerReadResult {
        let output: String
        let standardError: String
        switch request.operation {
        case .dockerClientVersion:
            output = "Docker version 24.0.9, build fixture"
            standardError = ""
        case .dockerServerVersion:
            output = #"{"Version":"24.0.9","ApiVersion":"1.43"}"#
            standardError = ""
        case .composeVersion:
            output = #"{"version":"v2.24.7"}"#
            standardError = ""
        case .capabilityProbe(let capability):
            output = switch capability {
            case .statsJSON: "--format --no-stream"
            case .composeJSON, .composeConfigJSON: "--format json"
            case .containerMutations:
                """
                __capsule_container_start__
                Usage:
                __capsule_container_stop__
                Usage: --time
                __capsule_container_restart__
                Usage: --time
                __capsule_container_kill__
                Usage: --signal
                __capsule_container_rm__
                Usage: --force --volumes
                """
            case .containerExec: "CONTAINER COMMAND ARG"
            case .imageMutations:
                """
                __capsule_image_pull__
                Usage:
                __capsule_image_tag__
                SOURCE_IMAGE TARGET_IMAGE
                __capsule_image_rm__
                --force --no-prune
                """
            case .imagePrune: "--all --force"
            case .composeMutations:
                """
                __capsule_compose_pull__
                Usage:
                __capsule_compose_up__
                --detach --force-recreate --remove-orphans
                __capsule_compose_down__
                --volumes --remove-orphans
                __capsule_compose_start__
                Usage:
                __capsule_compose_stop__
                --timeout
                __capsule_compose_restart__
                --timeout
                """
            case .composeLogs: "--tail"
            default: "--format"
            }
            standardError = ""
        case .listImages:
            output = #"{"ID":"sha256:image","Repository":"fixture","Tag":"1","Digest":"sha256:digest","CreatedAt":"now","Size":"1MB"}"#
            standardError = ""
        case .listContainers:
            output = containerState == "removed" ? "" : containerJSON
            standardError = ""
        case .composeContainers:
            output = "[\(containerJSON)]"
            standardError = ""
        case .listStats:
            output = #"{"Container":"container-1","Name":"web-1","CPUPerc":"1.0%","MemUsage":"1MiB / 1GiB","MemPerc":"0.1%","NetIO":"0B / 0B","BlockIO":"0B / 0B","PIDs":"1"}"#
            standardError = ""
        case .listComposeProjects:
            output = #"[{"Name":"fixture-project","Status":"running(1)","ConfigFiles":"/srv/fixture/compose.yaml"}]"#
            standardError = ""
        case .containerLogs:
            output = "fixture stdout"
            standardError = "fixture stderr"
        case .containerInspect, .containerPorts:
            output = #"[{"Id":"container-1","Name":"/web-1","Config":{"Image":"fixture:1","Labels":{}},"State":{"Status":"running","Running":true},"HostConfig":{"NetworkMode":"bridge"},"NetworkSettings":{"Ports":{"8080/tcp":[{"HostIp":"127.0.0.1","HostPort":"18080"}]}},"Mounts":[]}]"#
            standardError = ""
        case .composeConfig:
            output = #"{"name":"fixture-project","services":{"web":{}},"networks":{"default":{}},"volumes":{}}"#
            standardError = ""
        }
        return try RemoteDockerAdapter().parse(
            request,
            result: RemoteCommandResult(
                requestID: request.id,
                standardOutput: output,
                standardError: standardError,
                exitStatus: 0,
                durationMilliseconds: 1
            ),
            sampledAt: request.sampledAt
        )
    }

    private var containerJSON: String {
        let status = containerState == "running" ? "Up" : "Exited"
        return #"{"ID":"container-1","Names":"web-1","Image":"fixture:1","Command":"sleep","CreatedAt":"now","Status":"\#(status)","State":"\#(containerState)","Ports":"8080/tcp","Labels":"com.docker.compose.project=fixture-project,com.docker.compose.service=web,com.docker.compose.project.working_dir=/srv/fixture,com.docker.compose.project.config_files=/srv/fixture/compose.yaml"}"#
    }
}

@MainActor
struct AppModelRemoteDockerFixture {
    let model: AppModel
    let executor: AppModelRemoteDockerExecutor
    let firstHost: CapsuleCore.Host
    let secondHost: CapsuleCore.Host

    init(credentialKind: CredentialKind = .password) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let paths = ApplicationPaths(dataDirectory: directory)
        let store = try MetadataStore(fileURL: paths.metadataURL)
        let vault = EncryptedCredentialVault(fileURL: paths.vaultURL)
        try await vault.create(
            masterPassword: Data("master-password".utf8),
            parameters: VaultKDFParameters(
                operationsLimit: 2,
                memoryLimit: 67_108_864
            )
        )
        let secret: CredentialSecret = credentialKind == .password
            ? .password(Data("fixture-password".utf8))
            : .privateKey(Data("fixture-key".utf8), savedPassphrase: nil)
        let entry = try await vault.addCredential(
            displayName: "Docker fixture credential",
            secret: secret
        )
        let reference = CredentialReference(
            kind: credentialKind,
            vaultEntryID: entry.id,
            displayName: entry.displayName
        )
        firstHost = Host(
            name: "First Docker Host",
            hostname: "127.0.0.1",
            port: 2222,
            username: "capsule",
            credentialReferenceID: reference.id
        )
        secondHost = Host(
            name: "Second Docker Host",
            hostname: "127.0.0.2",
            port: 2222,
            username: "capsule",
            credentialReferenceID: reference.id
        )
        try await store.addHost(firstHost, credentialReference: reference)
        try await store.addHost(secondHost, credentialReference: reference)
        executor = AppModelRemoteDockerExecutor()
        model = AppModel(
            paths: paths,
            store: store,
            vault: vault,
            refreshCoordinator: HostRefreshCoordinator(
                store: store,
                vault: vault,
                probe: SSHProbeService(),
                concurrencyLimit: 1
            ),
            remoteCommandCoordinator: RemoteCommandCoordinator(
                store: store,
                vault: vault,
                executor: RemoteCommandService()
            ),
            terminalCoordinator: SSHTerminalCoordinator(
                store: store,
                vault: vault,
                executor: SSHTerminalExecutor(service: SSHTerminalService())
            ),
            remoteDockerCoordinator: RemoteDockerCoordinator(
                store: store,
                vault: vault,
                executor: executor
            ),
            backupService: LocalBackupService(store: store, vault: vault)
        )
        await model.reload()
        model.vaultState = .unlocked
    }
}

extension HostKeyPresentation {
    static let remoteDockerFixture = HostKeyPresentation(
        algorithm: "ssh-ed25519",
        openSSHKey: "AAAAC3NzaC1lZDI1NTE5AAAAIRemoteDockerFixture",
        fingerprint: "SHA256:remote-docker-fixture"
    )
}
