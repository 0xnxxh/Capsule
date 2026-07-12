import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerResourceActionTests: XCTestCase {
    func testRendererUsesOnlyExactOfficialVolumeAndNetworkArgv() throws {
        let fixture = try makeFixture(sampledAt: 100)
        let adapter = AppleContainerResourceActionAdapter()
        let volumeCreate = try LocalVolumeCreateOptions(
            id: LocalVolumeResourceID("capsule-g7-volume-new"),
            sizeBytes: 1_024,
            labels: ["owner": "capsule"],
            driverOptions: ["quota": "strict"]
        )
        let networkCreate = try LocalNetworkCreateOptions(
            id: LocalNetworkResourceID("capsule-g7-network-new"),
            hostOnly: true,
            ipv4Subnet: "192.168.70.0/24",
            ipv6Subnet: "fd00:70::/64",
            labels: ["owner": "capsule"],
            options: ["mtu": "1500"]
        )

        XCTAssertEqual(
            try adapter.render(request(.volumeCreate(volumeCreate), fixture)).arguments,
            [
                "volume", "create", "--label", "owner=capsule",
                "--opt", "quota=strict", "-s", "1024", "capsule-g7-volume-new"
            ]
        )
        XCTAssertEqual(
            try adapter.render(request(.volumeDelete(volumeIdentity(fixture)), fixture)).arguments,
            ["volume", "delete", "capsule-g7-volume"]
        )
        XCTAssertEqual(
            try adapter.render(request(.volumePrune(binding(fixture)), fixture)).arguments,
            ["volume", "prune"]
        )
        XCTAssertEqual(
            try adapter.render(request(.networkCreate(networkCreate), fixture)).arguments,
            [
                "network", "create", "--internal", "--label", "owner=capsule",
                "--option", "mtu=1500", "--subnet", "192.168.70.0/24",
                "--subnet-v6", "fd00:70::/64", "capsule-g7-network-new"
            ]
        )
        XCTAssertEqual(
            try adapter.render(request(.networkDelete(networkIdentity(fixture)), fixture)).arguments,
            ["network", "delete", "capsule-g7-network"]
        )
        XCTAssertEqual(
            try adapter.render(request(.networkPrune(binding(fixture)), fixture)).arguments,
            ["network", "prune"]
        )
    }

    func testValidationRejectsUnsafeOptionsAndUnsupportedForceSurface() throws {
        XCTAssertThrowsError(
            try LocalVolumeCreateOptions(
                id: LocalVolumeResourceID("capsule-g7-volume"),
                sizeBytes: 0,
                labels: [:],
                driverOptions: [:]
            )
        )
        XCTAssertThrowsError(
            try LocalNetworkCreateOptions(
                id: LocalNetworkResourceID("capsule-g7-network"),
                hostOnly: false,
                ipv4Subnet: "not-a-cidr",
                ipv6Subnet: nil,
                labels: [:],
                options: [:]
            )
        )
        let fixture = try makeFixture(sampledAt: 100)
        let delete = try request(.volumeDelete(volumeIdentity(fixture)), fixture)
        XCTAssertFalse(delete.forceSupported)
    }

    func testImpactsBindDependenciesPruneCandidatesAndBlockUnsafeDispatch() async throws {
        let fixture = try makeFixture(sampledAt: 100, attached: true)
        let truth = ResourceActionTruthStub(
            captures: [fixture.inventory, fixture.inventory],
            details: [fixture.detail, fixture.detail]
        )
        let executor = ResourceActionExecutorStub()
        let audit = ResourceActionAuditStoreStub()
        let coordinator = AppleContainerResourceActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: audit
        )
        let plan = try await coordinator.prepare(
            intent: try intent(.volumeDelete(volumeIdentity(fixture)), fixture),
            sampledAt: fixture.inventory.attemptedAt
        )

        XCTAssertEqual(plan.impact.targets.map(\.id), ["capsule-g7-volume"])
        XCTAssertEqual(plan.impact.dependencies.map(\.id), ["capsule-g7-container"])
        XCTAssertTrue(plan.impact.inUse)
        XCTAssertTrue(plan.impact.irreversible)
        XCTAssertTrue(plan.impact.dataLossRisk)
        XCTAssertFalse(plan.impact.force)

        do {
            _ = try await coordinator.execute(
                plan: plan,
                confirmation: .init(plan: plan, previewConfirmed: true, elevatedConfirmed: true),
                revalidationSampledAt: fixture.inventory.attemptedAt
            )
            XCTFail("Expected attached volume dispatch block")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .resourceInUse)
        }
        let executionCount = await executor.executionCount()
        let blockedRecords = await audit.records()
        XCTAssertEqual(executionCount, 0)
        XCTAssertTrue(blockedRecords.contains { $0.kind == .localRuntimeMutationBlocked })

        let pruneFixture = try makeFixture(sampledAt: 200, attached: false)
        let drifted = try makeFixture(
            sampledAt: 300,
            attached: false,
            includeSecondUnusedVolume: true
        )
        let pruneTruth = ResourceActionTruthStub(
            captures: [pruneFixture.inventory, drifted.inventory],
            details: [pruneFixture.detail, drifted.detail]
        )
        let pruneCoordinator = AppleContainerResourceActionCoordinator(
            truth: pruneTruth,
            executor: executor,
            auditStore: audit
        )
        let prunePlan = try await pruneCoordinator.prepare(
            intent: try intent(.volumePrune(binding(pruneFixture)), pruneFixture),
            sampledAt: pruneFixture.inventory.attemptedAt
        )
        XCTAssertEqual(prunePlan.impact.targets.map(\.id), ["capsule-g7-volume"])
        do {
            _ = try await pruneCoordinator.execute(
                plan: prunePlan,
                confirmation: .init(
                    plan: prunePlan,
                    previewConfirmed: true,
                    elevatedConfirmed: true
                ),
                revalidationSampledAt: drifted.inventory.attemptedAt
            )
            XCTFail("Expected prune candidate drift")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .stateDrift)
        }
    }

    func testCoordinatorClassifiesOutcomesAndProducesRedactedHistoryProjection() async throws {
        let before = try makeFixture(sampledAt: 100, attached: false)
        let after = try makeFixture(sampledAt: 200, attached: false, includeVolume: false)
        let verified = try await executeDelete(before: before, after: after, status: 0)
        guard case .verified = verified.outcome.verification else {
            return XCTFail("Expected verified")
        }
        XCTAssertEqual(verified.outcome.history.action, "volumeDelete")
        XCTAssertEqual(verified.outcome.history.targets, ["capsule-g7-volume"])
        XCTAssertEqual(verified.outcome.history.outcome, "verified")

        let partial = try await executeDelete(before: before, after: after, status: 7)
        guard case .partialApplication = partial.outcome.verification else {
            return XCTFail("Expected partial application")
        }
        let serialized = partial.records.flatMap {
            [$0.summary] + $0.details.flatMap { [$0.key, $0.value] }
        }.joined(separator: " ")
        XCTAssertFalse(serialized.contains("stdout-canary"))
        XCTAssertFalse(serialized.contains("stderr-canary"))
        XCTAssertFalse(serialized.contains("--label"))
    }

    func testBuiltinNetworkAndDependencyDriftBlockBeforeDispatch() async throws {
        let builtin = try makeFixture(sampledAt: 100, builtinNetwork: true)
        let builtinCoordinator = AppleContainerResourceActionCoordinator(
            truth: ResourceActionTruthStub(captures: [builtin.inventory], details: []),
            executor: ResourceActionExecutorStub(),
            auditStore: ResourceActionAuditStoreStub()
        )
        do {
            _ = try await builtinCoordinator.prepare(
                intent: try intent(.networkDelete(networkIdentity(builtin)), builtin),
                sampledAt: builtin.inventory.attemptedAt
            )
            XCTFail("Expected protected builtin network")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .protectedResource)
        }

        let before = try makeFixture(sampledAt: 200, attached: false)
        let attached = try makeFixture(sampledAt: 300, attached: true)
        let executor = ResourceActionExecutorStub()
        let coordinator = AppleContainerResourceActionCoordinator(
            truth: ResourceActionTruthStub(
                captures: [before.inventory, attached.inventory],
                details: [before.detail, attached.detail]
            ),
            executor: executor,
            auditStore: ResourceActionAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: try intent(.volumeDelete(volumeIdentity(before)), before),
            sampledAt: before.inventory.attemptedAt
        )
        do {
            _ = try await coordinator.execute(
                plan: plan,
                confirmation: .init(plan: plan, previewConfirmed: true, elevatedConfirmed: true),
                revalidationSampledAt: attached.inventory.attemptedAt
            )
            XCTFail("Expected dependency drift")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .stateDrift)
        }
        let executionCount = await executor.executionCount()
        XCTAssertEqual(executionCount, 0)
    }

    func testOutcomeClassesCoverNotDispatchedUnknownUnconfirmedAndPartialSet() async throws {
        let before = try makeFixture(
            sampledAt: 100,
            attached: false,
            includeSecondUnusedVolume: true
        )
        let unchanged = try makeFixture(
            sampledAt: 200,
            attached: false,
            includeSecondUnusedVolume: true
        )
        let partialAfter = try makeFixture(
            sampledAt: 300,
            attached: false,
            includeVolume: false,
            includeSecondUnusedVolume: true
        )

        let notDispatched = try await executePrune(
            before: before,
            after: nil,
            executor: ResourceActionExecutorStub(
                failure: .localProcess(.cancelled),
                dispatchState: .notDispatched
            )
        )
        guard case .notDispatched(.localProcess(.cancelled)) = notDispatched else {
            return XCTFail("Expected cancelled not-dispatched outcome")
        }

        let unknown = try await executePrune(
            before: before,
            after: unchanged,
            executor: ResourceActionExecutorStub(
                failure: .localProcess(.ioFailure),
                dispatchState: .outcomeUnknown
            )
        )
        guard case .outcomeUnknown = unknown else {
            return XCTFail("Expected outcome unknown")
        }

        let unconfirmed = try await executePrune(
            before: before,
            after: unchanged,
            executor: ResourceActionExecutorStub(status: 0)
        )
        guard case .executedUnconfirmed = unconfirmed else {
            return XCTFail("Expected executed unconfirmed")
        }

        let partial = try await executePrune(
            before: before,
            after: partialAfter,
            executor: ResourceActionExecutorStub(status: 7)
        )
        guard case .partialApplication = partial else {
            return XCTFail("Expected partial prune application")
        }
    }

    private func executeDelete(
        before: ResourceActionFixture,
        after: ResourceActionFixture,
        status: Int32
    ) async throws -> (outcome: LocalResourceActionOutcome, records: [AuditRecord]) {
        let truth = ResourceActionTruthStub(
            captures: [before.inventory, before.inventory, after.inventory],
            details: [before.detail, before.detail]
        )
        let executor = ResourceActionExecutorStub(status: status)
        let audit = ResourceActionAuditStoreStub()
        let coordinator = AppleContainerResourceActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: audit
        )
        let plan = try await coordinator.prepare(
            intent: try intent(.volumeDelete(volumeIdentity(before)), before),
            sampledAt: before.inventory.attemptedAt
        )
        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(plan: plan, previewConfirmed: true, elevatedConfirmed: true),
            revalidationSampledAt: before.inventory.attemptedAt,
            verificationSampledAt: after.inventory.attemptedAt
        )
        return (outcome, await audit.records())
    }

    private func executePrune(
        before: ResourceActionFixture,
        after: ResourceActionFixture?,
        executor: ResourceActionExecutorStub
    ) async throws -> LocalRuntimeActionVerification {
        let captures = [before.inventory, before.inventory] + (after.map { [$0.inventory] } ?? [])
        let truth = ResourceActionTruthStub(
            captures: captures,
            details: [before.detail, before.detail]
        )
        let coordinator = AppleContainerResourceActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: ResourceActionAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: try intent(.volumePrune(binding(before)), before),
            sampledAt: before.inventory.attemptedAt
        )
        return try await coordinator.execute(
            plan: plan,
            confirmation: .init(plan: plan, previewConfirmed: true, elevatedConfirmed: true),
            revalidationSampledAt: before.inventory.attemptedAt,
            verificationSampledAt: after?.inventory.attemptedAt ?? before.inventory.attemptedAt
        ).verification
    }

    private func request(
        _ action: LocalResourceAction,
        _ fixture: ResourceActionFixture
    ) throws -> LocalResourceActionRequest {
        try LocalResourceActionRequest(
            executableURL: fixture.inventory.binding.binary.executableURL,
            binding: fixture.inventory.binding,
            action: action,
            baselineSampledAt: action.sampledAt,
            timeoutSeconds: 30
        )
    }

    private func intent(
        _ action: LocalResourceAction,
        _ fixture: ResourceActionFixture
    ) throws -> LocalResourceActionIntent {
        try LocalResourceActionIntent(
            expectedBinding: fixture.inventory.binding,
            action: action,
            timeoutSeconds: 30
        )
    }

    private func volumeIdentity(_ fixture: ResourceActionFixture) throws -> LocalVolumeIdentity {
        try LocalVolumeIdentity(
            binding: fixture.inventory.binding,
            sampledAt: fixture.inventory.volumes.provenance!.sampledAt,
            id: LocalVolumeResourceID("capsule-g7-volume")
        )
    }

    private func networkIdentity(_ fixture: ResourceActionFixture) throws -> LocalNetworkIdentity {
        try LocalNetworkIdentity(
            binding: fixture.inventory.binding,
            sampledAt: fixture.inventory.networks.provenance!.sampledAt,
            id: LocalNetworkResourceID("capsule-g7-network")
        )
    }

    private func binding(_ fixture: ResourceActionFixture) -> LocalResourceActionBinding {
        LocalResourceActionBinding(
            binding: fixture.inventory.binding,
            sampledAt: fixture.inventory.attemptedAt
        )
    }

    private func makeFixture(
        sampledAt: TimeInterval,
        attached: Bool = false,
        includeVolume: Bool = true,
        includeSecondUnusedVolume: Bool = false,
        builtinNetwork: Bool = false
    ) throws -> ResourceActionFixture {
        let date = Date(timeIntervalSince1970: sampledAt)
        let runtimeBinding = try makeBinding()
        let provenance = LocalRuntimeResourceProvenance(
            binding: runtimeBinding,
            sampledAt: date
        )
        let container = LocalContainerSummary(
            id: try LocalContainerResourceID("capsule-g7-container"),
            imageReference: "alpine:latest",
            state: .stopped,
            createdAt: nil,
            labels: [:],
            mountCount: attached ? 1 : 0,
            networkCount: attached ? 1 : 0
        )
        var volumes: [LocalVolumeSummary] = includeVolume ? [volume("capsule-g7-volume")] : []
        if includeSecondUnusedVolume { volumes.append(volume("capsule-g7-volume-two")) }
        let networks = [LocalNetworkSummary(
            id: try LocalNetworkResourceID("capsule-g7-network"),
            mode: "nat",
            createdAt: nil,
            labels: [:],
            plugin: "container-network-vmnet",
            ipv4Subnet: "192.168.64.0/24",
            ipv6Subnet: nil,
            isBuiltin: builtinNetwork
        )]
        return ResourceActionFixture(
            inventory: LocalRuntimeResourceInventory(
                binding: runtimeBinding,
                attemptedAt: date,
                containers: .available([container], provenance: provenance),
                images: .available([], provenance: provenance),
                volumes: .available(volumes, provenance: provenance),
                networks: .available(networks, provenance: provenance)
            ),
            detail: LocalContainerDetail(
                summary: container,
                mountSources: [],
                networkNames: attached ? ["capsule-g7-network"] : [],
                volumeNames: attached ? [try LocalVolumeResourceID("capsule-g7-volume")] : [],
                readOnly: false,
                runtimeHandler: nil
            )
        )
    }

    private func volume(_ name: String) -> LocalVolumeSummary {
        LocalVolumeSummary(
            id: try! LocalVolumeResourceID(name),
            driver: "local",
            format: "ext4",
            createdAt: nil,
            labels: [:],
            options: [:],
            sizeBytes: 1_024,
            isAnonymous: false
        )
    }

    private func makeBinding() throws -> AppleContainerRuntimeBinding {
        let executable = URL(fileURLWithPath: "/tmp/capsule-g7/container")
        return AppleContainerRuntimeBinding(
            host: AppleContainerHostPlatform(
                operatingSystemVersion: .init(majorVersion: 27, minorVersion: 0, patchVersion: 0),
                buildVersion: "fixture",
                architecture: "arm64"
            ),
            binary: AppleContainerBinaryIdentity(
                executableURL: executable,
                fileSystemIdentifier: "1:2",
                sizeBytes: 100,
                modificationDate: Date(timeIntervalSince1970: 10)
            ),
            surface: try AppleContainerCLISurface.proven(
                version: .init(
                    version: .parse("1.1.0"),
                    buildType: "release",
                    commit: "5973b9c"
                )
            ),
            service: AppleContainerServiceInfo(
                state: .running,
                apiServerVersion: "1.1.0",
                buildType: "release",
                commit: "server"
            )
        )
    }
}

private struct ResourceActionFixture {
    let inventory: LocalRuntimeResourceInventory
    let detail: LocalContainerDetail
}

private actor ResourceActionTruthStub: LocalRuntimeTruthReading {
    private var captures: [LocalRuntimeResourceInventory]
    private var details: [LocalContainerDetail]

    init(captures: [LocalRuntimeResourceInventory], details: [LocalContainerDetail]) {
        self.captures = captures
        self.details = details
    }

    func capture(sampledAt: Date, timeoutSeconds: Double) async throws
        -> LocalRuntimeResourceInventory {
        guard !captures.isEmpty else { throw LocalRuntimeActionFailure.truthUnavailable }
        return captures.removeFirst()
    }

    func inspectContainer(
        _ identity: LocalContainerIdentity,
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalContainerDetail {
        guard !details.isEmpty else { throw LocalRuntimeActionFailure.impactUnavailable }
        return details.removeFirst()
    }
}

private actor ResourceActionExecutorStub: LocalResourceActionExecuting {
    private let status: Int32
    private let failure: LocalRuntimeActionExecutionFailure?
    private var count = 0

    init(status: Int32 = 0) {
        self.status = status
        failure = nil
    }

    init(
        failure: LocalRuntimeActionFailure,
        dispatchState: LocalRuntimeActionDispatchState
    ) {
        status = 0
        self.failure = LocalRuntimeActionExecutionFailure(
            failure: failure,
            dispatchState: dispatchState
        )
    }

    func execute(_ request: LocalResourceActionRequest) async throws -> LocalProcessResult {
        count += 1
        if let failure { throw failure }
        let rendered = try AppleContainerResourceActionAdapter().render(request)
        return LocalProcessResult(
            requestID: request.id,
            executableURL: request.executableURL,
            arguments: rendered.arguments,
            standardOutput: "stdout-canary",
            standardError: "stderr-canary",
            terminationReason: .exit,
            terminationStatus: status,
            durationMilliseconds: 1
        )
    }

    func executionCount() -> Int { count }
}

private actor ResourceActionAuditStoreStub: LocalRuntimeAuditStoring {
    private var values: [AuditRecord] = []

    func appendAudit(_ record: AuditRecord) async throws { values.append(record) }
    func records() -> [AuditRecord] { values }
}
