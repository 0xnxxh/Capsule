import Foundation
import XCTest
@testable import CapsuleCore

final class SSHTerminalCoordinatorTests: XCTestCase {
    func testExactRequestEventsAndAllowlistedAudit() async throws {
        let fixture = try await TerminalCoordinatorFixture()
        let executor = RecordingTerminalExecutor()
        let coordinator = SSHTerminalCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor.executor
        )

        let stream = try await coordinator.start(request: fixture.request)
        let collector = Task { await collectTerminalCoordinatorEvents(stream) }
        await executor.yield(.state(.active))
        await executor.yield(
            .output(
                SSHTerminalOutputChunk(
                    token: 7,
                    bytes: Data("TERMINAL-TRANSCRIPT-CANARY".utf8)
                )
            )
        )
        await executor.yield(
            .terminated(
                .completed(
                    SSHTerminalResult(
                        requestID: fixture.request.id,
                        exitStatus: 9,
                        terminationReason: .remoteExit,
                        durationMilliseconds: 12
                    )
                )
            )
        )

        let events = await collector.value
        let sentRequest = await executor.lastRequest()
        XCTAssertEqual(sentRequest, fixture.request)
        XCTAssertEqual(events.count, 3)
        guard case .terminated(let outcome) = events.last else {
            XCTFail("Expected coordinated terminal outcome")
            return
        }
        XCTAssertFalse(outcome.auditPersistenceFailed)

        let document = await fixture.store.currentDocument()
        let audits = document.auditRecords.filter {
            [.sshTerminalStarted, .sshTerminalCompleted].contains($0.kind)
        }
        XCTAssertEqual(audits.map(\.kind), [
            .sshTerminalStarted,
            .sshTerminalCompleted
        ])
        let auditText = String(
            decoding: try JSONEncoder.capsule.encode(audits),
            as: UTF8.self
        )
        XCTAssertFalse(auditText.contains("TERMINAL-TRANSCRIPT-CANARY"))
        XCTAssertFalse(auditText.contains(fixture.host.hostname))
        XCTAssertFalse(auditText.contains(fixture.host.username))
        XCTAssertFalse(auditText.contains(fixture.request.credentialReferenceID.uuidString))
        XCTAssertTrue(auditText.contains(fixture.request.id.uuidString))
    }

    func testStaleRequestAndStartAuditFailureBlockExecutor() async throws {
        let fixture = try await TerminalCoordinatorFixture()
        let executor = RecordingTerminalExecutor()
        var changedHost = fixture.host
        changedHost.name = "Changed after Terminal opened"
        try await fixture.store.updateHost(changedHost)
        let staleCoordinator = SSHTerminalCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor.executor
        )

        await assertTerminalCoordinatorError(.terminalSessionRequestStale) {
            _ = try await staleCoordinator.start(request: fixture.request)
        }
        let staleStartCount = await executor.startCount()
        XCTAssertEqual(staleStartCount, 0)

        let blockedStore = ControlledTerminalMetadataStore(
            document: await fixture.store.currentDocument(),
            failAuditWriteNumbers: [1]
        )
        let changedRequest = try SSHTerminalSessionRequest(host: changedHost)
        let blockedCoordinator = SSHTerminalCoordinator(
            store: blockedStore,
            vault: fixture.vault,
            executor: executor.executor
        )
        await assertTerminalCoordinatorError(.storageWriteFailed) {
            _ = try await blockedCoordinator.start(request: changedRequest)
        }
        let blockedStartCount = await executor.startCount()
        XCTAssertEqual(blockedStartCount, 0)
    }

    func testSynchronousExecutorFailureReturnsOutcomeAndAuditWarning() async throws {
        let fixture = try await TerminalCoordinatorFixture()
        let store = ControlledTerminalMetadataStore(
            document: await fixture.store.currentDocument(),
            failAuditWriteNumbers: [2]
        )
        let executor = SSHTerminalExecutor(
            start: { _, _, _, _ in throw CapsuleError.authenticationFailed },
            acknowledgeOutput: { _, _ in },
            sendInput: { _, _ in },
            resize: { _, _ in },
            fail: { _, _ in },
            close: { _ in },
            cancel: { _ in },
            cancelAll: {},
            activity: {
                SSHTerminalActivity(
                    activeOperations: 0,
                    transportChannels: 0,
                    sessionChannels: 0,
                    pendingReads: 0,
                    pendingWrites: 0,
                    peakOperations: 0
                )
            }
        )
        let coordinator = SSHTerminalCoordinator(
            store: store,
            vault: fixture.vault,
            executor: executor
        )

        let stream = try await coordinator.start(request: fixture.request)
        let events = await collectTerminalCoordinatorEvents(stream)

        guard case .terminated(let outcome) = events.last,
              case .failed(let failure) = outcome.terminal else {
            XCTFail("Expected structured synchronous failure")
            return
        }
        XCTAssertEqual(failure.error, .authenticationFailed)
        XCTAssertEqual(failure.failure, .authentication)
        XCTAssertTrue(outcome.auditPersistenceFailed)
    }

    func testUnsavedPassphraseUsesExactRequestWithoutPersistence() async throws {
        let fixture = try await TerminalCoordinatorFixture(
            credentialKind: .privateKeyWithPassphrase
        )
        let executor = RecordingTerminalExecutor()
        let coordinator = SSHTerminalCoordinator(
            store: fixture.store,
            vault: fixture.vault,
            executor: executor.executor
        )
        let passphrase = Data("TERMINAL-PASSPHRASE-CANARY".utf8)

        let stream = try await coordinator.start(
            request: fixture.request,
            unsavedPassphrase: passphrase
        )
        await executor.yield(
            .terminated(
                .completed(
                    SSHTerminalResult(
                        requestID: fixture.request.id,
                        exitStatus: nil,
                        terminationReason: .localClose,
                        durationMilliseconds: 1
                    )
                )
            )
        )
        _ = await collectTerminalCoordinatorEvents(stream)

        let sentPassphrase = await executor.lastPassphrase()
        let sentRequest = await executor.lastRequest()
        XCTAssertEqual(sentPassphrase, passphrase)
        XCTAssertEqual(sentRequest, fixture.request)
        let metadata = try JSONEncoder.capsule.encode(
            await fixture.store.currentDocument()
        )
        XCTAssertFalse(
            String(decoding: metadata, as: UTF8.self)
                .contains("TERMINAL-PASSPHRASE-CANARY")
        )
    }

    func testCancelWaitsForTerminalAuditCompletion() async throws {
        let fixture = try await TerminalCoordinatorFixture()
        let store = BlockingTerminalAuditStore(
            document: await fixture.store.currentDocument()
        )
        let executor = RecordingTerminalExecutor()
        let coordinator = SSHTerminalCoordinator(
            store: store,
            vault: fixture.vault,
            executor: executor.executor
        )
        let stream = try await coordinator.start(request: fixture.request)
        let collector = Task { await collectTerminalCoordinatorEvents(stream) }
        await executor.setCancelOutcome(
            .completed(
                SSHTerminalResult(
                    requestID: fixture.request.id,
                    exitStatus: nil,
                    terminationReason: .localCancel,
                    durationMilliseconds: 4
                )
            )
        )

        let cancellation = Task {
            await coordinator.cancel(requestID: fixture.request.id)
        }
        await store.waitUntilTerminalAuditStarted()
        let activeBeforeAudit = await coordinator.activity()
        XCTAssertEqual(activeBeforeAudit.activeOperations, 1)

        await store.releaseTerminalAudit()
        await cancellation.value
        _ = await collector.value
        let finalActivity = await coordinator.activity()
        let cancelledRequestID = await executor.cancelledRequestID()
        XCTAssertEqual(finalActivity.activeOperations, 0)
        XCTAssertEqual(cancelledRequestID, fixture.request.id)
    }

}

private func collectTerminalCoordinatorEvents(
    _ stream: AsyncStream<SSHTerminalCoordinatorEvent>
) async -> [SSHTerminalCoordinatorEvent] {
    var events: [SSHTerminalCoordinatorEvent] = []
    for await event in stream { events.append(event) }
    return events
}

private actor RecordingTerminalExecutor {
    private var requests: [SSHTerminalSessionRequest] = []
    private var passphrases: [Data?] = []
    private var continuation: AsyncStream<SSHTerminalEvent>.Continuation?
    private var cancelOutcome: SSHTerminalOutcome?
    private var cancelledID: UUID?

    nonisolated var executor: SSHTerminalExecutor {
        SSHTerminalExecutor(
            start: { request, _, passphrase, _ in
                await self.makeStream(request: request, passphrase: passphrase)
            },
            acknowledgeOutput: { _, _ in },
            sendInput: { _, _ in },
            resize: { _, _ in },
            fail: { _, _ in },
            close: { requestID in await self.close(requestID: requestID) },
            cancel: { requestID in await self.cancel(requestID: requestID) },
            cancelAll: { await self.cancelAll() },
            activity: {
                SSHTerminalActivity(
                    activeOperations: 0,
                    transportChannels: 0,
                    sessionChannels: 0,
                    pendingReads: 0,
                    pendingWrites: 0,
                    peakOperations: 1
                )
            }
        )
    }

    func makeStream(
        request: SSHTerminalSessionRequest,
        passphrase: Data?
    ) -> AsyncStream<SSHTerminalEvent> {
        requests.append(request)
        passphrases.append(passphrase)
        let pair = AsyncStream.makeStream(of: SSHTerminalEvent.self)
        continuation = pair.continuation
        return pair.stream
    }

    func yield(_ event: SSHTerminalEvent) {
        continuation?.yield(event)
        if case .terminated = event { continuation?.finish() }
    }

    func setCancelOutcome(_ outcome: SSHTerminalOutcome) {
        cancelOutcome = outcome
    }

    func close(requestID: UUID) { finishCancellation(requestID: requestID) }
    func cancel(requestID: UUID) { finishCancellation(requestID: requestID) }
    func cancelAll() {
        guard let requestID = requests.last?.id else { return }
        finishCancellation(requestID: requestID)
    }

    func finishCancellation(requestID: UUID) {
        cancelledID = requestID
        if let cancelOutcome {
            continuation?.yield(.terminated(cancelOutcome))
            continuation?.finish()
        }
    }

    func startCount() -> Int { requests.count }
    func lastRequest() -> SSHTerminalSessionRequest? { requests.last }
    func lastPassphrase() -> Data? { passphrases.last ?? nil }
    func cancelledRequestID() -> UUID? { cancelledID }
}

private actor ControlledTerminalMetadataStore: SSHTerminalMetadataStoring {
    private var document: MetadataDocument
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
        document.auditRecords.append(record)
    }
}

private actor BlockingTerminalAuditStore: SSHTerminalMetadataStoring {
    private var document: MetadataDocument
    private var auditWriteCount = 0
    private var terminalAuditStarted = false
    private var terminalAuditContinuation: CheckedContinuation<Void, Never>?

    init(document: MetadataDocument) { self.document = document }

    func currentDocument() -> MetadataDocument { document }
    func knownHost(for hostID: UUID) -> KnownHostRecord? {
        document.knownHosts.first { $0.hostID == hostID }
    }
    func appendAudit(_ record: AuditRecord) async throws {
        auditWriteCount += 1
        if auditWriteCount == 2 {
            terminalAuditStarted = true
            await withCheckedContinuation { terminalAuditContinuation = $0 }
        }
        document.auditRecords.append(record)
    }
    func waitUntilTerminalAuditStarted() async {
        while !terminalAuditStarted { await Task.yield() }
    }
    func releaseTerminalAudit() {
        terminalAuditContinuation?.resume()
        terminalAuditContinuation = nil
    }
}

private struct TerminalCoordinatorFixture {
    let store: MetadataStore
    let vault: EncryptedCredentialVault
    let host: CapsuleCore.Host
    let request: SSHTerminalSessionRequest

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
        let secret: CredentialSecret = credentialKind == .password
            ? .password(Data("fixture-password".utf8))
            : .privateKey(Data("fixture-private-key".utf8), savedPassphrase: nil)
        let entry = try await vault.addCredential(
            displayName: "Fixture credential",
            secret: secret
        )
        let reference = CredentialReference(
            kind: credentialKind,
            vaultEntryID: entry.id,
            displayName: entry.displayName
        )
        host = CapsuleCore.Host(
            name: "Fixture Terminal Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: reference.id,
            environment: .development
        )
        try await store.addHost(host, credentialReference: reference)
        request = try SSHTerminalSessionRequest(host: host)
    }
}

private func assertTerminalCoordinatorError(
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
