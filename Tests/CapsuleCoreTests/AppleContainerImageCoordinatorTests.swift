import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerImageCoordinatorTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")

    func testDeleteImpactBindsExactImageAndContainerDependencies() async throws {
        let initial = try inventory(sampledAt: 100, includeImage: true)
        let truth = ImageTruthStub(captures: [initial])
        let executor = ImageExecutorStub()
        let coordinator = AppleContainerImageActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: ImageAuditStoreStub()
        )
        let intent = try LocalRuntimeImageActionIntent(
            expectedBinding: initial.binding,
            action: .delete(imageIdentity(initial), force: true),
            timeoutSeconds: 30
        )

        let plan = try await coordinator.prepare(
            intent: intent,
            sampledAt: initial.attemptedAt
        )

        XCTAssertEqual(
            plan.impact.targets.map(\.id),
            ["capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"]
        )
        XCTAssertEqual(plan.impact.targets.map(\.state), ["sha256:abc"])
        XCTAssertEqual(plan.impact.dependencies.map(\.id), ["capsule-g6-container"])
        XCTAssertTrue(plan.impact.inUse)
        XCTAssertTrue(plan.impact.force)
        XCTAssertTrue(plan.impact.irreversible)
        XCTAssertTrue(plan.impact.dataLossRisk)
    }

    func testImageDriftBlocksBeforeDispatch() async throws {
        let initial = try inventory(sampledAt: 100, includeImage: true)
        let drifted = try inventory(sampledAt: 200, includeImage: false)
        let truth = ImageTruthStub(captures: [initial, drifted])
        let executor = ImageExecutorStub()
        let coordinator = AppleContainerImageActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: ImageAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: try LocalRuntimeImageActionIntent(
                expectedBinding: initial.binding,
                action: .delete(imageIdentity(initial), force: false),
                timeoutSeconds: 30
            ),
            sampledAt: initial.attemptedAt
        )

        do {
            _ = try await coordinator.execute(
                plan: plan,
                confirmation: .init(
                    plan: plan,
                    previewConfirmed: true,
                    elevatedConfirmed: true
                ),
                revalidationSampledAt: drifted.attemptedAt,
                verificationSampledAt: Date(timeIntervalSince1970: 300)
            )
            XCTFail("Expected drift")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .stateDrift)
        }
        let count = await executor.executionCount()
        XCTAssertEqual(count, 0)
    }

    func testDefaultRegistryDriftBlocksTagBeforeDispatch() async throws {
        let initial = try inventory(sampledAt: 100, includeImage: true)
        let revalidated = try inventory(sampledAt: 200, includeImage: true)
        let resolver = ImageReferenceResolverStub(domains: ["docker.io", "registry.example"])
        let executor = ImageExecutorStub()
        let coordinator = AppleContainerImageActionCoordinator(
            truth: ImageTruthStub(captures: [initial, revalidated]),
            executor: executor,
            referenceResolver: resolver,
            auditStore: ImageAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: .init(
                expectedBinding: initial.binding,
                action: .tag(
                    imageIdentity(initial),
                    target: LocalImageReference("capsule-g6/tag:one")
                ),
                timeoutSeconds: 30
            ),
            sampledAt: initial.attemptedAt
        )
        XCTAssertEqual(
            plan.preview.arguments.last,
            "docker.io/capsule-g6/tag:one"
        )

        do {
            _ = try await coordinator.execute(
                plan: plan,
                confirmation: .init(
                    plan: plan,
                    previewConfirmed: true,
                    elevatedConfirmed: false
                ),
                revalidationSampledAt: revalidated.attemptedAt,
                verificationSampledAt: Date(timeIntervalSince1970: 300)
            )
            XCTFail("Expected registry drift")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .stateDrift)
        }
        let executionCount = await executor.executionCount()
        XCTAssertEqual(executionCount, 0)
    }

    func testStreamingProgressAndVerifiedOutcome() async throws {
        let before = try inventory(sampledAt: 100, includeImage: false)
        let after = try inventory(sampledAt: 300, includeImage: true)
        let registry = try LocalRuntimeRegistryAuthorization.controlledAnonymousLoopback(
            host: "capsule-g6-run-123.localhost",
            port: 55000,
            runID: "capsule-g6-run-123"
        )
        let truth = ImageTruthStub(captures: [before, before, after])
        let executor = ImageExecutorStub()
        await executor.setEvents([
            .chunk(.init(
                sequence: 0,
                stream: .standardOutput,
                bytes: Data("progress".utf8)
            )),
            .truncated(.init(sequence: 1, stream: .standardError))
        ])
        let audit = ImageAuditStoreStub()
        let coordinator = AppleContainerImageActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: audit
        )
        let action = LocalRuntimeImageAction.pull(
            reference: try LocalImageReference(
                "capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"
            ),
            platform: nil,
            registry: registry
        )
        let plan = try await coordinator.prepare(
            intent: try LocalRuntimeImageActionIntent(
                expectedBinding: before.binding,
                action: action,
                timeoutSeconds: 30
            ),
            sampledAt: before.attemptedAt
        )
        let events = ImageEventRecorder()

        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: false
            ),
            revalidationSampledAt: before.attemptedAt,
            verificationSampledAt: after.attemptedAt,
            onEvent: { await events.append($0) }
        )

        guard case .verified = outcome.verification else {
            return XCTFail("Expected verified")
        }
        let captured = await events.values()
        XCTAssertEqual(captured.count, 2)
        XCTAssertEqual(outcome.processResult?.truncatedStreams, [.standardError])
    }

    func testStreamingCancellationAfterDispatchIsOutcomeUnknown() async throws {
        let initial = try inventory(sampledAt: 100, includeImage: false)
        let registry = try LocalRuntimeRegistryAuthorization.controlledAnonymousLoopback(
            host: "capsule-g6-run-123.localhost",
            port: 55000,
            runID: "capsule-g6-run-123"
        )
        let truth = ImageTruthStub(captures: [initial, initial, initial])
        let executor = ImageExecutorStub()
        await executor.setFailure(
            .init(
                failure: .localProcess(.cancelled),
                dispatchState: .outcomeUnknown
            )
        )
        let coordinator = AppleContainerImageActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: ImageAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: try LocalRuntimeImageActionIntent(
                expectedBinding: initial.binding,
                action: .pull(
                    reference: LocalImageReference(
                        "capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"
                    ),
                    platform: nil,
                    registry: registry
                ),
                timeoutSeconds: 30
            ),
            sampledAt: initial.attemptedAt
        )

        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: false
            ),
            revalidationSampledAt: initial.attemptedAt,
            verificationSampledAt: Date(timeIntervalSince1970: 300)
        )

        guard case .outcomeUnknown = outcome.verification else {
            return XCTFail("Expected unknown")
        }
    }

    func testNonZeroExitWithAppliedTruthIsPartialApplication() async throws {
        let before = try inventory(sampledAt: 100, includeImage: false)
        let after = try inventory(sampledAt: 300, includeImage: true)
        let registry = try LocalRuntimeRegistryAuthorization.controlledAnonymousLoopback(
            host: "capsule-g6-run-123.localhost",
            port: 55000,
            runID: "capsule-g6-run-123"
        )
        let executor = ImageExecutorStub()
        await executor.setTerminationStatus(17)
        let coordinator = AppleContainerImageActionCoordinator(
            truth: ImageTruthStub(captures: [before, before, after]),
            executor: executor,
            auditStore: ImageAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: .init(
                expectedBinding: before.binding,
                action: .pull(
                    reference: LocalImageReference(
                        "capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"
                    ),
                    platform: nil,
                    registry: registry
                ),
                timeoutSeconds: 30
            ),
            sampledAt: before.attemptedAt
        )

        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: false
            ),
            revalidationSampledAt: before.attemptedAt,
            verificationSampledAt: after.attemptedAt
        )
        guard case .partialApplication(_, .commandFailed(exitStatus: 17)) =
            outcome.verification else {
            return XCTFail("Expected partial application")
        }
    }

    func testPushExitZeroRemainsExecutedUnconfirmedWithoutRemoteTruth() async throws {
        let initial = try inventory(sampledAt: 100, includeImage: true)
        let after = try inventory(sampledAt: 300, includeImage: true)
        let registry = try LocalRuntimeRegistryAuthorization.controlledAnonymousLoopback(
            host: "capsule-g6-run-123.localhost",
            port: 55000,
            runID: "capsule-g6-run-123"
        )
        let coordinator = AppleContainerImageActionCoordinator(
            truth: ImageTruthStub(captures: [initial, initial, after]),
            executor: ImageExecutorStub(),
            auditStore: ImageAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: .init(
                expectedBinding: initial.binding,
                action: .push(imageIdentity(initial), registry: registry),
                timeoutSeconds: 30
            ),
            sampledAt: initial.attemptedAt
        )

        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: false
            ),
            revalidationSampledAt: initial.attemptedAt,
            verificationSampledAt: after.attemptedAt
        )
        guard case .executedUnconfirmed(_, .postActionVerificationFailed) =
            outcome.verification else {
            return XCTFail("Expected unconfirmed push")
        }
    }

    func testAuthenticatedRegistryCredentialDriftBlocksPushBeforeDispatch() async throws {
        let initial = try authenticatedInventory(
            sampledAt: 100,
            account: "capsule-g7-run-123-account"
        )
        let drifted = try authenticatedInventory(
            sampledAt: 200,
            account: "capsule-g7-run-123-replacement"
        )
        let registry = try LocalRuntimeRegistryAuthorization.controlledAuthenticatedLoopback(
            identity: registryIdentity(initial),
            runID: "capsule-g7-run-123"
        )
        let executor = ImageExecutorStub()
        let coordinator = AppleContainerImageActionCoordinator(
            truth: ImageTruthStub(captures: [initial, drifted]),
            executor: executor,
            auditStore: ImageAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: .init(
                expectedBinding: initial.binding,
                action: .push(authenticatedImageIdentity(initial), registry: registry),
                timeoutSeconds: 30
            ),
            sampledAt: initial.attemptedAt
        )

        do {
            _ = try await coordinator.execute(
                plan: plan,
                confirmation: .init(
                    plan: plan,
                    previewConfirmed: true,
                    elevatedConfirmed: false
                ),
                revalidationSampledAt: drifted.attemptedAt,
                verificationSampledAt: Date(timeIntervalSince1970: 300)
            )
            XCTFail("Expected credential drift")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .stateDrift)
        }
        let executionCount = await executor.executionCount()
        XCTAssertEqual(executionCount, 0)
    }

    func testPrunePlansExactCandidatesAndVerifiesTheirRemoval() async throws {
        let before = try pruneInventory(sampledAt: 100, includeDangling: true)
        let after = try pruneInventory(sampledAt: 300, includeDangling: false)
        let truth = ImageTruthStub(captures: [before, before, after])
        let coordinator = AppleContainerImageActionCoordinator(
            truth: truth,
            executor: ImageExecutorStub(),
            pruneTruth: ImagePruneTruthStub(
                targets: [
                    .init(
                        kind: .image,
                        id: "deadbeef",
                        state: "sha256:deadbeef"
                    )
                ]
            ),
            auditStore: ImageAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: .init(
                expectedBinding: before.binding,
                action: .prune(allUnused: false),
                timeoutSeconds: 30
            ),
            sampledAt: before.attemptedAt
        )

        XCTAssertEqual(plan.impact.targets.map(\.id), ["deadbeef"])
        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: true
            ),
            revalidationSampledAt: before.attemptedAt,
            verificationSampledAt: after.attemptedAt
        )
        guard case .verified = outcome.verification else {
            return XCTFail("Expected verified prune")
        }
    }

    private func inventory(
        sampledAt: TimeInterval,
        includeImage: Bool
    ) throws -> LocalRuntimeResourceInventory {
        let binding = try makeBinding()
        let date = Date(timeIntervalSince1970: sampledAt)
        let provenance = LocalRuntimeResourceProvenance(
            binding: binding,
            sampledAt: date
        )
        let image = LocalImageSummary(
            reference: try LocalImageReference(
                "capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"
            ),
            digest: "sha256:abc",
            createdAt: nil,
            variants: []
        )
        let container = LocalContainerSummary(
            id: try LocalContainerResourceID("capsule-g6-container"),
            imageReference: "capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one",
            state: .stopped,
            createdAt: nil,
            labels: [:],
            mountCount: 0,
            networkCount: 0
        )
        return LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: date,
            containers: .available([container], provenance: provenance),
            images: .available(includeImage ? [image] : [], provenance: provenance)
        )
    }

    private func imageIdentity(
        _ inventory: LocalRuntimeResourceInventory
    ) throws -> LocalImageIdentity {
        try LocalImageIdentity(
            binding: inventory.binding,
            sampledAt: inventory.images.provenance!.sampledAt,
            reference: LocalImageReference(
                "capsule-g6-run-123.localhost:55000/capsule-g6-run-123-image:one"
            ),
            digest: "sha256:abc"
        )
    }

    private func authenticatedInventory(
        sampledAt: TimeInterval,
        account: String
    ) throws -> LocalRuntimeResourceInventory {
        let base = try inventory(sampledAt: sampledAt, includeImage: true)
        let provenance = LocalRuntimeResourceProvenance(
            binding: base.binding,
            sampledAt: base.attemptedAt
        )
        return LocalRuntimeResourceInventory(
            binding: base.binding,
            attemptedAt: base.attemptedAt,
            containers: .available([], provenance: provenance),
            images: .available(
                [
                    LocalImageSummary(
                        reference: try LocalImageReference(
                            "capsule-g7-run-123.localhost:55000/capsule-g7-run-123/image:one"
                        ),
                        digest: "sha256:abc",
                        createdAt: nil,
                        variants: []
                    )
                ],
                provenance: provenance
            ),
            registries: .available(
                [
                    LocalRegistrySummary(
                        endpoint: try LocalRegistryEndpoint(
                            "capsule-g7-run-123.localhost:55000"
                        ),
                        account: try LocalRegistryAccount(account),
                        createdAt: Date(timeIntervalSince1970: 10),
                        modifiedAt: Date(timeIntervalSince1970: 20)
                    )
                ],
                provenance: provenance
            )
        )
    }

    private func authenticatedImageIdentity(
        _ inventory: LocalRuntimeResourceInventory
    ) throws -> LocalImageIdentity {
        guard let value = inventory.images.values.first,
              let sampledAt = inventory.images.provenance?.sampledAt else {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
        return try LocalImageIdentity(
            binding: inventory.binding,
            sampledAt: sampledAt,
            reference: value.reference,
            digest: value.digest
        )
    }

    private func registryIdentity(
        _ inventory: LocalRuntimeResourceInventory
    ) throws -> LocalRegistryIdentity {
        guard let value = inventory.registries.values.first,
              let sampledAt = inventory.registries.provenance?.sampledAt else {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
        return try LocalRegistryIdentity(
            binding: inventory.binding,
            sampledAt: sampledAt,
            endpoint: value.endpoint,
            account: value.account,
            modifiedAt: value.modifiedAt
        )
    }

    private func pruneInventory(
        sampledAt: TimeInterval,
        includeDangling: Bool
    ) throws -> LocalRuntimeResourceInventory {
        let binding = try makeBinding()
        let date = Date(timeIntervalSince1970: sampledAt)
        let provenance = LocalRuntimeResourceProvenance(
            binding: binding,
            sampledAt: date
        )
        let dangling = LocalImageSummary(
            reference: try LocalImageReference("deadbeef"),
            digest: "sha256:deadbeef",
            createdAt: nil,
            variants: []
        )
        return LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: date,
            containers: .available([], provenance: provenance),
            images: .available(
                includeDangling ? [dangling] : [],
                provenance: provenance
            )
        )
    }

    private func makeBinding() throws -> AppleContainerRuntimeBinding {
        AppleContainerRuntimeBinding(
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
                state: .running,
                apiServerVersion: "1.1.0",
                buildType: "release",
                commit: "server"
            )
        )
    }
}

private actor ImageTruthStub: LocalRuntimeTruthReading {
    private var captures: [LocalRuntimeResourceInventory]

    init(captures: [LocalRuntimeResourceInventory]) {
        self.captures = captures
    }

    func capture(
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeResourceInventory {
        guard !captures.isEmpty else { throw LocalRuntimeActionFailure.truthUnavailable }
        return captures.removeFirst()
    }

    func inspectContainer(
        _ identity: LocalContainerIdentity,
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalContainerDetail {
        throw LocalRuntimeActionFailure.impactUnavailable
    }
}

private actor ImageExecutorStub: LocalRuntimeImageActionExecuting {
    private var count = 0
    private var failure: LocalRuntimeActionExecutionFailure?
    private var events: [LocalProcessStreamEvent] = []
    private var terminationStatus: Int32 = 0

    func execute(
        _ request: LocalRuntimeImageActionRequest,
        onEvent: @escaping @Sendable (LocalProcessStreamEvent) async -> Void
    ) async throws -> LocalRuntimeImageExecutionResult {
        count += 1
        if let failure { throw failure }
        for event in events { await onEvent(event) }
        if !request.action.requiresStreaming {
            let rendered = try AppleContainerImageActionAdapter()
                .renderOneShot(request)
            return .oneShot(
                LocalProcessResult(
                    requestID: request.id,
                    executableURL: request.executableURL,
                    arguments: rendered.arguments,
                    standardOutput: "",
                    standardError: "",
                    terminationReason: .exit,
                    terminationStatus: terminationStatus,
                    durationMilliseconds: 5
                )
            )
        }
        let rendered = try AppleContainerImageActionAdapter().renderStreaming(request)
        return .streaming(
            LocalStreamingProcessResult(
                requestID: request.id,
                executableURL: request.executableURL,
                arguments: rendered.arguments,
                failure: nil,
                terminationReason: .exit,
            terminationStatus: terminationStatus,
                durationMilliseconds: 5,
                standardOutputBytes: 8,
                standardErrorBytes: 0,
                truncatedStreams: events.compactMap {
                    if case .truncated(let value) = $0 { return value.stream }
                    return nil
                }.reduce(into: Set<LocalProcessOutputStream>()) { $0.insert($1) }
            )
        )
    }

    func setFailure(_ failure: LocalRuntimeActionExecutionFailure?) {
        self.failure = failure
    }
    func setEvents(_ events: [LocalProcessStreamEvent]) { self.events = events }
    func setTerminationStatus(_ status: Int32) { terminationStatus = status }
    func executionCount() -> Int { count }
}

private actor ImageAuditStoreStub: LocalRuntimeAuditStoring {
    func appendAudit(_ record: AuditRecord) async throws {}
}

private actor ImageReferenceResolverStub: LocalRuntimeImageReferenceResolving {
    private var domains: [String]

    init(domains: [String]) { self.domains = domains }

    func resolveTagTarget(
        _ reference: LocalImageReference,
        binding: AppleContainerRuntimeBinding,
        timeoutSeconds: Double
    ) async throws -> LocalImageReference {
        guard !domains.isEmpty else { throw LocalRuntimeActionFailure.truthUnavailable }
        return try LocalImageReference("\(domains.removeFirst())/\(reference.rawValue)")
    }
}

private struct ImagePruneTruthStub: LocalRuntimeImagePruneTruthProviding {
    let targets: [LocalRuntimeActionImpactObject]

    func targets(
        binding: AppleContainerRuntimeBinding,
        allUnused: Bool,
        containers: [LocalContainerSummary]
    ) throws -> [LocalRuntimeActionImpactObject] {
        targets
    }

    func contains(
        binding: AppleContainerRuntimeBinding,
        targets: [LocalRuntimeActionImpactObject]
    ) throws -> Bool {
        false
    }
}

private actor ImageEventRecorder {
    private var stored: [LocalProcessStreamEvent] = []
    func append(_ event: LocalProcessStreamEvent) { stored.append(event) }
    func values() -> [LocalProcessStreamEvent] { stored }
}
