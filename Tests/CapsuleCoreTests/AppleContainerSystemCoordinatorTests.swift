import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerSystemCoordinatorTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")

    func testStartReadinessFailureBlocksBeforeDispatch() async throws {
        let initial = try systemTruth(service: .unregistered, sampledAt: 100)
        let truth = SystemTruthStub(captures: [initial])
        let readiness = SystemReadinessStub(failure: .serviceStartReadinessUnavailable)
        let executor = SystemExecutorStub()
        let coordinator = AppleContainerSystemActionCoordinator(
            truth: truth,
            readiness: readiness,
            executor: executor,
            auditStore: SystemAuditStoreStub()
        )

        do {
            _ = try await coordinator.prepare(
                intent: LocalRuntimeSystemActionIntent(
                    expectedBinding: initial.binding,
                    action: .start(timeoutSeconds: 30, roots: .production),
                    timeoutSeconds: 60
                ),
                sampledAt: initial.sampledAt
            )
            XCTFail("Expected readiness failure")
        } catch {
            XCTAssertEqual(
                error as? LocalRuntimeActionFailure,
                .serviceStartReadinessUnavailable
            )
        }
        let readinessExecutionCount = await executor.executionCountValue()
        XCTAssertEqual(readinessExecutionCount, 0)
    }

    func testStopImpactBindsRunningResourcesAndVerifiesStoppedTruth() async throws {
        let running = try systemTruth(service: .running, sampledAt: 100)
        let stopped = try systemTruth(service: .stopped, sampledAt: 300)
        let truth = SystemTruthStub(captures: [running, running, stopped])
        let executor = SystemExecutorStub()
        let audit = SystemAuditStoreStub()
        let coordinator = AppleContainerSystemActionCoordinator(
            truth: truth,
            readiness: SystemReadinessStub(),
            executor: executor,
            auditStore: audit
        )
        let plan = try await coordinator.prepare(
            intent: LocalRuntimeSystemActionIntent(
                expectedBinding: running.binding,
                action: .stop,
                timeoutSeconds: 60
            ),
            sampledAt: running.sampledAt
        )

        XCTAssertEqual(plan.impact.affectedCount, 3)
        XCTAssertTrue(plan.impact.running)
        XCTAssertEqual(plan.impact.risk, .elevated)
        XCTAssertEqual(plan.preview.arguments, ["system", "stop"])

        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: true
            ),
            revalidationSampledAt: running.sampledAt,
            verificationSampledAt: stopped.sampledAt
        )

        guard case .verified = outcome.verification else {
            return XCTFail("Expected verified")
        }
    }

    func testServiceAndResourceDriftBlockStop() async throws {
        let running = try systemTruth(service: .running, sampledAt: 100)
        let drifted = try systemTruth(
            service: .running,
            sampledAt: 200,
            containers: ["capsule-g6-one", "capsule-g6-two", "capsule-g6-three"]
        )
        let truth = SystemTruthStub(captures: [running, drifted])
        let executor = SystemExecutorStub()
        let coordinator = AppleContainerSystemActionCoordinator(
            truth: truth,
            readiness: SystemReadinessStub(),
            executor: executor,
            auditStore: SystemAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: .init(
                expectedBinding: running.binding,
                action: .stop,
                timeoutSeconds: 60
            ),
            sampledAt: running.sampledAt
        )

        do {
            _ = try await coordinator.execute(
                plan: plan,
                confirmation: .init(
                    plan: plan,
                    previewConfirmed: true,
                    elevatedConfirmed: true
                ),
                revalidationSampledAt: drifted.sampledAt,
                verificationSampledAt: Date(timeIntervalSince1970: 300)
            )
            XCTFail("Expected drift")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .stateDrift)
        }
        let driftExecutionCount = await executor.executionCountValue()
        XCTAssertEqual(driftExecutionCount, 0)
    }

    private func systemTruth(
        service: AppleContainerServiceStateValue,
        sampledAt: TimeInterval,
        containers: [String] = ["capsule-g6-one", "capsule-g6-two"]
    ) throws -> LocalRuntimeSystemTruth {
        let binding = try makeBinding(service: service)
        let date = Date(timeIntervalSince1970: sampledAt)
        let provenance = LocalRuntimeResourceProvenance(
            binding: binding,
            sampledAt: date
        )
        let summaries = try containers.map { value in
            LocalContainerSummary(
                id: try LocalContainerResourceID(value),
                imageReference: "capsule-g6/image:one",
                state: .running,
                createdAt: nil,
                labels: [:],
                mountCount: 0,
                networkCount: 0
            )
        }
        let containerSnapshot: LocalRuntimeResourceSnapshot<LocalContainerSummary> =
            service == .running
            ? .available(summaries, provenance: provenance)
            : .unavailable(.serviceNotRunning, attemptedAt: date, binding: binding)
        let imageSnapshot: LocalRuntimeResourceSnapshot<LocalImageSummary> =
            service == .running
            ? .available([], provenance: provenance)
            : .unavailable(.serviceNotRunning, attemptedAt: date, binding: binding)
        return LocalRuntimeSystemTruth(
            binding: binding,
            sampledAt: date,
            inventory: LocalRuntimeResourceInventory(
                binding: binding,
                attemptedAt: date,
                containers: containerSnapshot,
                images: imageSnapshot
            )
        )
    }

    private func makeBinding(
        service: AppleContainerServiceStateValue
    ) throws -> AppleContainerRuntimeBinding {
        .init(
            host: .init(
                operatingSystemVersion: .init(
                    majorVersion: 27,
                    minorVersion: 0,
                    patchVersion: 0
                ),
                buildVersion: "fixture",
                architecture: "arm64"
            ),
            binary: .init(
                executableURL: binaryURL,
                fileSystemIdentifier: "1:2",
                sizeBytes: 100,
                modificationDate: Date(timeIntervalSince1970: 10)
            ),
            surface: try .proven(
                version: .init(
                    version: AppleContainerVersion.parse("1.1.0"),
                    buildType: "release",
                    commit: "5973b9c"
                )
            ),
            service: .init(
                state: service,
                apiServerVersion: service == .running ? "1.1.0" : nil,
                buildType: service == .running ? "release" : nil,
                commit: service == .running ? "server" : nil
            )
        )
    }
}

private actor SystemTruthStub: LocalRuntimeSystemTruthReading {
    private var captures: [LocalRuntimeSystemTruth]
    init(captures: [LocalRuntimeSystemTruth]) { self.captures = captures }
    func capture(sampledAt: Date) async throws -> LocalRuntimeSystemTruth {
        guard !captures.isEmpty else { throw LocalRuntimeActionFailure.truthUnavailable }
        return captures.removeFirst()
    }
}

private struct SystemReadinessStub: LocalRuntimeSystemStartReadinessProviding {
    let failure: LocalRuntimeActionFailure?
    init(failure: LocalRuntimeActionFailure? = nil) { self.failure = failure }
    func capture(
        binding: AppleContainerRuntimeBinding,
        roots: LocalRuntimeSystemRoots
    ) throws -> LocalRuntimeSystemStartReadiness {
        if let failure { throw failure }
        return try LocalRuntimeSystemStartReadiness(
            initImageReference: LocalImageReference(
                "ghcr.io/apple/containerization/vminit:0.35.0"
            ),
            initImageDigest: "sha256:abc",
            manifestDigest: "sha256:def",
            snapshotURL: URL(fileURLWithPath: "/tmp/snapshot"),
            snapshotInfoURL: URL(fileURLWithPath: "/tmp/snapshot-info"),
            defaultKernelURL: URL(fileURLWithPath: "/tmp/default.kernel-arm64")
        )
    }
}

private actor SystemExecutorStub: LocalRuntimeSystemActionExecuting {
    private var count = 0
    func execute(
        _ request: LocalRuntimeSystemActionRequest
    ) async throws -> LocalProcessResult {
        count += 1
        let rendered = try AppleContainerSystemActionAdapter().render(request)
        return LocalProcessResult(
            requestID: request.id,
            executableURL: request.executableURL,
            arguments: rendered.arguments,
            standardOutput: "",
            standardError: "",
            terminationReason: .exit,
            terminationStatus: 0,
            durationMilliseconds: 5
        )
    }
    func executionCountValue() -> Int { count }
}

private actor SystemAuditStoreStub: LocalRuntimeAuditStoring {
    func appendAudit(_ record: AuditRecord) async throws {}
}
