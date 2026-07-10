import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteCommandCoordinatorTests: XCTestCase {
    func testConfirmedRequestIsSentUnchangedAndAuditIsRedacted() async throws {
        let fixture = try await CoordinatorFixture()
        let executor = RecordingRemoteCommandExecutor(
            result: .success(
                RemoteCommandResult(
                    requestID: fixture.request.id,
                    standardOutput: "ok\n",
                    standardError: "",
                    exitStatus: 0,
                    durationMilliseconds: 12
                )
            )
        )
        let coordinator = RemoteCommandCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )

        let outcome = try await coordinator.execute(
            request: fixture.request,
            confirmation: RemoteCommandConfirmation(
                previewConfirmed: true,
                elevatedConfirmed: true
            )
        )

        XCTAssertEqual(
            outcome,
            RemoteCommandExecutionOutcome(
                terminal: .succeeded(
                    RemoteCommandResult(
                        requestID: fixture.request.id,
                        standardOutput: "ok\n",
                        standardError: "",
                        exitStatus: 0,
                        durationMilliseconds: 12
                    )
                ),
                auditPersistenceFailed: false
            )
        )
        let sentRequest = await executor.lastRequest()
        XCTAssertEqual(sentRequest, fixture.request)
        let document = await fixture.store.currentDocument()
        let commandAudits = document.auditRecords.filter {
            [.remoteCommandStarted, .remoteCommandSucceeded].contains($0.kind)
        }
        XCTAssertEqual(commandAudits.map(\.kind), [
            .remoteCommandStarted,
            .remoteCommandSucceeded
        ])
        let auditText = try String(
            decoding: JSONEncoder.capsule.encode(commandAudits),
            as: UTF8.self
        )
        XCTAssertFalse(auditText.contains("EXECUTION-SECRET-CANARY"))
        XCTAssertFalse(auditText.contains(fixture.request.command))
        XCTAssertTrue(auditText.contains(fixture.snippetID.uuidString))
    }

    func testMissingConfirmationBlocksBeforeCredentialOrAuditOrExecution() async throws {
        let fixture = try await CoordinatorFixture()
        let executor = RecordingRemoteCommandExecutor(
            result: .failure(.authenticationFailed)
        )
        let coordinator = RemoteCommandCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )

        await assertCoordinatorError(.remoteCommandConfirmationRequired) {
            _ = try await coordinator.execute(
                request: fixture.request,
                confirmation: RemoteCommandConfirmation(
                    previewConfirmed: true,
                    elevatedConfirmed: false
                )
            )
        }

        let executeCount = await executor.executeCount()
        XCTAssertEqual(executeCount, 0)
        let document = await fixture.store.currentDocument()
        XCTAssertFalse(document.auditRecords.contains {
            $0.kind == .remoteCommandStarted
        })
    }

    func testHostEnvironmentAndHostMutationAreRevalidatedBeforeExecution() async throws {
        let fixture = try await CoordinatorFixture()
        let executor = RecordingRemoteCommandExecutor(
            result: .failure(.authenticationFailed)
        )
        let coordinator = RemoteCommandCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )
        var changedEnvironment = fixture.host
        changedEnvironment.environment = .production
        try await fixture.store.updateHost(changedEnvironment)

        await assertCoordinatorError(.remoteCommandEnvironmentBlocked) {
            _ = try await coordinator.execute(
                request: fixture.request,
                confirmation: .approved
            )
        }

        changedEnvironment.environment = fixture.host.environment
        changedEnvironment.name = "Changed after preview"
        try await fixture.store.updateHost(changedEnvironment)
        await assertCoordinatorError(.remoteCommandRequestStale) {
            _ = try await coordinator.execute(
                request: fixture.request,
                confirmation: .approved
            )
        }
        let executeCount = await executor.executeCount()
        XCTAssertEqual(executeCount, 0)
    }

    func testStartAuditFailureBlocksRemoteExecution() async throws {
        let fixture = try await CoordinatorFixture()
        let store = ControlledRemoteCommandStore(
            document: await fixture.store.currentDocument(),
            failAuditWriteNumbers: [1]
        )
        let executor = RecordingRemoteCommandExecutor(
            result: .failure(.authenticationFailed)
        )
        let coordinator = RemoteCommandCoordinator(
            store: store,
            vault: fixture.vault,
            executor: executor
        )

        await assertCoordinatorError(.storageWriteFailed) {
            _ = try await coordinator.execute(
                request: fixture.request,
                confirmation: .approved
            )
        }

        let executeCount = await executor.executeCount()
        XCTAssertEqual(executeCount, 0)
    }

    func testTerminalAuditFailurePreservesSuccessfulRemoteOutcome() async throws {
        let fixture = try await CoordinatorFixture()
        let store = ControlledRemoteCommandStore(
            document: await fixture.store.currentDocument(),
            failAuditWriteNumbers: [2]
        )
        let result = RemoteCommandResult(
            requestID: fixture.request.id,
            standardOutput: "completed",
            standardError: "",
            exitStatus: 0,
            durationMilliseconds: 7
        )
        let executor = RecordingRemoteCommandExecutor(result: .success(result))
        let coordinator = RemoteCommandCoordinator(
            store: store,
            vault: fixture.vault,
            executor: executor
        )

        let outcome = try await coordinator.execute(
            request: fixture.request,
            confirmation: .approved
        )

        XCTAssertEqual(outcome.terminal, .succeeded(result))
        XCTAssertTrue(outcome.auditPersistenceFailed)
    }

    func testNonZeroExitRemainsStructuredAndRecordsGenericFailureCode() async throws {
        let fixture = try await CoordinatorFixture()
        let result = RemoteCommandResult(
            requestID: fixture.request.id,
            standardOutput: "partial",
            standardError: "failed",
            exitStatus: 23,
            durationMilliseconds: 9
        )
        let executor = RecordingRemoteCommandExecutor(
            result: .failure(.remoteCommandRemoteExit(result))
        )
        let coordinator = RemoteCommandCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )

        let outcome = try await coordinator.execute(
            request: fixture.request,
            confirmation: .approved
        )

        XCTAssertEqual(outcome.terminal, .failed(.remoteCommandRemoteExit(result)))
        XCTAssertFalse(outcome.auditPersistenceFailed)
        let document = await fixture.store.currentDocument()
        let audit = try XCTUnwrap(document.auditRecords.last)
        XCTAssertEqual(audit.kind, .remoteCommandFailed)
        XCTAssertEqual(audit.outcome, .failure)
        XCTAssertEqual(audit.details["failureCode"], "remote_command_remote_exit")
        XCTAssertEqual(audit.details["exitStatus"], "23")
        XCTAssertEqual(audit.details["durationMilliseconds"], "9")
        XCTAssertFalse(audit.details.values.contains("partial"))
        XCTAssertFalse(audit.details.values.contains("failed"))
    }

    func testTimeoutAuditIncludesGenericFailureAndDuration() async throws {
        let fixture = try await CoordinatorFixture()
        let executor = RecordingRemoteCommandExecutor(
            result: .failure(.operationTimedOut)
        )
        let coordinator = RemoteCommandCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )

        _ = try await coordinator.execute(
            request: fixture.request,
            confirmation: .approved
        )

        let document = await fixture.store.currentDocument()
        let audit = try XCTUnwrap(document.auditRecords.last)
        XCTAssertEqual(audit.details["failureCode"], "operation_timed_out")
        XCTAssertNotNil(Int(audit.details["durationMilliseconds"] ?? ""))
    }

    func testUnsavedPrivateKeyPassphraseIsForwardedWithoutPersistence() async throws {
        let fixture = try await CoordinatorFixture(credentialKind: .privateKeyWithPassphrase)
        let result = RemoteCommandResult(
            requestID: fixture.request.id,
            standardOutput: "ok",
            standardError: "",
            exitStatus: 0,
            durationMilliseconds: 1
        )
        let executor = RecordingRemoteCommandExecutor(result: .success(result))
        let coordinator = RemoteCommandCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor
        )

        _ = try await coordinator.execute(
            request: fixture.request,
            confirmation: .approved,
            unsavedPassphrase: Data("ONE-TIME-PASSPHRASE-CANARY".utf8)
        )

        let passphrase = await executor.lastUnsavedPassphrase()
        XCTAssertEqual(
            passphrase,
            Data("ONE-TIME-PASSPHRASE-CANARY".utf8)
        )
        let document = await fixture.store.currentDocument()
        let encoded = try JSONEncoder.capsule.encode(document)
        XCTAssertFalse(
            String(decoding: encoded, as: UTF8.self)
                .contains("ONE-TIME-PASSPHRASE-CANARY")
        )
    }

    func testCancelAllWaitsForTerminalAuditCompletion() async throws {
        let fixture = try await CoordinatorFixture()
        let store = BlockingTerminalAuditStore(
            document: await fixture.store.currentDocument()
        )
        let executor = CancellableRemoteCommandExecutor()
        let coordinator = RemoteCommandCoordinator(
            store: store,
            vault: fixture.vault,
            executor: executor
        )
        let execution = Task {
            try await coordinator.execute(
                request: fixture.request,
                confirmation: .approved
            )
        }
        await executor.waitUntilStarted()
        let completion = CompletionFlag()
        let cancellation = Task {
            await coordinator.cancelAll()
            await completion.markComplete()
        }

        await store.waitUntilTerminalAuditStarted()
        var isComplete = await completion.isComplete()
        XCTAssertFalse(isComplete)
        await store.releaseTerminalAudit()
        await cancellation.value
        isComplete = await completion.isComplete()
        XCTAssertTrue(isComplete)

        let outcome = try await execution.value
        XCTAssertEqual(outcome.terminal, .failed(.operationCancelled))
        XCTAssertFalse(outcome.auditPersistenceFailed)
    }
}

private extension RemoteCommandConfirmation {
    static let approved = RemoteCommandConfirmation(
        previewConfirmed: true,
        elevatedConfirmed: true
    )
}

private actor RecordingRemoteCommandExecutor: RemoteCommandExecuting {
    private let result: Result<RemoteCommandResult, CapsuleError>
    private var requests: [RemoteCommandExecutionRequest] = []
    private var passphrases: [Data?] = []

    init(result: Result<RemoteCommandResult, CapsuleError>) {
        self.result = result
    }

    func execute(
        request: RemoteCommandExecutionRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteCommandResult {
        requests.append(request)
        passphrases.append(unsavedPassphrase)
        return try result.get()
    }

    func cancel(requestID: UUID) async {}
    func cancelAll() async {}

    func activity() async -> RemoteCommandActivity {
        RemoteCommandActivity(
            activeOperations: 0,
            transportChannels: 0,
            sessionChannels: 0,
            peakOperations: requests.isEmpty ? 0 : 1
        )
    }

    func lastRequest() -> RemoteCommandExecutionRequest? { requests.last }
    func executeCount() -> Int { requests.count }
    func lastUnsavedPassphrase() -> Data? { passphrases.last ?? nil }
}

private actor ControlledRemoteCommandStore: RemoteCommandMetadataStoring {
    private let document: MetadataDocument
    private let failAuditWriteNumbers: Set<Int>
    private var auditWriteCount = 0

    init(document: MetadataDocument, failAuditWriteNumbers: Set<Int>) {
        self.document = document
        self.failAuditWriteNumbers = failAuditWriteNumbers
    }

    func currentDocument() -> MetadataDocument { document }

    func knownHost(for hostID: UUID) -> KnownHostRecord? {
        document.knownHosts.first { $0.hostID == hostID }
    }

    func appendAudit(_ record: AuditRecord) throws {
        auditWriteCount += 1
        if failAuditWriteNumbers.contains(auditWriteCount) {
            throw CapsuleError.storageWriteFailed
        }
    }
}

private actor BlockingTerminalAuditStore: RemoteCommandMetadataStoring {
    private let document: MetadataDocument
    private var auditCount = 0
    private var terminalAuditStarted = false
    private var releaseContinuation: CheckedContinuation<Void, Never>?

    init(document: MetadataDocument) {
        self.document = document
    }

    func currentDocument() -> MetadataDocument { document }

    func knownHost(for hostID: UUID) -> KnownHostRecord? {
        document.knownHosts.first { $0.hostID == hostID }
    }

    func appendAudit(_ record: AuditRecord) async throws {
        auditCount += 1
        guard auditCount == 2 else { return }
        terminalAuditStarted = true
        await withCheckedContinuation { releaseContinuation = $0 }
    }

    func waitUntilTerminalAuditStarted() async {
        while !terminalAuditStarted { await Task.yield() }
    }

    func releaseTerminalAudit() {
        releaseContinuation?.resume()
        releaseContinuation = nil
    }
}

private actor CancellableRemoteCommandExecutor: RemoteCommandExecuting {
    private var started = false
    private var continuation: CheckedContinuation<Void, Never>?

    func execute(
        request: RemoteCommandExecutionRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteCommandResult {
        started = true
        await withCheckedContinuation { continuation = $0 }
        throw CapsuleError.operationCancelled
    }

    func cancel(requestID: UUID) async { release() }
    func cancelAll() async { release() }

    func activity() async -> RemoteCommandActivity {
        RemoteCommandActivity(
            activeOperations: started && continuation != nil ? 1 : 0,
            transportChannels: 0,
            sessionChannels: 0,
            peakOperations: started ? 1 : 0
        )
    }

    func waitUntilStarted() async {
        while !started { await Task.yield() }
    }

    private func release() {
        continuation?.resume()
        continuation = nil
    }
}

private actor CompletionFlag {
    private var complete = false

    func markComplete() { complete = true }
    func isComplete() -> Bool { complete }
}

private struct CoordinatorFixture {
    let store: MetadataStore
    let vault: EncryptedCredentialVault
    let host: CapsuleCore.Host
    let request: RemoteCommandExecutionRequest
    let snippetID: UUID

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
            .privateKey(
                Data("fixture-private-key".utf8),
                savedPassphrase: nil
            )
        }
        let credential = try await vault.addCredential(
            displayName: "Fixture credential",
            secret: secret
        )
        let reference = CredentialReference(
            kind: credentialKind,
            vaultEntryID: credential.id,
            displayName: credential.displayName
        )
        host = Host(
            name: "Fixture Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: reference.id,
            environment: .development
        )
        try await store.addHost(host, credentialReference: reference)
        snippetID = UUID()
        request = try RemoteCommandExecutionRequest(
            host: host,
            command: "printf '%s' 'EXECUTION-SECRET-CANARY'",
            displayCommand: "printf '%s' '[REDACTED]'",
            timeoutSeconds: 30,
            outputPolicy: .standard,
            riskLevel: .high,
            allowedEnvironments: [.development],
            source: .snippet(snippetID),
            operationSummary: "Controlled secret operation",
            requiresElevatedConfirmation: true
        )
    }
}

private func assertCoordinatorError(
    _ expected: CapsuleError,
    operation: () async throws -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        try await operation()
        XCTFail("Expected \(expected)", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? CapsuleError, expected, file: file, line: line)
    }
}
