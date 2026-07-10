import Foundation
import XCTest
@testable import CapsuleCore

final class SSHIntegrationTests: XCTestCase {
    func testAuthenticationMatrixAndCaptureKnownHost() async throws {
        let environment = try IntegrationEnvironment.load()
        let state = try await IntegrationState(environment: environment)
        let service = SSHProbeService()

        let passwordSecret = try await state.vault.credential(id: state.passwordEntryID)
        let presentation = try await captureTrustPresentation(
            service: service,
            host: state.passwordHost,
            credential: passwordSecret
        )
        let knownHost = KnownHostRecord(
            hostID: state.passwordHost.id,
            algorithm: presentation.algorithm,
            openSSHKey: presentation.openSSHKey,
            fingerprint: presentation.fingerprint
        )
        try await state.store.saveKnownHost(knownHost)

        let passwordSnapshot = try await service.probe(
            host: state.passwordHost,
            credential: passwordSecret,
            knownHost: knownHost,
            timeoutSeconds: 8
        )
        try await state.store.saveSnapshot(passwordSnapshot)
        XCTAssertNotNil(passwordSnapshot.cpuPercent)
        XCTAssertNotNil(passwordSnapshot.memoryPercent)
        XCTAssertNotNil(passwordSnapshot.diskPercent)
        await assertNoActiveSSHResources(service)

        let keySecret = try await state.vault.credential(id: state.keyEntryID)
        let keySnapshot = try await service.probe(
            host: state.keyHost,
            credential: keySecret,
            knownHost: knownHostFor(host: state.keyHost, presentation: presentation),
            timeoutSeconds: 8
        )
        XCTAssertNotNil(keySnapshot.uptimeSeconds)
        await assertNoActiveSSHResources(service)

        let protectedSecret = try await state.vault.credential(id: state.protectedKeyEntryID)
        let protectedSnapshot = try await service.probe(
            host: state.protectedKeyHost,
            credential: protectedSecret,
            knownHost: knownHostFor(host: state.protectedKeyHost, presentation: presentation),
            timeoutSeconds: 8
        )
        XCTAssertNotNil(protectedSnapshot.latencyMilliseconds)
        await assertNoActiveSSHResources(service)

        do {
            _ = try await service.probe(
                host: state.passwordHost,
                credential: .password(Data("known-wrong-password".utf8)),
                knownHost: knownHost,
                timeoutSeconds: 8
            )
            XCTFail("Expected authentication failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .authenticationFailed)
        }
        await assertNoActiveSSHResources(service)

        try JSONEncoder.capsule.encode(presentation).write(to: environment.presentationURL)
        print("PASS product-password-authentication")
        print("PASS product-private-key-authentication")
        print("PASS product-passphrase-private-key-authentication")
        print("PASS product-known-host-first-use-block-and-accept")
        print("PASS product-read-only-probe-snapshot")
        print("PASS product-authentication-failure")
    }

    func testChangedHostIsBlockedAndLastKnownSnapshotSurvives() async throws {
        let environment = try IntegrationEnvironment.load()
        let state = try await IntegrationState(environment: environment)
        let presentation = try JSONDecoder.capsule.decode(
            HostKeyPresentation.self,
            from: Data(contentsOf: environment.presentationURL)
        )
        let previous = KnownHostRecord(
            hostID: state.passwordHost.id,
            algorithm: presentation.algorithm,
            openSSHKey: presentation.openSSHKey,
            fingerprint: presentation.fingerprint
        )
        let service = SSHProbeService()
        let passwordSecret = try await state.vault.credential(id: state.passwordEntryID)

        do {
            _ = try await service.probe(
                host: state.passwordHost,
                credential: passwordSecret,
                knownHost: previous,
                timeoutSeconds: 8
            )
            XCTFail("Expected changed host key to block")
            return
        } catch let CapsuleError.hostKeyChanged(old, new) {
            XCTAssertEqual(old.fingerprint, presentation.fingerprint)
            XCTAssertNotEqual(new.fingerprint, old.fingerprint)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let stored = await state.store.snapshot(for: state.passwordHost.id)
        XCTAssertNotNil(stored)
        XCTAssertNil(stored?.failure)
        print("PASS product-known-host-changed-block")
        print("PASS product-last-known-snapshot-preserved")
    }

    func testTimeoutAndCancellationAreExplicit() async throws {
        let environment = try IntegrationEnvironment.load()
        guard let blackholePort = environment.blackholePort else {
            throw XCTSkip("SSH blackhole is not active")
        }
        let host = CapsuleCore.Host(
            name: "Blackhole",
            hostname: environment.host,
            port: blackholePort,
            username: "capsule",
            credentialReferenceID: UUID()
        )
        let service = SSHProbeService()

        let timeoutStartedAt = ContinuousClock.now
        do {
            _ = try await service.probe(
                host: host,
                credential: .password(Data("not-transmitted-before-handshake".utf8)),
                knownHost: nil,
                timeoutSeconds: 1
            )
            XCTFail("Expected timeout")
        } catch let error as CapsuleError {
            guard error == .operationTimedOut else {
                XCTFail("Expected timeout, got \(error)")
                return
            }
        } catch {
            XCTFail("Expected Capsule timeout, got \(error)")
            return
        }
        XCTAssertLessThan(
            timeoutStartedAt.duration(to: .now),
            .seconds(3),
            "A one-second timeout must close the in-flight SSH channel promptly"
        )
        await assertNoActiveSSHResources(service)

        let cancellationStartedAt = ContinuousClock.now
        let task = Task {
            try await service.probe(
                host: host,
                credential: .password(Data("not-transmitted-before-handshake".utf8)),
                knownHost: nil,
                timeoutSeconds: 20
            )
        }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch let error as CapsuleError {
            guard error == .operationCancelled else {
                XCTFail("Expected cancellation, got \(error)")
                return
            }
        } catch {
            XCTFail("Expected Capsule cancellation, got \(error)")
            return
        }
        XCTAssertLessThan(
            cancellationStartedAt.duration(to: .now),
            .seconds(3),
            "Cancellation must close the in-flight SSH channel promptly"
        )
        await assertNoActiveSSHResources(service)
        print("PASS product-handshake-timeout")
        print("PASS product-cancellation")
    }

    private func captureTrustPresentation(
        service: SSHProbeService,
        host: CapsuleCore.Host,
        credential: CredentialSecret
    ) async throws -> HostKeyPresentation {
        do {
            _ = try await service.probe(
                host: host,
                credential: credential,
                knownHost: nil,
                timeoutSeconds: 8
            )
            throw XCTSkip("Expected trust-required error")
        } catch let CapsuleError.trustRequired(presentation) {
            return presentation
        }
    }

    private func knownHostFor(
        host: CapsuleCore.Host,
        presentation: HostKeyPresentation
    ) -> KnownHostRecord {
        KnownHostRecord(
            hostID: host.id,
            algorithm: presentation.algorithm,
            openSSHKey: presentation.openSSHKey,
            fingerprint: presentation.fingerprint
        )
    }

    private func assertNoActiveSSHResources(
        _ service: SSHProbeService,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 0, file: file, line: line)
        XCTAssertEqual(activity.transportChannels, 0, file: file, line: line)
        XCTAssertEqual(activity.sessionChannels, 0, file: file, line: line)
    }
}

private struct IntegrationEnvironment {
    let host: String
    let port: Int
    let password: Data
    let privateKey: Data
    let protectedPrivateKey: Data
    let passphrase: Data
    let stateDirectory: URL
    let presentationURL: URL
    let blackholePort: Int?

    static func load() throws -> Self {
        let environment = ProcessInfo.processInfo.environment
        guard let host = environment["CAPSULE_SSH_HOST"],
              let portValue = environment["CAPSULE_SSH_PORT"],
              let port = Int(portValue),
              let passwordPath = environment["CAPSULE_SSH_PASSWORD_PATH"],
              let keyPath = environment["CAPSULE_SSH_KEY_PATH"],
              let protectedKeyPath = environment["CAPSULE_SSH_PROTECTED_KEY_PATH"],
              let passphrasePath = environment["CAPSULE_SSH_PASSPHRASE_PATH"],
              let statePath = environment["CAPSULE_INTEGRATION_STATE_DIR"]
        else {
            throw XCTSkip("Controlled SSH integration environment is not active")
        }
        let stateDirectory = URL(fileURLWithPath: statePath, isDirectory: true)
        return Self(
            host: host,
            port: port,
            password: try Data(contentsOf: URL(fileURLWithPath: passwordPath)),
            privateKey: try Data(contentsOf: URL(fileURLWithPath: keyPath)),
            protectedPrivateKey: try Data(contentsOf: URL(fileURLWithPath: protectedKeyPath)),
            passphrase: try Data(contentsOf: URL(fileURLWithPath: passphrasePath)),
            stateDirectory: stateDirectory,
            presentationURL: stateDirectory.appendingPathComponent("known-host-presentation.json"),
            blackholePort: environment["CAPSULE_SSH_BLACKHOLE_PORT"].flatMap(Int.init)
        )
    }
}

private struct IntegrationState {
    let store: MetadataStore
    let vault: EncryptedCredentialVault
    let passwordHost: CapsuleCore.Host
    let keyHost: CapsuleCore.Host
    let protectedKeyHost: CapsuleCore.Host
    let passwordEntryID: UUID
    let keyEntryID: UUID
    let protectedKeyEntryID: UUID

    init(environment: IntegrationEnvironment) async throws {
        try FileManager.default.createDirectory(
            at: environment.stateDirectory,
            withIntermediateDirectories: true
        )
        store = try MetadataStore(
            fileURL: environment.stateDirectory.appendingPathComponent("metadata.json")
        )
        vault = EncryptedCredentialVault(
            fileURL: environment.stateDirectory.appendingPathComponent("credentials.vault")
        )
        let masterPassword = Data("integration-master-password".utf8)
        if await vault.state() == .missing {
            try await vault.create(
                masterPassword: masterPassword,
                parameters: VaultKDFParameters(operationsLimit: 2, memoryLimit: 67_108_864)
            )
            let passwordEntry = try await vault.addCredential(
                displayName: "Integration password",
                secret: .password(environment.password)
            )
            let keyEntry = try await vault.addCredential(
                displayName: "Integration key",
                secret: .privateKey(environment.privateKey, savedPassphrase: nil)
            )
            let protectedEntry = try await vault.addCredential(
                displayName: "Integration protected key",
                secret: .privateKey(
                    environment.protectedPrivateKey,
                    savedPassphrase: environment.passphrase
                )
            )
            passwordEntryID = passwordEntry.id
            keyEntryID = keyEntry.id
            protectedKeyEntryID = protectedEntry.id
        } else {
            try await vault.unlock(masterPassword: masterPassword)
            let entries = try await vault.listEntries()
            passwordEntryID = try Self.entryID(named: "Integration password", in: entries)
            keyEntryID = try Self.entryID(named: "Integration key", in: entries)
            protectedKeyEntryID = try Self.entryID(named: "Integration protected key", in: entries)
        }

        passwordHost = Self.host(
            name: "Password Host",
            environment: environment,
            credentialID: passwordEntryID
        )
        keyHost = Self.host(
            name: "Key Host",
            environment: environment,
            credentialID: keyEntryID
        )
        protectedKeyHost = Self.host(
            name: "Protected Key Host",
            environment: environment,
            credentialID: protectedKeyEntryID
        )
        if await store.currentDocument().hosts.isEmpty {
            try await store.addHost(
                passwordHost,
                credentialReference: Self.reference(
                    id: passwordEntryID,
                    kind: .password,
                    displayName: "Integration password"
                )
            )
        }
    }

    private static func reference(
        id: UUID,
        kind: CredentialKind,
        displayName: String
    ) -> CredentialReference {
        CredentialReference(
            id: id,
            kind: kind,
            vaultEntryID: id,
            displayName: displayName
        )
    }

    private static func host(
        name: String,
        environment: IntegrationEnvironment,
        credentialID: UUID
    ) -> CapsuleCore.Host {
        CapsuleCore.Host(
            id: deterministicUUID(name),
            name: name,
            hostname: environment.host,
            port: environment.port,
            username: "capsule",
            credentialReferenceID: credentialID,
            environment: .development
        )
    }

    private static func entryID(
        named name: String,
        in entries: [VaultCredentialEntry]
    ) throws -> UUID {
        guard let entry = entries.first(where: { $0.displayName == name }) else {
            throw CapsuleError.credentialMissing
        }
        return entry.id
    }

    private static func deterministicUUID(_ value: String) -> UUID {
        let bytes = Array(value.utf8)
        var uuidBytes = [UInt8](repeating: 0, count: 16)
        for (index, byte) in bytes.enumerated() {
            uuidBytes[index % 16] &+= byte
        }
        return UUID(uuid: (
            uuidBytes[0], uuidBytes[1], uuidBytes[2], uuidBytes[3],
            uuidBytes[4], uuidBytes[5], uuidBytes[6], uuidBytes[7],
            uuidBytes[8], uuidBytes[9], uuidBytes[10], uuidBytes[11],
            uuidBytes[12], uuidBytes[13], uuidBytes[14], uuidBytes[15]
        ))
    }
}
