import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

@MainActor
final class AppModelTerminalTests: XCTestCase {
    func testTrustResumeKeepsExactTerminalRequest() async throws {
        let fixture = try await AppModelTerminalFixture()
        let request = try SSHTerminalSessionRequest(host: fixture.firstHost)
        fixture.model.terminalPresentation = TerminalPresentation(request: request)

        await fixture.model.startTerminal(
            request: request,
            unsavedPassphrase: nil
        )
        await fixture.executor.waitForStartCount(1)
        await fixture.executor.yieldFailure(
            SSHTerminalFailureResult(
                requestID: request.id,
                failure: .trust,
                error: .trustRequired(.fixture),
                exitStatus: nil,
                terminationReason: .failed(.trust),
                durationMilliseconds: 1
            )
        )
        try await waitUntil {
            fixture.model.pendingTrust?.terminalRequest == request
        }
        XCTAssertEqual(
            fixture.model.terminalSecurityPrompt,
            .trust(request.id)
        )

        await fixture.model.acceptPendingTrust()
        await fixture.executor.waitForStartCount(2)

        let requests = await fixture.executor.requests()
        XCTAssertEqual(requests, [request, request])
        XCTAssertEqual(fixture.model.terminalPresentation?.request, request)
        await fixture.finishActiveTerminal(requestID: request.id)
    }

    func testPassphraseResumeKeepsExactTerminalRequest() async throws {
        let fixture = try await AppModelTerminalFixture(
            credentialKind: .privateKeyWithPassphrase
        )
        let request = try SSHTerminalSessionRequest(host: fixture.firstHost)
        fixture.model.terminalPresentation = TerminalPresentation(request: request)

        await fixture.model.startTerminal(
            request: request,
            unsavedPassphrase: nil
        )

        XCTAssertEqual(
            fixture.model.pendingPassphrase,
            .terminal(request)
        )
        XCTAssertEqual(
            fixture.model.terminalSecurityPrompt,
            .passphrase(request.id)
        )
        await fixture.model.startTerminal(
            request: request,
            unsavedPassphrase: "one-time-passphrase"
        )
        await fixture.executor.waitForStartCount(1)

        let requests = await fixture.executor.requests()
        let passphrases = await fixture.executor.passphrases()
        XCTAssertEqual(requests, [request])
        XCTAssertEqual(passphrases, [Data("one-time-passphrase".utf8)])
        await fixture.finishActiveTerminal(requestID: request.id)
    }

    func testTrustAcceptanceTransitionsToSecondPassphrasePrompt() async throws {
        let fixture = try await AppModelTerminalFixture(
            credentialKind: .privateKeyWithPassphrase
        )
        let request = try SSHTerminalSessionRequest(host: fixture.firstHost)
        fixture.model.terminalPresentation = TerminalPresentation(request: request)

        await fixture.model.startTerminal(
            request: request,
            unsavedPassphrase: "one-time-passphrase"
        )
        await fixture.executor.waitForStartCount(1)
        await fixture.executor.yieldFailure(
            SSHTerminalFailureResult(
                requestID: request.id,
                failure: .trust,
                error: .trustRequired(.fixture),
                exitStatus: nil,
                terminationReason: .failed(.trust),
                durationMilliseconds: 1
            )
        )
        try await waitUntil {
            fixture.model.terminalSecurityPrompt == .trust(request.id)
        }

        await fixture.model.acceptPendingTrust()
        try await waitUntil {
            fixture.model.terminalSecurityPrompt == .passphrase(request.id)
        }

        XCTAssertEqual(fixture.model.pendingPassphrase, .terminal(request))
        let requestsBeforePassphrase = await fixture.executor.requests()
        XCTAssertEqual(requestsBeforePassphrase, [request])

        await fixture.model.startTerminal(
            request: request,
            unsavedPassphrase: "one-time-passphrase"
        )
        await fixture.executor.waitForStartCount(2)
        XCTAssertNil(fixture.model.terminalSecurityPrompt)
        let requestsAfterPassphrase = await fixture.executor.requests()
        XCTAssertEqual(requestsAfterPassphrase, [request, request])
        await fixture.finishActiveTerminal(requestID: request.id)
    }

    func testHostSelectionWaitsForTerminalAuditCleanup() async throws {
        let blocker = TerminalAuditBlocker()
        let fixture = try await AppModelTerminalFixture(auditBlocker: blocker)
        let request = try SSHTerminalSessionRequest(host: fixture.firstHost)
        fixture.model.selectedHostID = fixture.firstHost.id
        fixture.model.terminalPresentation = TerminalPresentation(request: request)
        await fixture.model.startTerminal(
            request: request,
            unsavedPassphrase: nil
        )
        await fixture.executor.waitForStartCount(1)
        await fixture.executor.setCancellationOutcome(requestID: request.id)

        let selection = Task {
            await fixture.model.selectHost(fixture.secondHost.id)
        }
        await blocker.waitUntilBlocked()

        XCTAssertEqual(fixture.model.selectedHostID, fixture.firstHost.id)
        await blocker.release()
        await selection.value
        XCTAssertEqual(fixture.model.selectedHostID, fixture.secondHost.id)
        XCTAssertNil(fixture.model.terminalPresentation)
        let activity = await fixture.model.terminalCoordinator.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    private func waitUntil(
        _ predicate: @escaping @MainActor () -> Bool
    ) async throws {
        for _ in 0..<300 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CapsuleError.operationTimedOut
    }
}

private actor AppModelTerminalExecutor {
    private var capturedRequests: [SSHTerminalSessionRequest] = []
    private var capturedPassphrases: [Data?] = []
    private var continuation: AsyncStream<SSHTerminalEvent>.Continuation?
    private var cancellationOutcome: SSHTerminalOutcome?

    nonisolated var value: SSHTerminalExecutor {
        SSHTerminalExecutor(
            start: { request, _, passphrase, _ in
                await self.start(request: request, passphrase: passphrase)
            },
            acknowledgeOutput: { _, _ in },
            sendInput: { _, _ in },
            resize: { _, _ in },
            fail: { requestID, error in
                await self.fail(requestID: requestID, error: error)
            },
            close: { requestID in await self.cancel(requestID: requestID) },
            cancel: { requestID in await self.cancel(requestID: requestID) },
            cancelAll: { await self.cancelAll() },
            activity: {
                let peakOperations = await self.peakOperations()
                return SSHTerminalActivity(
                    activeOperations: 0,
                    transportChannels: 0,
                    sessionChannels: 0,
                    pendingReads: 0,
                    pendingWrites: 0,
                    peakOperations: peakOperations
                )
            }
        )
    }

    func start(
        request: SSHTerminalSessionRequest,
        passphrase: Data?
    ) -> AsyncStream<SSHTerminalEvent> {
        capturedRequests.append(request)
        capturedPassphrases.append(passphrase)
        let pair = AsyncStream.makeStream(of: SSHTerminalEvent.self)
        continuation = pair.continuation
        return pair.stream
    }

    func yield(_ outcome: SSHTerminalOutcome) {
        continuation?.yield(.terminated(outcome))
        continuation?.finish()
    }

    func yieldFailure(_ failure: SSHTerminalFailureResult) {
        yield(.failed(failure))
    }

    func setCancellationOutcome(requestID: UUID) {
        cancellationOutcome = .completed(
            SSHTerminalResult(
                requestID: requestID,
                exitStatus: nil,
                terminationReason: .localCancel,
                durationMilliseconds: 3
            )
        )
    }

    func cancel(requestID: UUID) {
        guard let cancellationOutcome else { return }
        yield(cancellationOutcome)
    }

    func cancelAll() {
        guard let requestID = capturedRequests.last?.id else { return }
        cancel(requestID: requestID)
    }

    func fail(requestID: UUID, error: CapsuleError) {
        let failure = SSHTerminalFailure.emulation
        yield(
            .failed(
                SSHTerminalFailureResult(
                    requestID: requestID,
                    failure: failure,
                    error: error,
                    exitStatus: nil,
                    terminationReason: .failed(failure),
                    durationMilliseconds: 1
                )
            )
        )
    }

    func waitForStartCount(_ count: Int) async {
        while capturedRequests.count < count { await Task.yield() }
    }

    func requests() -> [SSHTerminalSessionRequest] { capturedRequests }
    func passphrases() -> [Data?] { capturedPassphrases }
    func peakOperations() -> Int { capturedRequests.isEmpty ? 0 : 1 }
}

private actor TerminalAuditBlocker: SSHTerminalMetadataStoring {
    private var store: MetadataStore?
    private var terminalAuditCount = 0
    private var blocked = false
    private var continuation: CheckedContinuation<Void, Never>?

    func install(_ store: MetadataStore) { self.store = store }

    func currentDocument() async -> MetadataDocument {
        await store?.currentDocument() ?? MetadataDocument()
    }

    func knownHost(for hostID: UUID) async -> KnownHostRecord? {
        guard let store else { return nil }
        return await store.knownHost(for: hostID)
    }

    func appendAudit(_ record: AuditRecord) async throws {
        if [.sshTerminalCompleted, .sshTerminalFailed].contains(record.kind) {
            terminalAuditCount += 1
            if terminalAuditCount == 1 {
                blocked = true
                await withCheckedContinuation { continuation = $0 }
            }
        }
        guard let store else { throw CapsuleError.storageWriteFailed }
        try await store.appendAudit(record)
    }

    func waitUntilBlocked() async {
        while !blocked { await Task.yield() }
    }

    func release() {
        continuation?.resume()
        continuation = nil
    }
}

@MainActor
private struct AppModelTerminalFixture {
    let model: AppModel
    let executor: AppModelTerminalExecutor
    let firstHost: CapsuleCore.Host
    let secondHost: CapsuleCore.Host

    init(
        credentialKind: CredentialKind = .password,
        auditBlocker: TerminalAuditBlocker? = nil
    ) async throws {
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
            displayName: "Fixture credential",
            secret: secret
        )
        let reference = CredentialReference(
            kind: credentialKind,
            vaultEntryID: entry.id,
            displayName: entry.displayName
        )
        firstHost = CapsuleCore.Host(
            name: "First Terminal Host",
            hostname: "127.0.0.1",
            port: 2222,
            username: "capsule",
            credentialReferenceID: reference.id
        )
        secondHost = CapsuleCore.Host(
            name: "Second Terminal Host",
            hostname: "127.0.0.2",
            port: 2222,
            username: "capsule",
            credentialReferenceID: reference.id
        )
        try await store.addHost(firstHost, credentialReference: reference)
        try await store.addHost(secondHost, credentialReference: reference)
        executor = AppModelTerminalExecutor()
        if let auditBlocker { await auditBlocker.install(store) }
        let terminalStore: any SSHTerminalMetadataStoring = auditBlocker ?? store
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
                store: terminalStore,
                vault: vault,
                executor: executor.value
            ),
            backupService: LocalBackupService(store: store, vault: vault)
        )
        await model.reload()
        model.vaultState = .unlocked
    }

    func finishActiveTerminal(requestID: UUID) async {
        await executor.setCancellationOutcome(requestID: requestID)
        await model.cancelTerminal()
    }
}

private extension HostKeyPresentation {
    static let fixture = HostKeyPresentation(
        algorithm: "ssh-ed25519",
        openSSHKey: "AAAAC3NzaC1lZDI1NTE5AAAAIFixture",
        fingerprint: "SHA256:fixture"
    )
}
