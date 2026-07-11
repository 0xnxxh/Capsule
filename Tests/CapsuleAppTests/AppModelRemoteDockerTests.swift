import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

@MainActor
final class AppModelRemoteDockerTests: XCTestCase {
    func testHostSelectionWaitsForCleanupAndRejectsLateSuccess() async throws {
        let fixture = try await AppModelRemoteDockerFixture()
        fixture.model.selectedHostID = fixture.firstHost.id
        await fixture.executor.blockNextExecution()

        let refresh = Task {
            await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        }
        await fixture.executor.waitForExecutionCount(1)
        let selection = Task {
            await fixture.model.selectHost(fixture.secondHost.id)
        }
        await fixture.executor.waitForCancellation()

        XCTAssertEqual(fixture.model.selectedHostID, fixture.firstHost.id)
        await fixture.executor.releaseBlockedExecution()
        await refresh.value
        await selection.value

        XCTAssertEqual(fixture.model.selectedHostID, fixture.secondHost.id)
        XCTAssertEqual(
            fixture.model.remoteDockerPresentation(for: fixture.firstHost).state,
            .neverRefreshed
        )
        XCTAssertNil(fixture.model.activeRemoteDockerRequest)
        let activity = await fixture.executor.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }

    func testRefreshAndTypedDetailRemainBoundToHost() async throws {
        let fixture = try await AppModelRemoteDockerFixture()

        await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        let presentation = fixture.model.remoteDockerPresentation(
            for: fixture.firstHost
        )
        let snapshot = try XCTUnwrap(presentation.state.lastSuccess)
        XCTAssertEqual(presentation.host, fixture.firstHost)
        XCTAssertEqual(snapshot.hostID, fixture.firstHost.id)
        XCTAssertTrue(snapshot.images.allSatisfy { $0.hostID == fixture.firstHost.id })
        XCTAssertTrue(snapshot.containers.allSatisfy { $0.hostID == fixture.firstHost.id })

        let container = try XCTUnwrap(snapshot.containers.first)
        await fixture.model.readRemoteDocker(
            .containerInspect(container.identity),
            hostID: fixture.firstHost.id
        )
        let detail = fixture.model.remoteDockerPresentation(
            for: fixture.firstHost
        ).detail
        guard case .succeeded(let result) = detail,
              case .inspect(let inspect) = result.payload else {
            XCTFail("Expected typed inspect result")
            return
        }
        XCTAssertEqual(result.hostID, fixture.firstHost.id)
        XCTAssertEqual(inspect.hostID, fixture.firstHost.id)
        XCTAssertEqual(inspect.id, container.id)
        XCTAssertNil(fixture.model.activeRemoteDockerRequest)
    }

    func testFailureRetainsLastKnownAndFreshnessBecomesStale() async throws {
        let fixture = try await AppModelRemoteDockerFixture()
        fixture.model.freshnessNow = Date(timeIntervalSince1970: 0)
        await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        let success = fixture.model.remoteDockerPresentation(for: fixture.firstHost)
        let snapshot = try XCTUnwrap(success.state.lastSuccess)
        XCTAssertGreaterThanOrEqual(fixture.model.freshnessNow, snapshot.sampledAt)
        XCTAssertEqual(
            success.freshness(now: fixture.model.freshnessNow).state,
            .fresh
        )

        fixture.model.freshnessNow = snapshot.sampledAt.addingTimeInterval(
            HostRefreshPolicy.staleInterval + 1
        )
        XCTAssertEqual(
            fixture.model.remoteDockerPresentation(for: fixture.firstHost)
                .freshness(now: fixture.model.freshnessNow).state,
            .stale
        )

        await fixture.executor.failNext(.daemonUnavailable)
        await fixture.model.refreshRemoteDocker(hostID: fixture.firstHost.id)
        let failed = fixture.model.remoteDockerPresentation(for: fixture.firstHost)
        let freshness = failed.freshness(now: Date())
        XCTAssertEqual(freshness.state, .lastKnown)
        XCTAssertEqual(freshness.failure, .daemonUnavailable)
        XCTAssertEqual(failed.state.lastSuccess, snapshot)
    }

    func testTrustAndPassphraseResumeExactRefreshRequest() async throws {
        let trustFixture = try await AppModelRemoteDockerFixture()
        await trustFixture.executor.failNext(
            .ssh(.trustRequired(.remoteDockerFixture))
        )
        await trustFixture.model.refreshRemoteDocker(
            hostID: trustFixture.firstHost.id
        )
        let trustRequest = try XCTUnwrap(
            trustFixture.model.pendingTrust?.remoteDockerRefreshRequest
        )

        await trustFixture.model.acceptPendingTrust()
        let trustRequestIDs = await trustFixture.executor.requestIDs()
        XCTAssertGreaterThan(trustRequestIDs.count, 1)
        XCTAssertTrue(trustRequestIDs.allSatisfy { $0 == trustRequest.id })
        XCTAssertNotNil(
            trustFixture.model.remoteDockerPresentation(
                for: trustFixture.firstHost
            ).state.lastSuccess
        )

        let passphraseFixture = try await AppModelRemoteDockerFixture(
            credentialKind: .privateKeyWithPassphrase
        )
        await passphraseFixture.model.refreshRemoteDocker(
            hostID: passphraseFixture.firstHost.id
        )
        guard case .remoteDockerRefresh(let passphraseRequest) =
                passphraseFixture.model.pendingPassphrase else {
            XCTFail("Expected Docker passphrase request")
            return
        }
        await passphraseFixture.model.refreshRemoteDocker(
            request: passphraseRequest,
            unsavedPassphrase: "one-time-passphrase"
        )
        let passphraseRequestIDs = await passphraseFixture.executor.requestIDs()
        XCTAssertTrue(passphraseRequestIDs.allSatisfy {
            $0 == passphraseRequest.id
        })
        let passphrases = await passphraseFixture.executor.passphrases()
        XCTAssertEqual(passphrases.first, Data("one-time-passphrase".utf8))
    }
}

private actor AppModelRemoteDockerExecutor: RemoteDockerExecuting {
    private var requests: [RemoteDockerReadRequest] = []
    private var capturedPassphrases: [Data?] = []
    private var nextFailure: RemoteDockerFailure?
    private var shouldBlock = false
    private var blockedContinuation: CheckedContinuation<Void, Never>?
    private var cancellationRequested = false
    private var activeOperations = 0
    private var peakOperations = 0

    func execute(
        request: RemoteDockerReadRequest,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?
    ) async throws -> RemoteDockerReadResult {
        requests.append(request)
        capturedPassphrases.append(unsavedPassphrase)
        activeOperations += 1
        peakOperations = max(peakOperations, activeOperations)
        defer { activeOperations -= 1 }
        if shouldBlock {
            shouldBlock = false
            await withCheckedContinuation { blockedContinuation = $0 }
        }
        if let failure = nextFailure {
            nextFailure = nil
            throw failure
        }
        return try result(for: request)
    }

    func cancel(requestID: UUID) {
        cancellationRequested = true
    }

    func cancelAll() {
        cancellationRequested = true
    }

    func activity() -> RemoteDockerActivity {
        RemoteDockerActivity(
            activeOperations: activeOperations,
            transportChannels: activeOperations,
            sessionChannels: activeOperations,
            peakOperations: peakOperations
        )
    }

    func blockNextExecution() { shouldBlock = true }
    func failNext(_ failure: RemoteDockerFailure) { nextFailure = failure }

    func releaseBlockedExecution() {
        blockedContinuation?.resume()
        blockedContinuation = nil
    }

    func waitForExecutionCount(_ count: Int) async {
        while requests.count < count { await Task.yield() }
    }

    func waitForCancellation() async {
        while !cancellationRequested { await Task.yield() }
    }

    func requestIDs() -> [UUID] { requests.map(\.id) }
    func passphrases() -> [Data?] { capturedPassphrases }

    private func result(
        for request: RemoteDockerReadRequest
    ) throws -> RemoteDockerReadResult {
        let output: String
        let standardError: String
        switch request.operation {
        case .dockerClientVersion:
            output = "Docker version 24.0.9, build fixture"
            standardError = ""
        case .dockerServerVersion:
            output = #"{"Version":"24.0.9","ApiVersion":"1.43"}"#
            standardError = ""
        case .composeVersion:
            output = #"{"version":"v2.24.7"}"#
            standardError = ""
        case .capabilityProbe(let capability):
            output = switch capability {
            case .statsJSON: "--format --no-stream"
            case .composeJSON, .composeConfigJSON: "--format json"
            default: "--format"
            }
            standardError = ""
        case .listImages:
            output = #"{"ID":"sha256:image","Repository":"fixture","Tag":"1","Digest":"sha256:digest","CreatedAt":"now","Size":"1MB"}"#
            standardError = ""
        case .listContainers:
            output = containerJSON
            standardError = ""
        case .composeContainers:
            output = "[\(containerJSON)]"
            standardError = ""
        case .listStats:
            output = #"{"Container":"container-1","Name":"web-1","CPUPerc":"1.0%","MemUsage":"1MiB / 1GiB","MemPerc":"0.1%","NetIO":"0B / 0B","BlockIO":"0B / 0B","PIDs":"1"}"#
            standardError = ""
        case .listComposeProjects:
            output = #"[{"Name":"fixture-project","Status":"running(1)","ConfigFiles":"/srv/fixture/compose.yaml"}]"#
            standardError = ""
        case .containerLogs:
            output = "fixture stdout"
            standardError = "fixture stderr"
        case .containerInspect, .containerPorts:
            output = #"[{"Id":"container-1","Name":"/web-1","Config":{"Image":"fixture:1","Labels":{}},"State":{"Status":"running","Running":true},"HostConfig":{"NetworkMode":"bridge"},"NetworkSettings":{"Ports":{"8080/tcp":[{"HostIp":"127.0.0.1","HostPort":"18080"}]}},"Mounts":[]}]"#
            standardError = ""
        case .composeConfig:
            output = #"{"name":"fixture-project","services":{"web":{}},"networks":{"default":{}},"volumes":{}}"#
            standardError = ""
        }
        return try RemoteDockerAdapter().parse(
            request,
            result: RemoteCommandResult(
                requestID: request.id,
                standardOutput: output,
                standardError: standardError,
                exitStatus: 0,
                durationMilliseconds: 1
            ),
            sampledAt: request.sampledAt
        )
    }

    private var containerJSON: String {
        #"{"ID":"container-1","Names":"web-1","Image":"fixture:1","Command":"sleep","CreatedAt":"now","Status":"Up","State":"running","Ports":"8080/tcp","Labels":"com.docker.compose.project=fixture-project,com.docker.compose.service=web,com.docker.compose.project.working_dir=/srv/fixture,com.docker.compose.project.config_files=/srv/fixture/compose.yaml"}"#
    }
}

@MainActor
private struct AppModelRemoteDockerFixture {
    let model: AppModel
    let executor: AppModelRemoteDockerExecutor
    let firstHost: CapsuleCore.Host
    let secondHost: CapsuleCore.Host

    init(credentialKind: CredentialKind = .password) async throws {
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
            displayName: "Docker fixture credential",
            secret: secret
        )
        let reference = CredentialReference(
            kind: credentialKind,
            vaultEntryID: entry.id,
            displayName: entry.displayName
        )
        firstHost = Host(
            name: "First Docker Host",
            hostname: "127.0.0.1",
            port: 2222,
            username: "capsule",
            credentialReferenceID: reference.id
        )
        secondHost = Host(
            name: "Second Docker Host",
            hostname: "127.0.0.2",
            port: 2222,
            username: "capsule",
            credentialReferenceID: reference.id
        )
        try await store.addHost(firstHost, credentialReference: reference)
        try await store.addHost(secondHost, credentialReference: reference)
        executor = AppModelRemoteDockerExecutor()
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
                store: store,
                vault: vault,
                executor: SSHTerminalExecutor(service: SSHTerminalService())
            ),
            remoteDockerCoordinator: RemoteDockerCoordinator(
                store: store,
                vault: vault,
                executor: executor
            ),
            backupService: LocalBackupService(store: store, vault: vault)
        )
        await model.reload()
        model.vaultState = .unlocked
    }
}

private extension HostKeyPresentation {
    static let remoteDockerFixture = HostKeyPresentation(
        algorithm: "ssh-ed25519",
        openSSHKey: "AAAAC3NzaC1lZDI1NTE5AAAAIRemoteDockerFixture",
        fingerprint: "SHA256:remote-docker-fixture"
    )
}
