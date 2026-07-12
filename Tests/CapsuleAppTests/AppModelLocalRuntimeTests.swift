import CapsuleCore
import Crypto
import Foundation
import XCTest
@testable import CapsuleApp

@MainActor
final class AppModelLocalRuntimeTests: XCTestCase {
    func testRefreshAndPrepareKeepDiscoveryAndPlanStateDistinct() async throws {
        let fixture = try await AppModelLocalRuntimeFixture()

        await fixture.model.refreshLocalRuntime()
        guard case .loaded(let snapshot) = fixture.model.localRuntimeDiscovery else {
            return XCTFail("Expected loaded discovery")
        }
        XCTAssertEqual(snapshot.versionState, fixture.initialEnvironment.discovery.versionState)
        XCTAssertEqual(fixture.model.localRuntimeUpdate, .idle)

        fixture.model.startLocalRuntimePreparation()
        await fixture.waitForIdleOperation()
        guard case .reviewing(let plan) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected immutable review plan")
        }
        XCTAssertEqual(plan.request.environment, fixture.initialEnvironment)
        XCTAssertEqual(plan.request.release, fixture.release)
        XCTAssertEqual(plan.request.operation, .update)
    }

    func testExecutionUsesExactPlanConfirmationAndPublishesVerifiedOutcome() async throws {
        let fixture = try await AppModelLocalRuntimeFixture()
        fixture.model.startLocalRuntimePreparation()
        await fixture.waitForIdleOperation()
        guard case .reviewing(let plan) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected review plan")
        }

        fixture.model.startLocalRuntimeExecution(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: true,
            administratorAuthorizationAcknowledged: true
        )
        await fixture.waitForIdleOperation()

        guard case .finished(let finishedPlan, let outcome) = fixture.model.localRuntimeUpdate,
              case .verified = outcome.verification else {
            return XCTFail("Expected verified outcome")
        }
        XCTAssertEqual(finishedPlan, plan)
        let audits = await fixture.store.currentDocument().auditRecords
        XCTAssertEqual(audits.map(\.kind), [
            .runtimeUpdatePrepared, .runtimeUpdateConfirmed, .runtimeUpdateVerified
        ])
    }

    func testMissingAcknowledgementFailsBeforeHandoff() async throws {
        let fixture = try await AppModelLocalRuntimeFixture()
        fixture.model.startLocalRuntimePreparation()
        await fixture.waitForIdleOperation()
        guard case .reviewing(let plan) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected review plan")
        }

        fixture.model.startLocalRuntimeExecution(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: false,
            administratorAuthorizationAcknowledged: true
        )
        await fixture.waitForIdleOperation()

        XCTAssertEqual(
            fixture.model.localRuntimeUpdate,
            .failed(plan, .runtime(.confirmationRequired))
        )
        let handoffs = await fixture.environment.handoffCount()
        XCTAssertEqual(handoffs, 0)
        let audits = await fixture.store.currentDocument().auditRecords
        XCTAssertEqual(audits.map(\.kind), [
            .runtimeUpdatePrepared, .runtimeUpdateBlocked
        ])
    }

    func testCancellationBeforeHandoffIsNotDispatched() async throws {
        let fixture = try await AppModelLocalRuntimeFixture(downloadFailure: .cancelled)
        fixture.model.startLocalRuntimePreparation()
        await fixture.waitForIdleOperation()
        guard case .reviewing(let plan) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected review plan")
        }

        fixture.model.startLocalRuntimeExecution(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: true,
            administratorAuthorizationAcknowledged: true
        )
        await fixture.waitForIdleOperation()

        guard case .finished(_, let outcome) = fixture.model.localRuntimeUpdate else {
            return XCTFail("Expected terminal outcome")
        }
        XCTAssertEqual(outcome.verification, .notDispatched(.cancelled))
        XCTAssertNil(outcome.handoff)
    }
}

@MainActor
private struct AppModelLocalRuntimeFixture {
    let model: AppModel
    let store: MetadataStore
    let environment: AppLocalRuntimeEnvironment
    let initialEnvironment: RuntimeUpdateEnvironmentEvidence
    let release: AppleOfficialRelease

    init(downloadFailure: RuntimeUpdateFailure? = nil) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-app-runtime-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let paths = ApplicationPaths(dataDirectory: root)
        store = try MetadataStore(fileURL: paths.metadataURL)
        let vault = EncryptedCredentialVault(fileURL: paths.vaultURL)
        let coreFixture = makeAppUpdateFixture(current: "1.0.0", target: "1.1.0")
        initialEnvironment = coreFixture.environment
        release = coreFixture.release
        environment = AppLocalRuntimeEnvironment(
            initial: coreFixture.environment,
            updated: makeAppUpdateFixture(current: "1.1.0", target: "1.2.0").environment,
            artifactURL: root.appendingPathComponent("artifact.pkg"),
            downloadFailure: downloadFailure
        )
        let metadata = AppLocalRuntimeMetadata(release: release)
        let dependencies = LocalRuntimeDependencies(
            discover: { coreFixture.environment.discovery },
            versionManager: AppleContainerVersionManager(
                metadata: metadata,
                environment: environment
            ),
            isFixture: true,
            fixtureRootURL: root,
            uiSmokeOutputURL: nil,
            runsUISmoke: false
        )
        let refresh = HostRefreshCoordinator(
            store: store,
            vault: vault,
            probe: SSHProbeService(),
            concurrencyLimit: 2
        )
        let terminal = SSHTerminalCoordinator(
            store: store,
            vault: vault,
            executor: SSHTerminalExecutor(service: SSHTerminalService())
        )
        model = AppModel(
            paths: paths,
            store: store,
            vault: vault,
            refreshCoordinator: refresh,
            remoteCommandCoordinator: RemoteCommandCoordinator(
                store: store,
                vault: vault,
                executor: RemoteCommandService()
            ),
            terminalCoordinator: terminal,
            backupService: LocalBackupService(store: store, vault: vault),
            localRuntimeDependencies: dependencies
        )
        await model.reload()
        model.localRuntimeDiscovery = .loaded(coreFixture.environment.discovery)
    }

    func waitForIdleOperation() async {
        for _ in 0..<1_000 {
            if model.localRuntimeOperationTask == nil { return }
            await Task.yield()
        }
        XCTFail("Local runtime operation did not finish")
    }
}

private actor AppLocalRuntimeMetadata: AppleOfficialReleaseProviding {
    let release: AppleOfficialRelease
    init(release: AppleOfficialRelease) { self.release = release }
    func latestStableRelease() async throws -> AppleOfficialRelease { release }
}

private actor AppLocalRuntimeEnvironment: RuntimeUpdateEnvironmentProviding {
    private let initial: RuntimeUpdateEnvironmentEvidence
    private let updated: RuntimeUpdateEnvironmentEvidence
    private let artifactURL: URL
    private let downloadFailure: RuntimeUpdateFailure?
    private var captures = 0
    private var handoffs = 0

    init(
        initial: RuntimeUpdateEnvironmentEvidence,
        updated: RuntimeUpdateEnvironmentEvidence,
        artifactURL: URL,
        downloadFailure: RuntimeUpdateFailure?
    ) {
        self.initial = initial
        self.updated = updated
        self.artifactURL = artifactURL
        self.downloadFailure = downloadFailure
    }

    func captureEnvironment() async throws -> RuntimeUpdateEnvironmentEvidence {
        defer { captures += 1 }
        return captures >= 3 ? updated : initial
    }

    func download(_ asset: AppleOfficialInstallerAsset) async throws -> RuntimeDownloadedArtifact {
        if let downloadFailure { throw downloadFailure }
        let data = Data("capsule-app-artifact".utf8)
        try data.write(to: artifactURL, options: .atomic)
        return RuntimeDownloadedArtifact(
            fileURL: artifactURL,
            sizeBytes: Int64(data.count)
        )
    }

    func verifyPackageSignature(at fileURL: URL) async throws -> Bool { true }

    func handoffToInstaller(
        artifactURL: URL,
        installerApplicationURL: URL
    ) async throws -> RuntimeInstallerHandoff {
        handoffs += 1
        return RuntimeInstallerHandoff(acceptedAt: Date())
    }

    func observePostUpdate(target: AppleContainerVersion) async throws -> RuntimePostUpdateObservation {
        RuntimePostUpdateObservation(environment: updated, cliSmokeSucceeded: true)
    }

    func cleanup(artifact: RuntimeDownloadedArtifact) async {
        try? FileManager.default.removeItem(at: artifact.fileURL)
    }

    func handoffCount() -> Int { handoffs }
}

private struct AppUpdateFixture {
    let environment: RuntimeUpdateEnvironmentEvidence
    let release: AppleOfficialRelease
}

private func makeAppUpdateFixture(current: String, target: String) -> AppUpdateFixture {
    let version = try! AppleContainerVersion.parse(current)
    let targetVersion = try! AppleContainerVersion.parse(target)
    let tools = RuntimeUpdateToolset(
        packageVerifier: appTool("/tmp/pkgutil"),
        installerPresenter: appTool("/tmp/open"),
        installerApplication: appTool("/tmp/Installer.app")
    )
    let discovery = LocalRuntimeDiscoverySnapshot(
        platform: AppleContainerHostPlatform(
            operatingSystemVersion: OperatingSystemVersion(
                majorVersion: 27,
                minorVersion: 0,
                patchVersion: 0
            ),
            buildVersion: "fixture-build",
            architecture: "arm64"
        ),
        hostSupport: .supported,
        binaryState: .installed(AppleContainerBinaryIdentity(
            executableURL: URL(fileURLWithPath: "/tmp/container"),
            fileSystemIdentifier: "fixture:container",
            sizeBytes: 1,
            modificationDate: Date(timeIntervalSince1970: 1)
        )),
        versionState: .installed(AppleContainerVersionInfo(
            version: version,
            buildType: "release",
            commit: "fixture"
        )),
        serviceState: AppleContainerServiceDiscoveryState(info: AppleContainerServiceInfo(
            state: .stopped,
            apiServerVersion: nil,
            buildType: nil,
            commit: nil
        )),
        capabilities: AppleContainerCapabilitySnapshot(
            values: Set(AppleContainerCapability.allCases)
        ),
        runningResources: .notAvailable(.serviceNotRunning),
        sampledAt: Date(timeIntervalSince1970: 2),
        issues: []
    )
    let data = Data("capsule-app-artifact".utf8)
    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    let name = "container-\(target)-installer-signed.pkg"
    let release = AppleOfficialRelease(
        id: 1,
        repository: "apple/container",
        version: targetVersion,
        publishedAt: Date(timeIntervalSince1970: 1),
        releaseURL: URL(string: "https://github.com/apple/container/releases/tag/\(target)")!,
        asset: AppleOfficialInstallerAsset(
            id: 2,
            name: name,
            sizeBytes: Int64(data.count),
            sha256: digest,
            downloadURL: URL(
                string: "https://github.com/apple/container/releases/download/\(target)/\(name)"
            )!
        ),
        fetchedAt: Date(timeIntervalSince1970: 2)
    )
    return AppUpdateFixture(
        environment: RuntimeUpdateEnvironmentEvidence(
            discovery: discovery,
            receipt: RuntimePackageReceipt(
                identifier: "com.apple.container-installer",
                version: version,
                installTime: Date(timeIntervalSince1970: 1)
            ),
            tools: tools
        ),
        release: release
    )
}

private func appTool(_ path: String) -> RuntimeUpdateToolIdentity {
    RuntimeUpdateToolIdentity(
        executableURL: URL(fileURLWithPath: path),
        fileSystemIdentifier: path,
        sizeBytes: 1,
        modificationDate: Date(timeIntervalSince1970: 1)
    )
}
