import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerVersionManagerTests: XCTestCase {
    func testPrepareUsesFreshEnvironmentAndMetadataWithoutHandoff() async throws {
        let harness = VersionManagerHarness()
        let manager = harness.makeManager()

        let plan = try await manager.prepare(now: harness.now)

        XCTAssertEqual(plan.request.environment, harness.initialEnvironment)
        XCTAssertEqual(plan.request.release, harness.release)
        XCTAssertEqual(plan.request.operation, .update)
        let metrics = await harness.environment.metrics()
        XCTAssertEqual(metrics.handoffs, 0)
    }

    func testExecuteVerifiesArtifactAndPostTruthBeforeVerifiedOutcome() async throws {
        let harness = VersionManagerHarness()
        await harness.environment.setObservations([
            harness.initialEnvironment,
            harness.initialEnvironment,
            harness.initialEnvironment,
            harness.updatedEnvironment
        ])
        let manager = harness.makeManager()
        let plan = try await manager.prepare(now: harness.now)
        let confirmation = confirmed(plan)

        let outcome = try await manager.execute(
            plan: plan,
            confirmation: confirmation,
            now: harness.now.addingTimeInterval(1)
        )

        guard case .verified(let observation) = outcome.verification else {
            return XCTFail("Expected verified outcome")
        }
        XCTAssertEqual(observation.environment, harness.updatedEnvironment)
        XCTAssertTrue(observation.cliSmokeSucceeded)
        XCTAssertNotNil(outcome.handoff)
        let metrics = await harness.environment.metrics()
        XCTAssertEqual(metrics.downloads, 1)
        XCTAssertEqual(metrics.signatures, 1)
        XCTAssertEqual(metrics.handoffs, 1)
        XCTAssertEqual(metrics.cleanups, 1)
    }

    func testMetadataAndEnvironmentDriftBlockBeforeHandoff() async throws {
        let environmentHarness = VersionManagerHarness()
        let environmentManager = environmentHarness.makeManager()
        let environmentPlan = try await environmentManager.prepare(now: environmentHarness.now)
        await environmentHarness.environment.setObservations([
            environmentHarness.initialEnvironment,
            makeUpdateFixture(current: "1.0.1", target: "1.1.0").environment
        ])
        await assertUpdateFailure(.stateDrift) {
            _ = try await environmentManager.execute(
                plan: environmentPlan,
                confirmation: confirmed(environmentPlan),
                now: environmentHarness.now.addingTimeInterval(1)
            )
        }
        let environmentMetrics = await environmentHarness.environment.metrics()
        XCTAssertEqual(environmentMetrics.handoffs, 0)

        let metadataHarness = VersionManagerHarness()
        let metadataManager = metadataHarness.makeManager()
        let metadataPlan = try await metadataManager.prepare(now: metadataHarness.now)
        await metadataHarness.metadata.setRelease(makeOfficialRelease(version: "1.2.0"))
        await assertUpdateFailure(.stateDrift) {
            _ = try await metadataManager.execute(
                plan: metadataPlan,
                confirmation: confirmed(metadataPlan),
                now: metadataHarness.now.addingTimeInterval(1)
            )
        }
        let metadataMetrics = await metadataHarness.environment.metrics()
        XCTAssertEqual(metadataMetrics.handoffs, 0)
    }

    func testDigestAndSignatureFailureCleanUpWithoutHandoff() async throws {
        let digestHarness = VersionManagerHarness(artifactData: Data("capsule-artifacX".utf8))
        let digestManager = digestHarness.makeManager()
        let digestPlan = try await digestManager.prepare(now: digestHarness.now)
        await assertUpdateFailure(.digestMismatch) {
            _ = try await digestManager.execute(
                plan: digestPlan,
                confirmation: confirmed(digestPlan),
                now: digestHarness.now.addingTimeInterval(1)
            )
        }
        let digestMetrics = await digestHarness.environment.metrics()
        XCTAssertEqual(digestMetrics.handoffs, 0)
        XCTAssertEqual(digestMetrics.cleanups, 1)

        let signatureHarness = VersionManagerHarness(signatureValid: false)
        let signatureManager = signatureHarness.makeManager()
        let signaturePlan = try await signatureManager.prepare(now: signatureHarness.now)
        await assertUpdateFailure(.packageSignatureInvalid) {
            _ = try await signatureManager.execute(
                plan: signaturePlan,
                confirmation: confirmed(signaturePlan),
                now: signatureHarness.now.addingTimeInterval(1)
            )
        }
        let signatureMetrics = await signatureHarness.environment.metrics()
        XCTAssertEqual(signatureMetrics.handoffs, 0)
        XCTAssertEqual(signatureMetrics.cleanups, 1)
    }

    func testPartialExecutedUnconfirmedAndUnknownRemainDistinct() async throws {
        let partial = VersionManagerHarness()
        await partial.environment.setObservations([
            partial.initialEnvironment,
            partial.initialEnvironment,
            partial.initialEnvironment,
            partial.partialEnvironment
        ])
        let partialManager = partial.makeManager()
        let partialPlan = try await partialManager.prepare(now: partial.now)
        let partialOutcome = try await partialManager.execute(
            plan: partialPlan,
            confirmation: confirmed(partialPlan),
            now: partial.now.addingTimeInterval(1)
        )
        guard case .partialUpdate = partialOutcome.verification else {
            return XCTFail("Expected partial update")
        }

        let unconfirmed = VersionManagerHarness(smokeSucceeded: false)
        await unconfirmed.environment.setObservations([
            unconfirmed.initialEnvironment,
            unconfirmed.initialEnvironment,
            unconfirmed.initialEnvironment,
            unconfirmed.updatedEnvironment
        ])
        let unconfirmedManager = unconfirmed.makeManager()
        let unconfirmedPlan = try await unconfirmedManager.prepare(now: unconfirmed.now)
        let unconfirmedOutcome = try await unconfirmedManager.execute(
            plan: unconfirmedPlan,
            confirmation: confirmed(unconfirmedPlan),
            now: unconfirmed.now.addingTimeInterval(1)
        )
        guard case .executedUnconfirmed = unconfirmedOutcome.verification else {
            return XCTFail("Expected executed unconfirmed")
        }

        let unknown = VersionManagerHarness(observationFailure: .verificationFailed)
        let unknownManager = unknown.makeManager()
        let unknownPlan = try await unknownManager.prepare(now: unknown.now)
        let unknownOutcome = try await unknownManager.execute(
            plan: unknownPlan,
            confirmation: confirmed(unknownPlan),
            now: unknown.now.addingTimeInterval(1)
        )
        guard case .outcomeUnknown(.verificationFailed) = unknownOutcome.verification else {
            return XCTFail("Expected outcome unknown")
        }
    }

    func testCancellationBeforeHandoffIsNotDispatched() async throws {
        let harness = VersionManagerHarness(downloadFailure: .cancelled)
        let manager = harness.makeManager()
        let plan = try await manager.prepare(now: harness.now)

        let outcome = try await manager.execute(
            plan: plan,
            confirmation: confirmed(plan),
            now: harness.now.addingTimeInterval(1)
        )

        XCTAssertEqual(outcome.verification, .notDispatched(.cancelled))
        XCTAssertNil(outcome.handoff)
        let metrics = await harness.environment.metrics()
        XCTAssertEqual(metrics.handoffs, 0)
    }

    func testRunningServiceBlocksBeforeDownloadAndHandoff() async throws {
        let harness = VersionManagerHarness(service: .running, runningCount: 2)
        let manager = harness.makeManager()
        let plan = try await manager.prepare(now: harness.now)

        await assertUpdateFailure(.serviceMustBeStopped) {
            _ = try await manager.execute(
                plan: plan,
                confirmation: confirmed(plan),
                now: harness.now.addingTimeInterval(1)
            )
        }

        let metrics = await harness.environment.metrics()
        XCTAssertEqual(metrics.downloads, 0)
        XCTAssertEqual(metrics.handoffs, 0)
    }

    func testCancellationAfterDownloadCleansUpWithoutHandoff() async throws {
        let harness = VersionManagerHarness(cancelAfterDownload: true)
        let manager = harness.makeManager()
        let plan = try await manager.prepare(now: harness.now)

        let outcome = try await manager.execute(
            plan: plan,
            confirmation: confirmed(plan),
            now: harness.now.addingTimeInterval(1)
        )

        XCTAssertEqual(outcome.verification, .notDispatched(.cancelled))
        let metrics = await harness.environment.metrics()
        XCTAssertEqual(metrics.handoffs, 0)
        XCTAssertEqual(metrics.cleanups, 1)
    }

    func testCancellationAfterHandoffIsOutcomeUnknown() async throws {
        let harness = VersionManagerHarness(observationFailure: .cancelled)
        let manager = harness.makeManager()
        let plan = try await manager.prepare(now: harness.now)

        let outcome = try await manager.execute(
            plan: plan,
            confirmation: confirmed(plan),
            now: harness.now.addingTimeInterval(1)
        )

        XCTAssertEqual(outcome.verification, .outcomeUnknown(.cancelled))
        XCTAssertNotNil(outcome.handoff)
        let metrics = await harness.environment.metrics()
        XCTAssertEqual(metrics.handoffs, 1)
        XCTAssertEqual(metrics.cleanups, 1)
    }

    private func confirmed(_ plan: RuntimeUpdatePlan) -> RuntimeUpdateConfirmation {
        RuntimeUpdateConfirmation(
            plan: plan,
            previewConfirmed: true,
            interruptionConfirmed: true,
            administratorAuthorizationAcknowledged: true
        )
    }
}

private final class VersionManagerHarness: @unchecked Sendable {
    let now = Date(timeIntervalSince1970: 3_000)
    let release: AppleOfficialRelease
    let initialEnvironment: RuntimeUpdateEnvironmentEvidence
    let updatedEnvironment: RuntimeUpdateEnvironmentEvidence
    let partialEnvironment: RuntimeUpdateEnvironmentEvidence
    let metadata: VersionManagerMetadata
    let environment: VersionManagerEnvironment

    init(
        artifactData: Data = Data("capsule-artifact".utf8),
        signatureValid: Bool = true,
        smokeSucceeded: Bool = true,
        downloadFailure: RuntimeUpdateFailure? = nil,
        observationFailure: RuntimeUpdateFailure? = nil,
        service: AppleContainerServiceStateValue = .unregistered,
        runningCount: Int? = nil,
        cancelAfterDownload: Bool = false
    ) {
        let fixture = makeUpdateFixture(current: "1.0.0", target: "1.1.0")
        initialEnvironment = RuntimeUpdateEnvironmentEvidence(
            discovery: makeDiscovery(
                version: "1.0.0",
                service: service,
                runningCount: runningCount
            ),
            receipt: fixture.environment.receipt,
            tools: fixture.environment.tools
        )
        updatedEnvironment = makeUpdateFixture(current: "1.1.0", target: "1.2.0").environment
        partialEnvironment = RuntimeUpdateEnvironmentEvidence(
            discovery: makeDiscovery(version: "1.1.0"),
            receipt: RuntimePackageReceipt(
                identifier: "com.apple.container-installer",
                version: try! .parse("1.0.0"),
                installTime: now
            ),
            tools: fixture.environment.tools
        )
        let baseRelease = makeOfficialRelease(version: "1.1.0")
        release = AppleOfficialRelease(
            id: baseRelease.id,
            repository: baseRelease.repository,
            version: baseRelease.version,
            publishedAt: baseRelease.publishedAt,
            releaseURL: baseRelease.releaseURL,
            asset: AppleOfficialInstallerAsset(
                id: baseRelease.asset.id,
                name: baseRelease.asset.name,
                sizeBytes: Int64(Data("capsule-artifact".utf8).count),
                sha256: "63585ff5763e7682d5bd55a3ad542e100469d55813731a58e5beada8ea05ef75",
                downloadURL: baseRelease.asset.downloadURL
            ),
            fetchedAt: baseRelease.fetchedAt
        )
        metadata = VersionManagerMetadata(release: release)
        environment = VersionManagerEnvironment(
            observations: [initialEnvironment],
            artifactData: artifactData,
            signatureValid: signatureValid,
            smokeSucceeded: smokeSucceeded,
            downloadFailure: downloadFailure,
            observationFailure: observationFailure,
            cancelAfterDownload: cancelAfterDownload
        )
    }

    func makeManager() -> AppleContainerVersionManager {
        AppleContainerVersionManager(metadata: metadata, environment: environment)
    }
}

private actor VersionManagerMetadata: AppleOfficialReleaseProviding {
    private var release: AppleOfficialRelease

    init(release: AppleOfficialRelease) { self.release = release }

    func latestStableRelease() async throws -> AppleOfficialRelease { release }

    func setRelease(_ release: AppleOfficialRelease) { self.release = release }
}

private actor VersionManagerEnvironment: RuntimeUpdateEnvironmentProviding {
    private var observations: [RuntimeUpdateEnvironmentEvidence]
    private let artifactData: Data
    private let signatureValid: Bool
    private let smokeSucceeded: Bool
    private let downloadFailure: RuntimeUpdateFailure?
    private let observationFailure: RuntimeUpdateFailure?
    private let cancelAfterDownload: Bool
    private var downloads = 0
    private var signatures = 0
    private var handoffs = 0
    private var cleanups = 0

    init(
        observations: [RuntimeUpdateEnvironmentEvidence],
        artifactData: Data,
        signatureValid: Bool,
        smokeSucceeded: Bool,
        downloadFailure: RuntimeUpdateFailure?,
        observationFailure: RuntimeUpdateFailure?,
        cancelAfterDownload: Bool
    ) {
        self.observations = observations
        self.artifactData = artifactData
        self.signatureValid = signatureValid
        self.smokeSucceeded = smokeSucceeded
        self.downloadFailure = downloadFailure
        self.observationFailure = observationFailure
        self.cancelAfterDownload = cancelAfterDownload
    }

    func captureEnvironment() async throws -> RuntimeUpdateEnvironmentEvidence {
        guard !observations.isEmpty else { throw RuntimeUpdateFailure.verificationFailed }
        if observations.count == 1 { return observations[0] }
        return observations.removeFirst()
    }

    func download(_ asset: AppleOfficialInstallerAsset) async throws -> RuntimeDownloadedArtifact {
        if let downloadFailure { throw downloadFailure }
        downloads += 1
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("capsule-update-\(UUID().uuidString).pkg")
        try artifactData.write(to: fileURL, options: .atomic)
        if cancelAfterDownload {
            withUnsafeCurrentTask { $0?.cancel() }
        }
        return RuntimeDownloadedArtifact(
            rootDirectoryURL: fileURL.deletingLastPathComponent(),
            fileURL: fileURL,
            sizeBytes: Int64(artifactData.count)
        )
    }

    func verifyPackageSignature(at fileURL: URL) async throws -> Bool {
        signatures += 1
        return signatureValid
    }

    func handoffToInstaller(
        artifactURL: URL,
        installerApplicationURL: URL
    ) async throws -> RuntimeInstallerHandoff {
        handoffs += 1
        return RuntimeInstallerHandoff(acceptedAt: Date(timeIntervalSince1970: 3_001))
    }

    func observePostUpdate(target: AppleContainerVersion) async throws -> RuntimePostUpdateObservation {
        if let observationFailure { throw observationFailure }
        let environment = try await captureEnvironment()
        return RuntimePostUpdateObservation(
            environment: environment,
            cliSmokeSucceeded: smokeSucceeded
        )
    }

    func cleanup(artifact: RuntimeDownloadedArtifact) async {
        cleanups += 1
        try? FileManager.default.removeItem(at: artifact.fileURL)
    }

    func setObservations(_ values: [RuntimeUpdateEnvironmentEvidence]) {
        observations = values
    }

    func metrics() -> VersionManagerMetrics {
        VersionManagerMetrics(
            downloads: downloads,
            signatures: signatures,
            handoffs: handoffs,
            cleanups: cleanups
        )
    }
}

private struct VersionManagerMetrics {
    let downloads: Int
    let signatures: Int
    let handoffs: Int
    let cleanups: Int
}

private func assertUpdateFailure(
    _ expected: RuntimeUpdateFailure,
    operation: () async throws -> Void
) async {
    do {
        try await operation()
        XCTFail("Expected \(expected)")
    } catch {
        XCTAssertEqual(error as? RuntimeUpdateFailure, expected)
    }
}
