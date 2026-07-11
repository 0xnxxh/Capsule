import Foundation
import XCTest
@testable import CapsuleCore

final class SSHTerminalIntegrationTests: XCTestCase {
    func testPTYRoundTripResizeUTF8ControlExitAndCleanup() async throws {
        let environment = try SSHTerminalIntegrationEnvironment.load()
        let service = SSHTerminalService()
        let host = environment.host()
        let request = try SSHTerminalSessionRequest(
            host: host,
            initialSize: try TerminalSize(columns: 132, rows: 43),
            connectionTimeoutSeconds: 8
        )
        let presentation = try await captureTrustPresentation(
            service: service,
            request: request,
            password: environment.password
        )
        let knownHost = knownHost(for: host, presentation: presentation)
        let stream = try await service.start(
            request: request,
            credential: .password(environment.password),
            knownHost: knownHost
        )
        let outputRecorder = TerminalOutputRecorder()
        let collector = Task {
            try await collectTerminalSession(
                stream: stream,
                service: service,
                requestID: request.id,
                outputRecorder: outputRecorder
            )
        }

        try await waitForActive(service)
        try await service.sendInput(
            requestID: request.id,
            bytes: Data("printf '__SIZE1_%s' 'DONE__'; stty size\r".utf8)
        )
        try await waitForOutput("__SIZE1_DONE__", recorder: outputRecorder)

        try await service.resize(
            requestID: request.id,
            size: TerminalSize(columns: 101, rows: 37)
        )
        try await service.sendInput(
            requestID: request.id,
            bytes: Data(
                "i=0; while [ \"$(stty size)\" != '37 101' ] && [ \"$i\" -lt 100 ]; do i=$((i+1)); sleep 0.02; done; printf '__SIZE2_%s' 'DONE__'; stty size\r".utf8
            )
        )

        let utf8 = "split-雪"
        let prefix = Data("printf '__UTF8_%s' 'DONE__'; printf '".utf8)
        try await service.sendInput(requestID: request.id, bytes: prefix)
        let utf8Bytes = Array(utf8.utf8)
        try await service.sendInput(
            requestID: request.id,
            bytes: Data(utf8Bytes.prefix(utf8Bytes.count - 1))
        )
        try await service.sendInput(
            requestID: request.id,
            bytes: Data(utf8Bytes.suffix(1))
        )
        try await service.sendInput(
            requestID: request.id,
            bytes: Data("\\033[31mRED\\033[0m'; printf '__DONE__'; exit 7\r".utf8)
        )

        let collected = try await collector.value
        XCTAssertTrue(collected.states.contains(.allocatingPTY))
        XCTAssertTrue(collected.states.contains(.active))
        XCTAssertTrue(collected.output.contains("__SIZE1_DONE__43 132"))
        XCTAssertTrue(
            collected.output.contains("__SIZE2_DONE__37 101"),
            collected.output
        )
        XCTAssertTrue(collected.output.contains("__UTF8_DONE__\(utf8)"))
        XCTAssertTrue(collected.output.contains("\u{001B}[31mRED\u{001B}[0m"))
        guard case .completed(let result) = collected.outcome else {
            XCTFail("Expected remote exit result")
            return
        }
        XCTAssertEqual(result.requestID, request.id)
        XCTAssertEqual(result.exitStatus, 7)
        XCTAssertEqual(result.terminationReason, .remoteExit)
        XCTAssertGreaterThan(result.durationMilliseconds, 0)
        await assertNoActiveResources(service)
        print("PASS terminal-pty-shell-round-trip")
        print("PASS terminal-initial-and-resize-size")
        print("PASS terminal-utf8-control-byte-stream")
        print("PASS terminal-remote-exit-cleanup")
    }

    func testTrustAuthenticationTransportAndCancellationCleanup() async throws {
        let environment = try SSHTerminalIntegrationEnvironment.load()
        let service = SSHTerminalService()
        let host = environment.host()
        let request = try SSHTerminalSessionRequest(
            host: host,
            connectionTimeoutSeconds: 8
        )
        let presentation = try await captureTrustPresentation(
            service: service,
            request: request,
            password: environment.password
        )
        let knownHost = knownHost(for: host, presentation: presentation)

        let authStream = try await service.start(
            request: try SSHTerminalSessionRequest(host: host),
            credential: .password(Data("known-wrong-password".utf8)),
            knownHost: knownHost
        )
        let auth = try await collectTerminalSession(
            stream: authStream,
            service: service,
            requestID: nil
        )
        guard case .failed(let authFailure) = auth.outcome else {
            XCTFail("Expected authentication failure")
            return
        }
        XCTAssertEqual(authFailure.failure, .authentication)
        XCTAssertEqual(authFailure.error, .authenticationFailed)
        await assertNoActiveResources(service)

        let unavailable = environment.host(port: environment.unavailablePort)
        let transportStream = try await service.start(
            request: try SSHTerminalSessionRequest(
                host: unavailable,
                connectionTimeoutSeconds: 1
            ),
            credential: .password(environment.password),
            knownHost: nil
        )
        let transport = try await collectTerminalSession(
            stream: transportStream,
            service: service,
            requestID: nil
        )
        guard case .failed(let transportFailure) = transport.outcome else {
            XCTFail("Expected transport failure")
            return
        }
        XCTAssertEqual(transportFailure.failure, .transport)
        XCTAssertEqual(transportFailure.error, .connectionFailed(.tcp))
        await assertNoActiveResources(service)

        let cancelRequest = try SSHTerminalSessionRequest(host: host)
        let cancelStream = try await service.start(
            request: cancelRequest,
            credential: .password(environment.password),
            knownHost: knownHost
        )
        let collector = Task {
            try await collectTerminalSession(
                stream: cancelStream,
                service: service,
                requestID: cancelRequest.id
            )
        }
        try await waitForActive(service)
        await service.cancel(requestID: cancelRequest.id)
        let cancelled = try await collector.value
        guard case .completed(let cancelResult) = cancelled.outcome else {
            XCTFail("Expected local cancel result, got \(cancelled.outcome)")
            return
        }
        XCTAssertEqual(cancelResult.terminationReason, .localCancel)
        await assertNoActiveResources(service)
        print("PASS terminal-trust-auth-transport")
        print("PASS terminal-active-cancellation-cleanup")
    }

    func testUnsavedProtectedKeyPassphraseResumesSameRequest() async throws {
        let environment = try SSHTerminalIntegrationEnvironment.load()
        let service = SSHTerminalService()
        let host = environment.host()
        let request = try SSHTerminalSessionRequest(
            host: host,
            connectionTimeoutSeconds: 8
        )
        let credential = CredentialSecret.privateKey(
            environment.protectedPrivateKey,
            savedPassphrase: nil
        )

        let trustStream = try await service.start(
            request: request,
            credential: credential,
            unsavedPassphrase: environment.passphrase,
            knownHost: nil
        )
        let trust = try await collectTerminalSession(
            stream: trustStream,
            service: service,
            requestID: nil
        )
        guard case .failed(let trustFailure) = trust.outcome,
              case .trustRequired(let presentation) = trustFailure.error else {
            XCTFail("Expected trust-required failure")
            return
        }
        XCTAssertEqual(trustFailure.requestID, request.id)
        await assertNoActiveResources(service)

        let stream = try await service.start(
            request: request,
            credential: credential,
            unsavedPassphrase: environment.passphrase,
            knownHost: knownHost(for: host, presentation: presentation)
        )
        let collector = Task {
            try await collectTerminalSession(
                stream: stream,
                service: service,
                requestID: request.id
            )
        }
        try await waitForActive(service)
        try await service.sendInput(
            requestID: request.id,
            bytes: Data("printf '__PASSPHRASE_OK__'; exit 0\r".utf8)
        )

        let result = try await collector.value
        XCTAssertTrue(result.output.contains("__PASSPHRASE_OK__"))
        guard case .completed(let completion) = result.outcome else {
            XCTFail("Expected protected-key terminal completion")
            return
        }
        XCTAssertEqual(completion.requestID, request.id)
        XCTAssertEqual(completion.exitStatus, 0)
        XCTAssertEqual(completion.terminationReason, .remoteExit)
        await assertNoActiveResources(service)
        print("PASS terminal-unsaved-passphrase-same-request")
    }

    private func captureTrustPresentation(
        service: SSHTerminalService,
        request: SSHTerminalSessionRequest,
        password: Data
    ) async throws -> HostKeyPresentation {
        let stream = try await service.start(
            request: request,
            credential: .password(password),
            knownHost: nil
        )
        let result = try await collectTerminalSession(
            stream: stream,
            service: service,
            requestID: nil
        )
        guard case .failed(let failure) = result.outcome,
              case .trustRequired(let presentation) = failure.error else {
            XCTFail("Expected trust-required failure")
            throw CapsuleError.connectionFailed(.knownHost)
        }
        XCTAssertEqual(failure.failure, .trust)
        XCTAssertTrue(result.states.contains(.awaitingTrust))
        await assertNoActiveResources(service)
        return presentation
    }

    private func waitForActive(_ service: SSHTerminalService) async throws {
        for _ in 0..<200 {
            let activity = await service.activity()
            if activity.sessionChannels == 1, activity.pendingReads == 1 { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CapsuleError.terminalSessionNotActive
    }

    private func waitForOutput(
        _ marker: String,
        recorder: TerminalOutputRecorder
    ) async throws {
        for _ in 0..<200 {
            if await recorder.contains(marker) { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CapsuleError.operationTimedOut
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

    private func assertNoActiveResources(
        _ service: SSHTerminalService,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 0, file: file, line: line)
        XCTAssertEqual(activity.transportChannels, 0, file: file, line: line)
        XCTAssertEqual(activity.sessionChannels, 0, file: file, line: line)
        XCTAssertEqual(activity.pendingReads, 0, file: file, line: line)
        XCTAssertEqual(activity.pendingWrites, 0, file: file, line: line)
    }
}

struct CollectedTerminalSession: Sendable {
    let states: [SSHTerminalState]
    let output: String
    let outcome: SSHTerminalOutcome
}

actor TerminalOutputRecorder {
    private var bytes = Data()

    func append(_ value: Data) {
        bytes.append(value)
    }

    func contains(_ marker: String) -> Bool {
        String(decoding: bytes, as: UTF8.self).contains(marker)
    }

    func byteCount() -> Int {
        bytes.count
    }
}

func collectTerminalSession(
    stream: AsyncStream<SSHTerminalEvent>,
    service: SSHTerminalService,
    requestID: UUID?,
    outputRecorder: TerminalOutputRecorder? = nil,
    firstAcknowledgementDelay: Duration? = nil
) async throws -> CollectedTerminalSession {
    var states: [SSHTerminalState] = []
    var bytes = Data()
    var outcome: SSHTerminalOutcome?
    var shouldDelayAcknowledgement = firstAcknowledgementDelay != nil
    for await event in stream {
        switch event {
        case .state(let state):
            states.append(state)
        case .output(let chunk):
            bytes.append(chunk.bytes)
            await outputRecorder?.append(chunk.bytes)
            if let requestID {
                if shouldDelayAcknowledgement,
                   let firstAcknowledgementDelay {
                    shouldDelayAcknowledgement = false
                    try await Task.sleep(for: firstAcknowledgementDelay)
                }
                try await service.acknowledgeOutput(
                    requestID: requestID,
                    token: chunk.token
                )
            }
        case .terminated(let value):
            outcome = value
        }
    }
    guard let outcome else { throw CapsuleError.connectionFailed(.transport) }
    return CollectedTerminalSession(
        states: states,
        output: String(decoding: bytes, as: UTF8.self),
        outcome: outcome
    )
}

struct SSHTerminalIntegrationEnvironment {
    let hostname: String
    let port: Int
    let blackholePort: Int?
    let rejectedPTYPort: Int?
    let unavailablePort: Int
    let containerName: String?
    let password: Data
    let protectedPrivateKey: Data
    let passphrase: Data

    static func load() throws -> Self {
        let values = ProcessInfo.processInfo.environment
        guard let hostname = values["CAPSULE_SSH_HOST"],
              let portValue = values["CAPSULE_SSH_PORT"],
              let port = Int(portValue),
              let unavailableValue = values["CAPSULE_SSH_UNAVAILABLE_PORT"],
              let unavailablePort = Int(unavailableValue),
              let passwordPath = values["CAPSULE_SSH_PASSWORD_PATH"],
              let protectedKeyPath = values["CAPSULE_SSH_PROTECTED_KEY_PATH"],
              let passphrasePath = values["CAPSULE_SSH_PASSPHRASE_PATH"] else {
            throw XCTSkip("Controlled SSH integration environment is not active")
        }
        return Self(
            hostname: hostname,
            port: port,
            blackholePort: values["CAPSULE_SSH_BLACKHOLE_PORT"].flatMap(Int.init),
            rejectedPTYPort: values["CAPSULE_SSH_REJECTED_PTY_PORT"].flatMap(Int.init),
            unavailablePort: unavailablePort,
            containerName: values["CAPSULE_SSH_CONTAINER_NAME"],
            password: try Data(contentsOf: URL(fileURLWithPath: passwordPath)),
            protectedPrivateKey: try Data(
                contentsOf: URL(fileURLWithPath: protectedKeyPath)
            ),
            passphrase: try Data(
                contentsOf: URL(fileURLWithPath: passphrasePath)
            )
        )
    }

    func host(port: Int? = nil) -> CapsuleCore.Host {
        CapsuleCore.Host(
            name: "Controlled Terminal Host",
            hostname: hostname,
            port: port ?? self.port,
            username: "capsule",
            credentialReferenceID: UUID(),
            environment: .development
        )
    }
}
