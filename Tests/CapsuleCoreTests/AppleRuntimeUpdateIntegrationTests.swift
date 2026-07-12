import Foundation
import XCTest
@testable import CapsuleCore

final class AppleRuntimeUpdateIntegrationTests: XCTestCase {
    func testFixtureGuardRejectsRealTargetsAndShellExecutables() throws {
        let configuration = try AppleRuntimeIntegrationConfiguration.load()
        let realPaths = AppleRuntimeFixturePaths(rootURL: URL(fileURLWithPath: "/usr/local"))
        XCTAssertThrowsError(
            try AppleRuntimeFixtureGuard.validate(
                paths: realPaths,
                baseRootURL: configuration.baseRootURL
            )
        )
        let shellConfiguration = AppleRuntimeIntegrationConfiguration(
            baseRootURL: configuration.baseRootURL,
            fixtureBinaryURL: URL(fileURLWithPath: "/bin/sh")
        )
        XCTAssertThrowsError(try shellConfiguration.validate())

        let escapedRoot = configuration.baseRootURL
            .appendingPathComponent("escape-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: escapedRoot,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: escapedRoot) }
        let escapedPaths = AppleRuntimeFixturePaths(rootURL: escapedRoot)
        try FileManager.default.createDirectory(
            at: escapedPaths.binaryURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(
            at: escapedPaths.binaryURL,
            withDestinationURL: URL(fileURLWithPath: "/usr/local/bin/container")
        )
        XCTAssertThrowsError(
            try AppleRuntimeFixtureGuard.validate(
                paths: escapedPaths,
                baseRootURL: configuration.baseRootURL
            )
        )
        print("PASS apple-runtime-fixture-security-guards")
    }

    func testDiscoveryPlanningMatrixAndDirectCLIParity() async throws {
        let configuration = try AppleRuntimeIntegrationConfiguration.load()
        let fixture = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        defer { fixture.cleanup() }

        var snapshot = await fixture.coordinator.discover()
        XCTAssertEqual(snapshot.installedFixtureVersion, try .parse("1.0.0"))
        XCTAssertEqual(snapshot.serviceState.state, try fixture.directStatus())
        XCTAssertEqual(try fixture.directVersion(), "1.0.0")
        let updatePlan = try await fixture.manager().prepare()
        XCTAssertEqual(updatePlan.request.operation, .update)

        try fixture.setVersion("1.1.0")
        try fixture.setReceipt("1.1.0")
        await assertRuntimeUpdateFailure(.updateNotAvailable) {
            _ = try await fixture.manager().prepare()
        }

        try Data("not-json".utf8).write(to: fixture.paths.versionURL, options: .atomic)
        snapshot = await fixture.coordinator.discover()
        XCTAssertEqual(snapshot.versionState, .unknown)

        fixture.hostProvider.update(architecture: "x86_64")
        snapshot = await fixture.coordinator.discover()
        XCTAssertEqual(snapshot.hostSupport, .unsupportedArchitecture("x86_64"))

        fixture.hostProvider.update(architecture: "arm64")
        try fixture.removeBinary()
        try fixture.setReceipt(nil)
        snapshot = await fixture.coordinator.discover()
        XCTAssertEqual(snapshot.versionState, .notInstalled)
        let installPlan = try await fixture.manager().prepare()
        XCTAssertEqual(installPlan.request.operation, .install)
        print("PASS apple-runtime-discovery-planning-matrix")
        print("PASS apple-runtime-direct-cli-parity")
    }

    func testVerifiedUpdateUsesControlledPresenterAndLeavesNoArtifact() async throws {
        let configuration = try AppleRuntimeIntegrationConfiguration.load()
        let fixture = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        defer { fixture.cleanup() }
        let manager = fixture.manager()
        let plan = try await manager.prepare()

        let outcome = try await manager.execute(
            plan: plan,
            confirmation: fixture.confirmation(plan)
        )

        guard case .verified(let observation) = outcome.verification else {
            return XCTFail("Expected verified fixture update")
        }
        XCTAssertEqual(observation.environment.discovery.installedFixtureVersion, try .parse("1.1.0"))
        XCTAssertEqual(observation.environment.receipt?.version, try .parse("1.1.0"))
        XCTAssertEqual(try fixture.directVersion(), "1.1.0")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fixture.paths.presentationURL.path))
        try fixture.assertClean()
        print("PASS apple-runtime-controlled-verified-update")
        print("PASS apple-runtime-fixture-cleanup")
    }

    func testRunningServiceMustBeExplicitlyStoppedBeforeSamePlanExecutes() async throws {
        let configuration = try AppleRuntimeIntegrationConfiguration.load()
        let fixture = try await AppleRuntimeControlledFixture.make(
            configuration: configuration,
            service: .running,
            runningCount: 2
        )
        defer { fixture.cleanup() }
        let manager = fixture.manager()
        let plan = try await manager.prepare()
        XCTAssertTrue(plan.impact.serviceInterruptionRequired)
        XCTAssertEqual(plan.impact.runningContainerCount, 2)

        await assertRuntimeUpdateFailure(.serviceMustBeStopped) {
            _ = try await manager.execute(
                plan: plan,
                confirmation: fixture.confirmation(plan)
            )
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.paths.presentationURL.path))

        try fixture.setStatus(.stopped)
        let outcome = try await manager.execute(
            plan: plan,
            confirmation: fixture.confirmation(plan)
        )
        guard case .verified = outcome.verification else {
            return XCTFail("Expected verified update after explicit service stop")
        }
        print("PASS apple-runtime-explicit-service-stop-gate")
    }

    func testCancellationBeforeAndAfterHandoffRemainDistinct() async throws {
        let configuration = try AppleRuntimeIntegrationConfiguration.load()
        let before = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        await before.environment.setDownloadBehavior(.cancelled)
        let beforeManager = before.manager()
        let beforePlan = try await beforeManager.prepare()
        let beforeOutcome = try await beforeManager.execute(
            plan: beforePlan,
            confirmation: before.confirmation(beforePlan)
        )
        XCTAssertEqual(beforeOutcome.verification, .notDispatched(.cancelled))
        XCTAssertFalse(FileManager.default.fileExists(atPath: before.paths.presentationURL.path))
        before.cleanup()

        let after = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        defer { after.cleanup() }
        await after.environment.setHandoffBehavior(.cancelVerification)
        let afterManager = after.manager()
        let afterPlan = try await afterManager.prepare()
        let afterOutcome = try await afterManager.execute(
            plan: afterPlan,
            confirmation: after.confirmation(afterPlan)
        )
        XCTAssertEqual(afterOutcome.verification, .outcomeUnknown(.cancelled))
        XCTAssertTrue(FileManager.default.fileExists(atPath: after.paths.presentationURL.path))
        try after.assertClean()
        print("PASS apple-runtime-cancellation-outcome-boundary")
    }

    func testDriftIntegritySignatureAndPresenterFailuresBlockTruthfully() async throws {
        let configuration = try AppleRuntimeIntegrationConfiguration.load()

        let host = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        var manager = host.manager()
        var plan = try await manager.prepare()
        host.hostProvider.update(buildVersion: "fixture-build-2")
        await assertRuntimeUpdateFailure(.stateDrift) {
            _ = try await manager.execute(plan: plan, confirmation: host.confirmation(plan))
        }
        host.cleanup()

        let metadata = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        manager = metadata.manager()
        plan = try await manager.prepare()
        try metadata.setMetadataTarget("1.2.0")
        await assertRuntimeUpdateFailure(.stateDrift) {
            _ = try await manager.execute(plan: plan, confirmation: metadata.confirmation(plan))
        }
        metadata.cleanup()

        let resource = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        manager = resource.manager()
        plan = try await manager.prepare()
        try resource.setStatus(.unregistered)
        await assertRuntimeUpdateFailure(.stateDrift) {
            _ = try await manager.execute(plan: plan, confirmation: resource.confirmation(plan))
        }
        resource.cleanup()

        let helper = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        manager = helper.manager()
        plan = try await manager.prepare()
        await helper.environment.setDownloadBehavior(.mutateHelperAfterDownload)
        await assertRuntimeUpdateFailure(.stateDrift) {
            _ = try await manager.execute(plan: plan, confirmation: helper.confirmation(plan))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: helper.paths.presentationURL.path))
        try helper.assertClean()
        helper.cleanup()

        let digest = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        manager = digest.manager()
        plan = try await manager.prepare()
        try digest.corruptPackage()
        await assertRuntimeUpdateFailure(.digestMismatch) {
            _ = try await manager.execute(plan: plan, confirmation: digest.confirmation(plan))
        }
        digest.cleanup()

        let signature = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        await signature.environment.setSignatureValid(false)
        manager = signature.manager()
        plan = try await manager.prepare()
        await assertRuntimeUpdateFailure(.packageSignatureInvalid) {
            _ = try await manager.execute(plan: plan, confirmation: signature.confirmation(plan))
        }
        signature.cleanup()

        let presenter = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        await presenter.environment.setHandoffBehavior(.reject)
        manager = presenter.manager()
        plan = try await manager.prepare()
        await assertRuntimeUpdateFailure(.installerHandoffFailed) {
            _ = try await manager.execute(plan: plan, confirmation: presenter.confirmation(plan))
        }
        presenter.cleanup()
        print("PASS apple-runtime-drift-and-integrity-guards")
    }

    func testPartialUnconfirmedAndUnknownOutcomesRemainDistinct() async throws {
        let configuration = try AppleRuntimeIntegrationConfiguration.load()

        let partial = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        await partial.environment.setHandoffBehavior(.partialReceipt)
        var manager = partial.manager()
        var plan = try await manager.prepare()
        var outcome = try await manager.execute(
            plan: plan,
            confirmation: partial.confirmation(plan)
        )
        guard case .partialUpdate = outcome.verification else {
            return XCTFail("Expected partial update")
        }
        partial.cleanup()

        let unconfirmed = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        await unconfirmed.environment.setHandoffBehavior(.unchanged)
        manager = unconfirmed.manager()
        plan = try await manager.prepare()
        outcome = try await manager.execute(
            plan: plan,
            confirmation: unconfirmed.confirmation(plan)
        )
        guard case .executedUnconfirmed = outcome.verification else {
            return XCTFail("Expected executed-unconfirmed")
        }
        unconfirmed.cleanup()

        let unknown = try await AppleRuntimeControlledFixture.make(configuration: configuration)
        defer { unknown.cleanup() }
        await unknown.environment.setHandoffBehavior(.failVerification)
        manager = unknown.manager()
        plan = try await manager.prepare()
        outcome = try await manager.execute(
            plan: plan,
            confirmation: unknown.confirmation(plan)
        )
        XCTAssertEqual(outcome.verification, .outcomeUnknown(.verificationFailed))
        print("PASS apple-runtime-partial-unconfirmed-unknown-outcomes")
    }
}

private extension LocalRuntimeDiscoverySnapshot {
    var installedFixtureVersion: AppleContainerVersion? {
        guard case .installed(let info) = versionState else { return nil }
        return info.version
    }
}

private func assertRuntimeUpdateFailure(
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
