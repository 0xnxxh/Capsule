import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteCommandIntegrationTests: XCTestCase {
    func testStructuredOutputNonZeroAuthenticationTrustAndLimit() async throws {
        let environment = try RemoteCommandIntegrationEnvironment.load()
        let service = RemoteCommandService()
        let host = environment.host(username: "capsule")
        let presentation = try await captureTrustPresentation(
            service: service,
            host: host,
            password: environment.password
        )
        let knownHost = knownHost(for: host, presentation: presentation)

        let successRequest = try request(
            host: host,
            command: "printf 'stdout-value'; printf 'stderr-value' >&2"
        )
        let success = try await service.execute(
            request: successRequest,
            credential: .password(environment.password),
            knownHost: knownHost
        )
        XCTAssertEqual(success.standardOutput, "stdout-value")
        XCTAssertEqual(success.standardError, "stderr-value")
        XCTAssertEqual(success.exitStatus, 0)
        XCTAssertGreaterThan(success.durationMilliseconds, 0)
        await assertNoActiveResources(service)

        let nonZeroRequest = try request(
            host: host,
            command: "printf 'partial'; printf 'denied' >&2; exit 7"
        )
        do {
            _ = try await service.execute(
                request: nonZeroRequest,
                credential: .password(environment.password),
                knownHost: knownHost
            )
            XCTFail("Expected non-zero exit")
        } catch let CapsuleError.remoteCommandRemoteExit(result) {
            XCTAssertEqual(result.requestID, nonZeroRequest.id)
            XCTAssertEqual(result.standardOutput, "partial")
            XCTAssertEqual(result.standardError, "denied")
            XCTAssertEqual(result.exitStatus, 7)
            XCTAssertGreaterThan(result.durationMilliseconds, 0)
        }
        await assertNoActiveResources(service)

        let invalidEncodingRequest = try request(
            host: host,
            command: "printf '\\377'"
        )
        await assertExecutionError(
            .remoteCommandInvalidEncoding(.standardOutput),
            request: invalidEncodingRequest,
            service: service,
            password: environment.password,
            knownHost: knownHost
        )

        let limitedRequest = try request(
            host: host,
            command: "yes x | head -c 65536",
            outputPolicy: try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 1_024,
                maximumStandardErrorBytes: 1_024,
                maximumCombinedOutputBytes: 2_048
            )
        )
        await assertExecutionError(
            .remoteCommandOutputLimitExceeded(.standardOutput),
            request: limitedRequest,
            service: service,
            password: environment.password,
            knownHost: knownHost
        )

        do {
            _ = try await service.execute(
                request: successRequest,
                credential: .password(Data("known-wrong-password".utf8)),
                knownHost: knownHost
            )
            XCTFail("Expected authentication failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .authenticationFailed)
        }
        await assertNoActiveResources(service)
        print("PASS remote-command-structured-output")
        print("PASS remote-command-non-zero-result")
        print("PASS remote-command-invalid-encoding")
        print("PASS remote-command-output-limit")
        print("PASS remote-command-trust-and-authentication")
    }

    func testTimeoutAndActiveCancellationCleanup() async throws {
        let environment = try RemoteCommandIntegrationEnvironment.load()
        guard let blackholePort = environment.blackholePort else {
            throw XCTSkip("SSH blackhole is not active")
        }
        let service = RemoteCommandService()
        let unavailableHost = environment.host(
            username: "capsule",
            port: environment.unavailablePort
        )
        let transportRequest = try request(
            host: unavailableHost,
            command: "true"
        )
        await assertExecutionError(
            .connectionFailed(.tcp),
            request: transportRequest,
            service: service,
            password: environment.password,
            knownHost: nil
        )
        let blackholeHost = environment.host(
            username: "capsule",
            port: blackholePort
        )
        let timeoutRequest = try request(
            host: blackholeHost,
            command: "true",
            timeoutSeconds: 1
        )
        let timeoutStartedAt = ContinuousClock.now
        await assertExecutionError(
            .operationTimedOut,
            request: timeoutRequest,
            service: service,
            password: environment.password,
            knownHost: nil
        )
        XCTAssertLessThan(timeoutStartedAt.duration(to: .now), .seconds(3))

        let host = environment.host(username: "capsule")
        let presentation = try await captureTrustPresentation(
            service: service,
            host: host,
            password: environment.password
        )
        let cancellationRequest = try request(
            host: host,
            command: "sleep 30",
            timeoutSeconds: 60
        )
        let cancellationKnownHost = knownHost(
            for: host,
            presentation: presentation
        )
        let operation = Task {
            try await service.execute(
                request: cancellationRequest,
                credential: .password(environment.password),
                knownHost: cancellationKnownHost
            )
        }
        try await waitForSession(requestID: cancellationRequest.id, service: service)
        try await Task.sleep(for: .milliseconds(200))
        let activeCancellationActivity = await service.activity()
        XCTAssertEqual(activeCancellationActivity.sessionChannels, 1)
        let cancellationStartedAt = ContinuousClock.now
        await service.cancel(requestID: cancellationRequest.id)
        do {
            _ = try await operation.value
            XCTFail("Expected cancellation")
            return
        } catch {
            XCTAssertEqual(error as? CapsuleError, .operationCancelled)
        }
        let cancellationDuration = cancellationStartedAt.duration(to: .now)
        guard cancellationDuration < .seconds(3) else {
            XCTFail("Cancellation took \(cancellationDuration)")
            return
        }
        await assertNoActiveResources(service)
        print("PASS remote-command-timeout")
        print("PASS remote-command-active-cancellation")
        print("PASS remote-command-terminal-cleanup")
    }

    func testConfirmedControlledAptUpdateSuccessNonZeroAndCancellation() async throws {
        let environment = try RemoteCommandIntegrationEnvironment.load()
        guard environment.aptConfirmation == "controlled-fixture-only" else {
            throw XCTSkip("Controlled apt confirmation marker is absent")
        }
        let service = RemoteCommandService()
        let host = environment.host(username: "root")
        let presentation = try await captureTrustPresentation(
            service: service,
            host: host,
            password: environment.password
        )
        let knownHost = knownHost(for: host, presentation: presentation)

        let successRequest = try request(
            host: host,
            command: "apt update",
            timeoutSeconds: 30
        )
        let success = try await service.execute(
            request: successRequest,
            credential: .password(environment.password),
            knownHost: knownHost
        )
        XCTAssertEqual(success.exitStatus, 0)
        XCTAssertTrue(
            success.standardOutput.contains("Reading package lists")
                || success.standardError.contains("Reading package lists")
        )
        await assertNoActiveResources(service)

        let failureRequest = try request(
            host: host,
            command: "apt update -o Dir::Etc::sourcelist=/opt/capsule-apt/failure.list -o Dir::Etc::sourceparts=-",
            timeoutSeconds: 30
        )
        do {
            _ = try await service.execute(
                request: failureRequest,
                credential: .password(environment.password),
                knownHost: knownHost
            )
            XCTFail("Expected apt failure")
        } catch let CapsuleError.remoteCommandRemoteExit(result) {
            XCTAssertNotEqual(result.exitStatus, 0)
            XCTAssertFalse(result.standardError.isEmpty)
        }
        await assertNoActiveResources(service)

        let cancellationRequest = try request(
            host: host,
            command: "apt update -o APT::Update::Pre-Invoke::='sleep 30'",
            timeoutSeconds: 60
        )
        let operation = Task {
            try await service.execute(
                request: cancellationRequest,
                credential: .password(environment.password),
                knownHost: knownHost
            )
        }
        try await waitForSession(requestID: cancellationRequest.id, service: service)
        try await Task.sleep(for: .milliseconds(200))
        let activeAptActivity = await service.activity()
        XCTAssertEqual(activeAptActivity.sessionChannels, 1)
        let cancellationStartedAt = ContinuousClock.now
        await service.cancel(requestID: cancellationRequest.id)
        do {
            _ = try await operation.value
            XCTFail("Expected apt cancellation")
            return
        } catch {
            XCTAssertEqual(error as? CapsuleError, .operationCancelled)
        }
        let cancellationDuration = cancellationStartedAt.duration(to: .now)
        guard cancellationDuration < .seconds(3) else {
            XCTFail("APT cancellation took \(cancellationDuration)")
            return
        }
        await assertNoActiveResources(service)
        print("PASS remote-command-apt-update-success")
        print("PASS remote-command-apt-update-non-zero")
        print("PASS remote-command-apt-update-cancellation")
    }

    func testUnsavedProtectedKeyPassphraseExecutesAndCleansUp() async throws {
        let environment = try RemoteCommandIntegrationEnvironment.load()
        let service = RemoteCommandService()
        let host = environment.host(username: "capsule")
        let credential = CredentialSecret.privateKey(
            environment.protectedPrivateKey,
            savedPassphrase: nil
        )
        let request = try request(
            host: host,
            command: "printf 'unsaved-passphrase-ok'"
        )

        let presentation: HostKeyPresentation
        do {
            _ = try await service.execute(
                request: request,
                credential: credential,
                unsavedPassphrase: environment.passphrase,
                knownHost: nil
            )
            XCTFail("Expected trust-required error")
            return
        } catch let CapsuleError.trustRequired(value) {
            presentation = value
        }
        await assertNoActiveResources(service)

        let result = try await service.execute(
            request: request,
            credential: credential,
            unsavedPassphrase: environment.passphrase,
            knownHost: knownHost(for: host, presentation: presentation)
        )
        XCTAssertEqual(result.standardOutput, "unsaved-passphrase-ok")
        XCTAssertEqual(result.standardError, "")
        XCTAssertEqual(result.exitStatus, 0)
        await assertNoActiveResources(service)
        print("PASS remote-command-unsaved-passphrase-authentication")
    }

    private func request(
        host: CapsuleCore.Host,
        command: String,
        timeoutSeconds: Int = 8,
        outputPolicy: RemoteCommandOutputPolicy = .standard
    ) throws -> RemoteCommandExecutionRequest {
        try RemoteCommandExecutionRequest(
            host: host,
            command: command,
            displayCommand: command,
            timeoutSeconds: timeoutSeconds,
            outputPolicy: outputPolicy,
            riskLevel: .high,
            allowedEnvironments: [host.environment],
            source: .manual,
            operationSummary: "Controlled integration command",
            requiresElevatedConfirmation: true
        )
    }

    private func captureTrustPresentation(
        service: RemoteCommandService,
        host: CapsuleCore.Host,
        password: Data
    ) async throws -> HostKeyPresentation {
        do {
            _ = try await service.execute(
                request: request(host: host, command: "true"),
                credential: .password(password),
                knownHost: nil
            )
            XCTFail("Expected trust-required error")
            throw CapsuleError.connectionFailed(.knownHost)
        } catch let CapsuleError.trustRequired(presentation) {
            await assertNoActiveResources(service)
            return presentation
        }
    }

    private func knownHost(
        for host: CapsuleCore.Host,
        presentation: HostKeyPresentation
    ) -> KnownHostRecord {
        KnownHostRecord(
            hostID: host.id,
            algorithm: presentation.algorithm,
            openSSHKey: presentation.openSSHKey,
            fingerprint: presentation.fingerprint
        )
    }

    private func assertExecutionError(
        _ expected: CapsuleError,
        request: RemoteCommandExecutionRequest,
        service: RemoteCommandService,
        password: Data,
        knownHost: KnownHostRecord?
    ) async {
        do {
            _ = try await service.execute(
                request: request,
                credential: .password(password),
                knownHost: knownHost
            )
            XCTFail("Expected \(expected)")
        } catch {
            XCTAssertEqual(error as? CapsuleError, expected)
        }
        await assertNoActiveResources(service)
    }

    private func waitForSession(
        requestID: UUID,
        service: RemoteCommandService
    ) async throws {
        for _ in 0..<100 {
            let activity = await service.activity()
            if activity.sessionChannels == 1 { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Session channel did not become active for \(requestID)")
    }

    private func assertNoActiveResources(
        _ service: RemoteCommandService,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 0, file: file, line: line)
        XCTAssertEqual(activity.transportChannels, 0, file: file, line: line)
        XCTAssertEqual(activity.sessionChannels, 0, file: file, line: line)
    }
}

private struct RemoteCommandIntegrationEnvironment {
    let hostname: String
    let port: Int
    let blackholePort: Int?
    let unavailablePort: Int
    let password: Data
    let protectedPrivateKey: Data
    let passphrase: Data
    let aptConfirmation: String?

    static func load() throws -> Self {
        let values = ProcessInfo.processInfo.environment
        guard let hostname = values["CAPSULE_SSH_HOST"],
              let portValue = values["CAPSULE_SSH_PORT"],
              let port = Int(portValue),
              let unavailablePortValue = values["CAPSULE_SSH_UNAVAILABLE_PORT"],
              let unavailablePort = Int(unavailablePortValue),
              let passwordPath = values["CAPSULE_SSH_PASSWORD_PATH"],
              let protectedKeyPath = values["CAPSULE_SSH_PROTECTED_KEY_PATH"],
              let passphrasePath = values["CAPSULE_SSH_PASSPHRASE_PATH"] else {
            throw XCTSkip("Controlled SSH integration environment is not active")
        }
        return Self(
            hostname: hostname,
            port: port,
            blackholePort: values["CAPSULE_SSH_BLACKHOLE_PORT"].flatMap(Int.init),
            unavailablePort: unavailablePort,
            password: try Data(contentsOf: URL(fileURLWithPath: passwordPath)),
            protectedPrivateKey: try Data(
                contentsOf: URL(fileURLWithPath: protectedKeyPath)
            ),
            passphrase: try Data(
                contentsOf: URL(fileURLWithPath: passphrasePath)
            ),
            aptConfirmation: values["CAPSULE_APT_CONFIRMATION"]
        )
    }

    func host(username: String, port: Int? = nil) -> CapsuleCore.Host {
        CapsuleCore.Host(
            name: "Controlled \(username) Host",
            hostname: hostname,
            port: port ?? self.port,
            username: username,
            credentialReferenceID: UUID(),
            environment: .development
        )
    }
}
