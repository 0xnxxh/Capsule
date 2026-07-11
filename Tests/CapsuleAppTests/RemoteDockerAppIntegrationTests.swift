import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

@MainActor
final class RemoteDockerAppIntegrationTests: XCTestCase {
    func testAppPresentationMatchesSameHostCLI() async throws {
        let environment = try RemoteDockerAppIntegrationEnvironment.load()
        let context = try await RemoteDockerAppIntegrationContext.make(
            environment: environment
        )
        let model = context.model

        await model.refreshRemoteDocker(hostID: context.host.id)
        let presentation = model.remoteDockerPresentation(for: context.host)
        let snapshot = try XCTUnwrap(presentation.state.lastSuccess)
        XCTAssertEqual(presentation.host, context.host)
        XCTAssertEqual(snapshot.hostID, context.host.id)
        XCTAssertEqual(
            snapshot.capabilityVersion.dockerCLI,
            environment.expectedDockerVersion
        )
        XCTAssertEqual(
            snapshot.capabilityVersion.compose,
            environment.expectedComposeVersion
        )

        let cli = RemoteCommandService()
        let imageIDs = try await cliLines(
            "docker image ls --all --no-trunc --format '{{.ID}}'",
            context: context,
            service: cli
        )
        let containerIDs = try await cliLines(
            "docker container ls --all --no-trunc --format '{{.ID}}'",
            context: context,
            service: cli
        )
        let projectNames = try await cliProjectNames(
            context: context,
            service: cli
        )
        XCTAssertEqual(Set(snapshot.images.map(\.id)), Set(imageIDs))
        XCTAssertEqual(Set(snapshot.containers.map(\.id)), Set(containerIDs))
        XCTAssertEqual(Set(snapshot.composeProjects.map(\.name)), projectNames)

        let running = try XCTUnwrap(
            snapshot.containers.first { $0.name == "capsule-running" }
        )
        await model.readRemoteDocker(
            .containerInspect(running.identity),
            hostID: context.host.id
        )
        guard case .succeeded(let result) = model
            .remoteDockerPresentation(for: context.host).detail,
              case .inspect(let inspect) = result.payload else {
            XCTFail("Expected UI inspect presentation")
            return
        }
        XCTAssertEqual(result.hostID, context.host.id)
        XCTAssertEqual(inspect.hostID, context.host.id)
        XCTAssertEqual(inspect.id, running.id)

        let activity = await model.remoteDockerCoordinator.activity()
        XCTAssertEqual(activity.activeOperations, 0)
        XCTAssertEqual(activity.transportChannels, 0)
        XCTAssertEqual(activity.sessionChannels, 0)
        let cliActivity = await cli.activity()
        XCTAssertEqual(cliActivity.activeOperations, 0)
        XCTAssertEqual(cliActivity.transportChannels, 0)
        XCTAssertEqual(cliActivity.sessionChannels, 0)
        print("PASS remote-docker-app-cli-parity-\(environment.lane)")
    }

    private func cliLines(
        _ command: String,
        context: RemoteDockerAppIntegrationContext,
        service: RemoteCommandService
    ) async throws -> [String] {
        let result = try await executeCLI(
            command,
            context: context,
            service: service
        )
        return result.standardOutput.split(whereSeparator: \.isNewline).map(String.init)
    }

    private func cliProjectNames(
        context: RemoteDockerAppIntegrationContext,
        service: RemoteCommandService
    ) async throws -> Set<String> {
        let result = try await executeCLI(
            "docker compose ls --all --format json",
            context: context,
            service: service
        )
        guard let values = try JSONSerialization.jsonObject(
            with: Data(result.standardOutput.utf8)
        ) as? [[String: Any]] else {
            throw RemoteDockerFailure.parserFailure(.composeProjects)
        }
        return Set(values.compactMap { $0["Name"] as? String })
    }

    private func executeCLI(
        _ command: String,
        context: RemoteDockerAppIntegrationContext,
        service: RemoteCommandService
    ) async throws -> RemoteCommandResult {
        let request = try RemoteCommandExecutionRequest(
            host: context.host,
            command: command,
            displayCommand: command,
            timeoutSeconds: 30,
            outputPolicy: .standard,
            riskLevel: .low,
            allowedEnvironments: [context.host.environment],
            source: .manual,
            operationSummary: "Controlled UI parity capture",
            requiresElevatedConfirmation: false
        )
        return try await service.execute(
            request: request,
            credential: .password(context.environment.password),
            knownHost: context.knownHost
        )
    }
}

private struct RemoteDockerAppIntegrationEnvironment {
    let lane: String
    let hostname: String
    let port: Int
    let password: Data
    let stateDirectory: URL
    let expectedDockerVersion: RemoteDockerSemanticVersion
    let expectedComposeVersion: RemoteDockerSemanticVersion

    static func load() throws -> Self {
        let values = ProcessInfo.processInfo.environment
        guard let lane = values["CAPSULE_DOCKER_LANE"],
              let hostname = values["CAPSULE_SSH_HOST"],
              let port = values["CAPSULE_DOCKER_SSH_PORT"].flatMap(Int.init),
              let passwordPath = values["CAPSULE_SSH_PASSWORD_PATH"],
              let statePath = values["CAPSULE_INTEGRATION_STATE_DIR"],
              let dockerVersion = values["CAPSULE_DOCKER_EXPECTED_VERSION"],
              let composeVersion = values["CAPSULE_COMPOSE_EXPECTED_VERSION"] else {
            throw XCTSkip("Controlled Docker App integration environment is not active")
        }
        return Self(
            lane: lane,
            hostname: hostname,
            port: port,
            password: try Data(contentsOf: URL(fileURLWithPath: passwordPath)),
            stateDirectory: URL(fileURLWithPath: statePath, isDirectory: true),
            expectedDockerVersion: try RemoteDockerSemanticVersion.parse(dockerVersion),
            expectedComposeVersion: try RemoteDockerSemanticVersion.parse(composeVersion)
        )
    }
}

@MainActor
private struct RemoteDockerAppIntegrationContext {
    let environment: RemoteDockerAppIntegrationEnvironment
    let host: CapsuleCore.Host
    let knownHost: KnownHostRecord
    let model: AppModel

    static func make(
        environment: RemoteDockerAppIntegrationEnvironment
    ) async throws -> Self {
        let directory = environment.stateDirectory
            .appendingPathComponent("remote-docker-app-\(environment.lane)-\(UUID().uuidString)")
        let paths = ApplicationPaths(dataDirectory: directory)
        let store = try MetadataStore(fileURL: paths.metadataURL)
        let vault = EncryptedCredentialVault(fileURL: paths.vaultURL)
        try await vault.create(
            masterPassword: Data("remote-docker-app-master".utf8),
            parameters: VaultKDFParameters(
                operationsLimit: 2,
                memoryLimit: 67_108_864
            )
        )
        let entry = try await vault.addCredential(
            displayName: "Docker App integration password",
            secret: .password(environment.password)
        )
        let reference = CredentialReference(
            kind: .password,
            vaultEntryID: entry.id,
            displayName: entry.displayName
        )
        let host = Host(
            name: "Docker UI \(environment.lane)",
            hostname: environment.hostname,
            port: environment.port,
            username: "capsule",
            credentialReferenceID: reference.id,
            environment: .development
        )
        let knownHost = try await captureKnownHost(
            host: host,
            password: environment.password
        )
        try await store.addHost(host, credentialReference: reference)
        try await store.saveKnownHost(knownHost)
        let dockerCoordinator = RemoteDockerCoordinator(
            store: store,
            vault: vault,
            executor: RemoteDockerService()
        )
        let model = AppModel(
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
            remoteDockerCoordinator: dockerCoordinator,
            backupService: LocalBackupService(store: store, vault: vault)
        )
        await model.reload()
        model.vaultState = .unlocked
        return Self(
            environment: environment,
            host: host,
            knownHost: knownHost,
            model: model
        )
    }

    private static func captureKnownHost(
        host: CapsuleCore.Host,
        password: Data
    ) async throws -> KnownHostRecord {
        let service = RemoteDockerService()
        let request = try RemoteDockerReadRequest(
            host: host,
            operation: .dockerClientVersion,
            sampledAt: Date(),
            timeoutSeconds: 10
        )
        do {
            _ = try await service.execute(
                request: request,
                credential: .password(password),
                knownHost: nil
            )
            throw RemoteDockerFailure.requestMismatch
        } catch let RemoteDockerFailure.ssh(.trustRequired(presentation)) {
            return KnownHostRecord(
                hostID: host.id,
                algorithm: presentation.algorithm,
                openSSHKey: presentation.openSSHKey,
                fingerprint: presentation.fingerprint
            )
        }
    }
}
