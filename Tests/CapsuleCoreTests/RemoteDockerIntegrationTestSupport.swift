import Foundation
import XCTest
@testable import CapsuleCore

extension RemoteDockerIntegrationTests {
    func cliLines(
        _ command: String,
        context: RemoteDockerIntegrationContext,
        service: RemoteCommandService
    ) async throws -> [String] {
        let result = try await executeCLI(
            command,
            context: context,
            service: service
        )
        return result.standardOutput.split(whereSeparator: \.isNewline).map(String.init)
    }

    func cliProjectNames(
        context: RemoteDockerIntegrationContext,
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
        context: RemoteDockerIntegrationContext,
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
            operationSummary: "Controlled Docker CLI parity capture",
            requiresElevatedConfirmation: false
        )
        return try await service.execute(
            request: request,
            credential: .password(context.environment.password),
            knownHost: context.knownHost
        )
    }
}

struct RemoteDockerIntegrationEnvironment {
    let lane: String
    let runID: String
    let hostname: String
    let basePort: Int
    let dockerPort: Int
    let stoppedPort: Int
    let password: Data
    let protectedPrivateKey: Data
    let passphrase: Data
    let stateDirectory: URL
    let expectedDockerVersion: RemoteDockerSemanticVersion
    let expectedComposeVersion: RemoteDockerSemanticVersion

    static func load() throws -> Self {
        let values = ProcessInfo.processInfo.environment
        guard let lane = values["CAPSULE_DOCKER_LANE"],
              let runID = values["CAPSULE_DOCKER_RUN_ID"],
              let hostname = values["CAPSULE_SSH_HOST"],
              let basePort = values["CAPSULE_SSH_PORT"].flatMap(Int.init),
              let dockerPort = values["CAPSULE_DOCKER_SSH_PORT"].flatMap(Int.init),
              let stoppedPort = values["CAPSULE_DOCKER_STOPPED_SSH_PORT"].flatMap(Int.init),
              let passwordPath = values["CAPSULE_SSH_PASSWORD_PATH"],
              let protectedKeyPath = values["CAPSULE_SSH_PROTECTED_KEY_PATH"],
              let passphrasePath = values["CAPSULE_SSH_PASSPHRASE_PATH"],
              let statePath = values["CAPSULE_INTEGRATION_STATE_DIR"],
              let dockerVersion = values["CAPSULE_DOCKER_EXPECTED_VERSION"],
              let composeVersion = values["CAPSULE_COMPOSE_EXPECTED_VERSION"] else {
            throw XCTSkip("Controlled Docker integration environment is not active")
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
            basePort: basePort,
            dockerPort: dockerPort,
            stoppedPort: stoppedPort,
            password: try Data(contentsOf: URL(fileURLWithPath: passwordPath)),
            protectedPrivateKey: try Data(contentsOf: URL(fileURLWithPath: protectedKeyPath)),
            passphrase: try Data(contentsOf: URL(fileURLWithPath: passphrasePath)),
            stateDirectory: URL(fileURLWithPath: statePath, isDirectory: true),
            expectedDockerVersion: try RemoteDockerSemanticVersion.parse(dockerVersion),
            expectedComposeVersion: try RemoteDockerSemanticVersion.parse(composeVersion)
        )
    }

    var prefix: String { "capsule-\(runID)" }
    var projectName: String { "\(prefix)-demo" }

    func host(
        username: String,
        port: Int? = nil,
        referenceID: UUID = UUID()
    ) -> CapsuleCore.Host {
        Host(
            name: "Docker \(lane) \(username)",
            hostname: hostname,
            port: port ?? dockerPort,
            username: username,
            credentialReferenceID: referenceID,
            environment: .development
        )
    }
}

struct RemoteDockerIntegrationContext {
    let environment: RemoteDockerIntegrationEnvironment
    let store: MetadataStore
    let vault: EncryptedCredentialVault
    let host: CapsuleCore.Host
    let knownHost: KnownHostRecord

    static func make(
        environment: RemoteDockerIntegrationEnvironment,
        username: String
    ) async throws -> Self {
        let directory = environment.stateDirectory
            .appendingPathComponent("remote-docker-\(environment.lane)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let store = try MetadataStore(
            fileURL: directory.appendingPathComponent("metadata.json")
        )
        let vault = EncryptedCredentialVault(
            fileURL: directory.appendingPathComponent("credentials.vault")
        )
        try await vault.create(
            masterPassword: Data("remote-docker-integration-master".utf8),
            parameters: VaultKDFParameters(
                operationsLimit: 2,
                memoryLimit: 67_108_864
            )
        )
        let entry = try await vault.addCredential(
            displayName: "Docker \(environment.lane) password",
            secret: .password(environment.password)
        )
        let reference = CredentialReference(
            kind: .password,
            vaultEntryID: entry.id,
            displayName: entry.displayName
        )
        let host = environment.host(username: username, referenceID: reference.id)
        let knownHost = try await captureKnownHost(
            host: host,
            password: environment.password
        )
        try await store.addHost(host, credentialReference: reference)
        try await store.saveKnownHost(knownHost)
        return Self(
            environment: environment,
            store: store,
            vault: vault,
            host: host,
            knownHost: knownHost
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
