import Foundation
import XCTest
@testable import CapsuleCore

actor SuccessfulRemoteDockerExecutor: RemoteDockerExecuting {
    private let hostID: UUID
    private let composeUnavailable: Bool
    private var recorded: [RemoteDockerReadRequest] = []
    private var passphrases: [Data?] = []
    private var failure: (
        value: RemoteDockerFailure,
        operation: RemoteDockerReadOperation
    )?

    init(hostID: UUID, composeUnavailable: Bool = false) {
        self.hostID = hostID
        self.composeUnavailable = composeUnavailable
    }

    func setFailure(
        _ failure: RemoteDockerFailure,
        operation: RemoteDockerReadOperation
    ) {
        self.failure = (failure, operation)
    }

    func execute(
        request: RemoteDockerReadRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerReadResult {
        recorded.append(request)
        passphrases.append(unsavedPassphrase)
        if let failure, failure.operation == request.operation {
            throw failure.value
        }
        if composeUnavailable, request.operation == .composeVersion {
            throw RemoteDockerFailure.composeUnavailable
        }
        return try result(for: request)
    }

    func cancel(requestID: UUID) async {}
    func cancelAll() async {}

    func activity() async -> RemoteDockerActivity {
        RemoteDockerActivity(
            activeOperations: 0,
            transportChannels: 0,
            sessionChannels: 0,
            peakOperations: recorded.isEmpty ? 0 : 1
        )
    }

    func requests() -> [RemoteDockerReadRequest] { recorded }
    func lastPassphrase() -> Data? { passphrases.last ?? nil }

    private func result(
        for request: RemoteDockerReadRequest
    ) throws -> RemoteDockerReadResult {
        var capability = request.capabilityVersion
        let payload: RemoteDockerReadPayload
        switch request.operation {
        case .dockerClientVersion:
            let version = try RemoteDockerSemanticVersion.parse("24.0.9")
            capability.dockerCLI = version
            payload = .dockerClient(info(request, version, capability))
        case .dockerServerVersion:
            let version = try RemoteDockerSemanticVersion.parse("24.0.9")
            capability.engine = version
            capability.apiVersion = "1.43"
            payload = .dockerEngine(info(request, version, capability))
        case .composeVersion:
            let version = try RemoteDockerSemanticVersion.parse("2.24.7")
            capability.compose = version
            payload = .compose(info(request, version, capability))
        case .capabilityProbe(let value):
            capability.capabilities.insert(value)
            payload = .capability(value)
        case .listImages:
            payload = .images([
                RemoteDockerImage(
                    hostID: hostID,
                    sampledAt: request.sampledAt,
                    capabilityVersion: capability,
                    id: "sha256:image",
                    repository: "nginx",
                    tag: "latest",
                    digest: "sha256:digest",
                    createdAt: "now",
                    size: "1MB"
                )
            ])
        case .listContainers:
            payload = .containers([container(request, capability)])
        case .listStats:
            payload = .stats([
                RemoteDockerStats(
                    hostID: hostID,
                    sampledAt: request.sampledAt,
                    capabilityVersion: capability,
                    containerID: "container1",
                    name: "web-1",
                    cpuPercent: 1,
                    memoryUsage: "1MiB / 1GiB",
                    memoryPercent: 1,
                    networkIO: "0B / 0B",
                    blockIO: "0B / 0B",
                    pids: 1
                )
            ])
        case .listComposeProjects:
            payload = .composeProjects([
                RemoteDockerComposeProject(
                    hostID: hostID,
                    sampledAt: request.sampledAt,
                    capabilityVersion: capability,
                    name: "demo",
                    status: "running(1)",
                    configFiles: ["/srv/demo/compose.yaml"]
                )
            ])
        case .composeContainers:
            payload = .composeContainers([container(request, capability)])
        case .containerLogs(let identity, _):
            payload = .logs(
                RemoteDockerLogs(
                    hostID: hostID,
                    sampledAt: request.sampledAt,
                    capabilityVersion: capability,
                    containerID: identity.id,
                    standardOutput: "log",
                    standardError: ""
                )
            )
        case .containerInspect, .containerPorts, .composeConfig:
            throw RemoteDockerFailure.invalidRequest
        }
        return RemoteDockerReadResult(
            requestID: request.id,
            hostID: hostID,
            sampledAt: request.sampledAt,
            capabilityVersion: capability,
            durationMilliseconds: 1,
            payload: payload
        )
    }

    private func info(
        _ request: RemoteDockerReadRequest,
        _ version: RemoteDockerSemanticVersion,
        _ capability: RemoteDockerCapabilityVersion
    ) -> RemoteDockerClientInfo {
        RemoteDockerClientInfo(
            hostID: hostID,
            sampledAt: request.sampledAt,
            capabilityVersion: capability,
            version: version,
            apiVersion: capability.apiVersion
        )
    }

    private func container(
        _ request: RemoteDockerReadRequest,
        _ capability: RemoteDockerCapabilityVersion
    ) -> RemoteDockerContainer {
        RemoteDockerContainer(
            hostID: hostID,
            sampledAt: request.sampledAt,
            capabilityVersion: capability,
            id: "container1",
            name: "web-1",
            image: "nginx:latest",
            command: "nginx",
            createdAt: "now",
            status: "Up",
            state: "running",
            ports: "80/tcp",
            composeProject: "demo",
            composeService: "web",
            composeWorkingDirectory: "/srv/demo",
            composeConfigFiles: ["/srv/demo/compose.yaml"]
        )
    }
}

struct RemoteDockerCoordinatorFixture {
    let store: MetadataStore
    let vault: EncryptedCredentialVault
    let host: CapsuleCore.Host

    init(credentialKind: CredentialKind = .password) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        store = try MetadataStore(
            fileURL: directory.appendingPathComponent("metadata.json")
        )
        vault = EncryptedCredentialVault(
            fileURL: directory.appendingPathComponent("credentials.vault")
        )
        try await vault.create(
            masterPassword: Data("master-password".utf8),
            parameters: VaultKDFParameters(
                operationsLimit: 2,
                memoryLimit: 67_108_864
            )
        )
        let secret: CredentialSecret = switch credentialKind {
        case .password:
            .password(Data("fixture-password".utf8))
        case .privateKey, .privateKeyWithPassphrase:
            .privateKey(Data("fixture-key".utf8), savedPassphrase: nil)
        }
        let entry = try await vault.addCredential(
            displayName: "Docker credential",
            secret: secret
        )
        let reference = CredentialReference(
            kind: credentialKind,
            vaultEntryID: entry.id,
            displayName: entry.displayName
        )
        host = Host(
            name: "Docker fixture",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: reference.id,
            environment: .development
        )
        try await store.addHost(host, credentialReference: reference)
    }
}

func assertRemoteDockerFailure(
    _ expected: RemoteDockerFailure,
    operation: () async throws -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        try await operation()
        XCTFail("Expected \(expected)", file: file, line: line)
    } catch {
        XCTAssertEqual(
            error as? RemoteDockerFailure,
            expected,
            file: file,
            line: line
        )
    }
}
