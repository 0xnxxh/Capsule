import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

enum RemoteDockerCLIParityParser {
    static func firstState(_ output: String) throws -> String {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let records: [[String: Any]]
        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) {
            if let values = object as? [[String: Any]] {
                records = values
            } else if let value = object as? [String: Any] {
                records = [value]
            } else {
                throw RemoteDockerFailure.parserFailure(.composeContainers)
            }
        } else {
            records = try trimmed.split(whereSeparator: \.isNewline).map {
                guard let data = String($0).data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data),
                      let value = object as? [String: Any] else {
                    throw RemoteDockerFailure.parserFailure(.composeContainers)
                }
                return value
            }
        }
        guard let state = records.first?["State"] as? String else {
            throw RemoteDockerFailure.parserFailure(.composeContainers)
        }
        return state.lowercased()
    }
}

struct RemoteDockerAppIntegrationEnvironment {
    let lane: String
    let runID: String
    let hostname: String
    let port: Int
    let password: Data
    let stateDirectory: URL
    let expectedDockerVersion: RemoteDockerSemanticVersion
    let expectedComposeVersion: RemoteDockerSemanticVersion

    static func load() throws -> Self {
        let values = ProcessInfo.processInfo.environment
        guard let lane = values["CAPSULE_DOCKER_LANE"],
              let runID = values["CAPSULE_DOCKER_RUN_ID"],
              let hostname = values["CAPSULE_SSH_HOST"],
              let port = values["CAPSULE_DOCKER_SSH_PORT"].flatMap(Int.init),
              let passwordPath = values["CAPSULE_SSH_PASSWORD_PATH"],
              let statePath = values["CAPSULE_INTEGRATION_STATE_DIR"],
              let dockerVersion = values["CAPSULE_DOCKER_EXPECTED_VERSION"],
              let composeVersion = values["CAPSULE_COMPOSE_EXPECTED_VERSION"] else {
            throw XCTSkip("Controlled Docker App integration environment is not active")
        }
        guard hostname == "127.0.0.1",
              ["docker-24-compose-2.24", "docker-27-compose-2.32"]
                .contains(lane),
              runID.hasPrefix("g4-"),
              runID.dropFirst(3).allSatisfy(\.isNumber) else {
            throw RemoteDockerFailure.invalidRequest
        }
        return Self(
            lane: lane,
            runID: runID,
            hostname: hostname,
            port: port,
            password: try Data(contentsOf: URL(fileURLWithPath: passwordPath)),
            stateDirectory: URL(fileURLWithPath: statePath, isDirectory: true),
            expectedDockerVersion: try RemoteDockerSemanticVersion.parse(dockerVersion),
            expectedComposeVersion: try RemoteDockerSemanticVersion.parse(composeVersion)
        )
    }

    var prefix: String { "capsule-\(runID)" }
    var projectName: String { "\(prefix)-demo" }
}

@MainActor
struct RemoteDockerAppIntegrationContext {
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
