import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerRegistryTests: XCTestCase {
    func testEndpointNormalizationAndRegistryListSchemaAcrossReleasedLanes() throws {
        XCTAssertEqual(
            try LocalRegistryEndpoint("docker.io").rawValue,
            "registry-1.docker.io"
        )
        XCTAssertEqual(
            try LocalRegistryEndpoint("LOCALHOST:5000").rawValue,
            "localhost:5000"
        )
        XCTAssertEqual(
            try LocalRegistryEndpoint("[::1]:5000").rawValue,
            "[::1]:5000"
        )
        XCTAssertThrowsError(try LocalRegistryEndpoint("https://registry.example"))
        XCTAssertThrowsError(try LocalRegistryEndpoint("registry.example/path"))
        XCTAssertThrowsError(try LocalRegistryAccount("bad\naccount"))

        for version in ["1.0.0", "1.1.0"] {
            let binding = try makeRegistryBinding(version: version)
            let request = try registryReadRequest(binding: binding)
            let adapter = AppleContainerResourceAdapter()
            XCTAssertEqual(
                try adapter.render(request).arguments,
                ["registry", "list", "--format", "json"]
            )
            let output = """
            [{
              "id":"registry-1.docker.io",
              "name":"registry-1.docker.io",
              "username":"capsule-user",
              "creationDate":"2026-07-12T01:00:00Z",
              "modificationDate":"2026-07-12T02:00:00Z",
              "labels":{}
            }]
            """
            let payload = try adapter.parse(
                LocalProcessResult(
                    requestID: request.id,
                    executableURL: request.executableURL,
                    arguments: ["registry", "list", "--format", "json"],
                    standardOutput: output,
                    standardError: "",
                    terminationReason: .exit,
                    terminationStatus: 0,
                    durationMilliseconds: 1
                ),
                for: request
            )
            guard case .registries(let snapshot) = payload else {
                return XCTFail("Expected registry snapshot")
            }
            XCTAssertEqual(snapshot.availability, .available)
            XCTAssertEqual(snapshot.values.count, 1)
            XCTAssertEqual(snapshot.values[0].endpoint.rawValue, "registry-1.docker.io")
            XCTAssertEqual(snapshot.values[0].account.rawValue, "capsule-user")
            XCTAssertEqual(snapshot.provenance?.binding, binding)
        }
    }

    func testRegistryParserKeepsValidMetadataAndNeverAcceptsSecretFields() throws {
        let binding = try makeRegistryBinding()
        let request = try registryReadRequest(binding: binding)
        let output = """
        [
          {
            "name":"localhost:5000",
            "username":"loopback-user",
            "creationDate":1783820000,
            "modificationDate":1783821000,
            "password":"must-not-be-consumed"
          },
          {"name":"bad/path","username":"bad","creationDate":1,"modificationDate":2}
        ]
        """
        let payload = try AppleContainerResourceAdapter().parse(
            LocalProcessResult(
                requestID: request.id,
                executableURL: request.executableURL,
                arguments: ["registry", "list", "--format", "json"],
                standardOutput: output,
                standardError: "",
                terminationReason: .exit,
                terminationStatus: 0,
                durationMilliseconds: 1
            ),
            for: request
        )
        guard case .registries(let snapshot) = payload else {
            return XCTFail("Expected registry snapshot")
        }
        XCTAssertEqual(snapshot.availability, .partial)
        XCTAssertEqual(snapshot.values.map(\.endpoint.rawValue), ["localhost:5000"])
        XCTAssertEqual(snapshot.issues, [.item(index: 1, reason: .invalidField)])
        XCTAssertFalse(String(describing: snapshot.values[0]).contains("must-not-be-consumed"))
    }

    func testRegistryCapabilitiesAreProvenOnlyForReleasedSurface() throws {
        for version in ["1.0.0", "1.1.0"] {
            let surface = try makeRegistryBinding(version: version).surface
            XCTAssertTrue(surface.supports(.registryList))
            XCTAssertTrue(surface.supports(.registryLogin))
            XCTAssertTrue(surface.supports(.registryLogout))
            XCTAssertEqual(surface.commandPath(for: .registryLogin), ["registry", "login"])
            XCTAssertEqual(surface.requirement(for: .registryList).output, .json)
        }
    }
}

final class LocalRegistrySecretInputTests: XCTestCase {
    func testAdapterUsesExactPasswordStdinArgvAndRedactedSecretContract() async throws {
        let executable = try fixtureExecutableURL()
        let binding = try makeRegistryBinding(executableURL: executable)
        let options = try LocalRegistryLoginOptions(
            endpoint: LocalRegistryEndpoint("localhost:5000"),
            account: LocalRegistryAccount("capsule-user"),
            scheme: .http
        )
        let request = try LocalRegistryActionRequest(
            executableURL: executable,
            binding: binding,
            action: .login(options),
            baselineSampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 5
        )
        let generated = "fixture-\(UUID().uuidString)"
        let secret = try OneShotRegistrySecret(generated)
        let rendered = try AppleContainerRegistryActionAdapter().renderLogin(
            request,
            secret: secret
        )

        XCTAssertEqual(
            rendered.base.arguments,
            [
                "registry", "login", "--scheme", "http", "--username",
                "capsule-user", "--password-stdin", "localhost:5000"
            ]
        )
        XCTAssertEqual(rendered.base.environment, .empty)
        XCTAssertFalse(rendered.base.arguments.joined().contains(generated))
        XCTAssertFalse(String(describing: rendered).contains(generated))
        XCTAssertFalse(String(reflecting: rendered).contains(generated))

        let result = try await LocalRegistrySecretInputRunner().execute(rendered)
        XCTAssertEqual(result.terminationStatus, 0)
        XCTAssertEqual(result.standardOutput, String(generated.utf8.count))
        await XCTAssertThrowsErrorAsync(try await secret.take())
    }

    func testCancellationClosesInputAndLeavesNoTrackedActivity() async throws {
        let executable = try fixtureExecutableURL()
        let binding = try makeRegistryBinding(executableURL: executable)
        let options = try LocalRegistryLoginOptions(
            endpoint: LocalRegistryEndpoint("delay.local"),
            account: LocalRegistryAccount("capsule-user"),
            scheme: .auto
        )
        let request = try LocalRegistryActionRequest(
            executableURL: executable,
            binding: binding,
            action: .login(options),
            baselineSampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 5
        )
        let runner = LocalRegistrySecretInputRunner()
        let rendered = try AppleContainerRegistryActionAdapter().renderLogin(
            request,
            secret: OneShotRegistrySecret("fixture-\(UUID().uuidString)")
        )
        let task = Task { try await runner.execute(rendered) }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertEqual(error as? LocalProcessFailure, .cancelled)
        }
        let activity = await runner.activity()
        XCTAssertEqual(activity.activeOperations, 0)
    }
}

final class AppleContainerRegistryCoordinatorTests: XCTestCase {
    func testLoginPlanDoesNotContainSecretAndFreshMetadataVerifies() async throws {
        let before = try registryInventory(sampledAt: 100, registries: [])
        let after = try registryInventory(
            sampledAt: 200,
            registries: [registrySummary(endpoint: "localhost:5000", account: "capsule-user")]
        )
        let truth = RegistryTruthStub(captures: [before, before, after])
        let executor = RegistryExecutorStub(status: 0)
        let audit = RegistryAuditStoreStub()
        let coordinator = AppleContainerRegistryActionCoordinator(
            truth: truth,
            executor: executor,
            auditStore: audit
        )
        let action = LocalRegistryAction.login(
            try LocalRegistryLoginOptions(
                endpoint: LocalRegistryEndpoint("localhost:5000"),
                account: LocalRegistryAccount("capsule-user"),
                scheme: .http
            )
        )
        let plan = try await coordinator.prepare(
            intent: LocalRegistryActionIntent(
                expectedBinding: before.binding,
                action: action,
                timeoutSeconds: 5
            ),
            sampledAt: before.attemptedAt
        )
        let generated = "fixture-\(UUID().uuidString)"
        XCTAssertFalse(String(reflecting: plan).contains(generated))
        XCTAssertEqual(
            plan.preview.arguments,
            [
                "registry", "login", "--scheme", "http", "--username",
                "capsule-user", "--password-stdin", "localhost:5000"
            ]
        )
        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(plan: plan, previewConfirmed: true, elevatedConfirmed: false),
            secret: OneShotRegistrySecret(generated),
            revalidationSampledAt: before.attemptedAt,
            verificationSampledAt: after.attemptedAt
        )
        guard case .verified = outcome.verification else {
            return XCTFail("Expected verified login")
        }
        XCTAssertEqual(outcome.history.action, "registryLogin")
        XCTAssertEqual(outcome.history.endpoint, "localhost:5000")
        XCTAssertEqual(outcome.history.account, "capsule-user")
        let serialized = await audit.records().flatMap {
            [$0.summary] + $0.details.flatMap { [$0.key, $0.value] }
        }.joined(separator: " ")
        XCTAssertFalse(serialized.contains(generated))
        XCTAssertFalse(serialized.contains("stdout-canary"))
        XCTAssertFalse(serialized.contains("stderr-canary"))
    }

    func testLogoutAccountReplacementDriftBlocksBeforeDispatch() async throws {
        let initial = try registryInventory(
            sampledAt: 100,
            registries: [registrySummary(endpoint: "registry.example", account: "owner-a")]
        )
        let replaced = try registryInventory(
            sampledAt: 200,
            registries: [registrySummary(endpoint: "registry.example", account: "owner-b")]
        )
        let executor = RegistryExecutorStub(status: 0)
        let audit = RegistryAuditStoreStub()
        let coordinator = AppleContainerRegistryActionCoordinator(
            truth: RegistryTruthStub(captures: [initial, replaced]),
            executor: executor,
            auditStore: audit
        )
        let identity = try registryIdentity(initial.registries.values[0], inventory: initial)
        let plan = try await coordinator.prepare(
            intent: LocalRegistryActionIntent(
                expectedBinding: initial.binding,
                action: .logout(identity),
                timeoutSeconds: 5
            ),
            sampledAt: initial.attemptedAt
        )
        do {
            _ = try await coordinator.execute(
                plan: plan,
                confirmation: .init(plan: plan, previewConfirmed: true, elevatedConfirmed: true),
                secret: nil,
                revalidationSampledAt: replaced.attemptedAt
            )
            XCTFail("Expected registry identity drift")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .stateDrift)
        }
        let count = await executor.executionCount()
        XCTAssertEqual(count, 0)
        let hasBlockedRecord = await audit.hasBlockedRecord()
        XCTAssertTrue(hasBlockedRecord)
    }

    func testLogoutAllowsFreshSampleWhenCredentialIdentityIsStable() async throws {
        let initial = try registryInventory(
            sampledAt: 100,
            registries: [registrySummary(endpoint: "registry.example", account: "owner-a")]
        )
        let refreshed = try registryInventory(
            sampledAt: 200,
            registries: [registrySummary(endpoint: "registry.example", account: "owner-a")]
        )
        let after = try registryInventory(sampledAt: 300, registries: [])
        let executor = RegistryExecutorStub(status: 0)
        let coordinator = AppleContainerRegistryActionCoordinator(
            truth: RegistryTruthStub(captures: [initial, refreshed, after]),
            executor: executor,
            auditStore: RegistryAuditStoreStub()
        )
        let identity = try registryIdentity(initial.registries.values[0], inventory: initial)
        let plan = try await coordinator.prepare(
            intent: LocalRegistryActionIntent(
                expectedBinding: initial.binding,
                action: .logout(identity),
                timeoutSeconds: 5
            ),
            sampledAt: initial.attemptedAt
        )
        let outcome = try await coordinator.execute(
            plan: plan,
            confirmation: .init(
                plan: plan,
                previewConfirmed: true,
                elevatedConfirmed: true
            ),
            secret: nil,
            revalidationSampledAt: refreshed.attemptedAt,
            verificationSampledAt: after.attemptedAt
        )
        guard case .verified = outcome.verification else {
            return XCTFail("Expected stable credential identity to survive fresh sampling")
        }
        let executionCount = await executor.executionCount()
        XCTAssertEqual(executionCount, 1)
    }

    func testLoginOutcomeDistinguishesUnconfirmedAndPartialApplication() async throws {
        let before = try registryInventory(sampledAt: 100, registries: [])
        let unchanged = try registryInventory(sampledAt: 200, registries: [])
        let applied = try registryInventory(
            sampledAt: 300,
            registries: [registrySummary(endpoint: "localhost:5000", account: "capsule-user")]
        )
        let unconfirmed = try await executeLogin(
            before: before,
            after: unchanged,
            status: 0
        )
        guard case .executedUnconfirmed = unconfirmed else {
            return XCTFail("Expected executed unconfirmed")
        }
        let partial = try await executeLogin(
            before: before,
            after: applied,
            status: 7
        )
        guard case .partialApplication = partial else {
            return XCTFail("Expected partial application")
        }
    }

    private func executeLogin(
        before: LocalRuntimeResourceInventory,
        after: LocalRuntimeResourceInventory,
        status: Int32
    ) async throws -> LocalRuntimeActionVerification {
        let coordinator = AppleContainerRegistryActionCoordinator(
            truth: RegistryTruthStub(captures: [before, before, after]),
            executor: RegistryExecutorStub(status: status),
            auditStore: RegistryAuditStoreStub()
        )
        let plan = try await coordinator.prepare(
            intent: LocalRegistryActionIntent(
                expectedBinding: before.binding,
                action: .login(try LocalRegistryLoginOptions(
                    endpoint: LocalRegistryEndpoint("localhost:5000"),
                    account: LocalRegistryAccount("capsule-user"),
                    scheme: .http
                )),
                timeoutSeconds: 5
            ),
            sampledAt: before.attemptedAt
        )
        return try await coordinator.execute(
            plan: plan,
            confirmation: .init(plan: plan, previewConfirmed: true, elevatedConfirmed: false),
            secret: OneShotRegistrySecret("fixture-\(UUID().uuidString)"),
            revalidationSampledAt: before.attemptedAt,
            verificationSampledAt: after.attemptedAt
        ).verification
    }
}

private func registryReadRequest(
    binding: AppleContainerRuntimeBinding
) throws -> AppleContainerResourceReadRequest {
    try AppleContainerResourceReadRequest(
        executableURL: binding.binary.executableURL,
        binding: binding,
        operation: .listRegistries,
        sampledAt: Date(timeIntervalSince1970: 100),
        timeoutSeconds: 5
    )
}

private func makeRegistryBinding(
    version: String = "1.1.0",
    executableURL: URL = URL(fileURLWithPath: "/tmp/capsule-g7/container")
) throws -> AppleContainerRuntimeBinding {
    AppleContainerRuntimeBinding(
        host: AppleContainerHostPlatform(
            operatingSystemVersion: .init(majorVersion: 27, minorVersion: 0, patchVersion: 0),
            buildVersion: "fixture",
            architecture: "arm64"
        ),
        binary: AppleContainerBinaryIdentity(
            executableURL: executableURL,
            fileSystemIdentifier: "1:2",
            sizeBytes: 100,
            modificationDate: Date(timeIntervalSince1970: 10)
        ),
        surface: try AppleContainerCLISurface.proven(
            version: .init(
                version: .parse(version),
                buildType: "release",
                commit: version == "1.1.0" ? "5973b9c" : "ee848e3"
            )
        ),
        service: AppleContainerServiceInfo(
            state: .running,
            apiServerVersion: version,
            buildType: "release",
            commit: "server"
        )
    )
}

private func fixtureExecutableURL() throws -> URL {
    let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let known = packageRoot.appendingPathComponent(
        ".build/out/Products/Debug/CapsuleAppleRuntimeFixture"
    )
    if FileManager.default.isExecutableFile(atPath: known.path) { return known }
    var directory = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    for _ in 0..<6 {
        let candidate = directory.appendingPathComponent("CapsuleAppleRuntimeFixture")
        if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
        directory.deleteLastPathComponent()
    }
    throw LocalProcessFailure.launchFailed
}

private func registrySummary(endpoint: String, account: String) throws -> LocalRegistrySummary {
    LocalRegistrySummary(
        endpoint: try LocalRegistryEndpoint(endpoint),
        account: try LocalRegistryAccount(account),
        createdAt: Date(timeIntervalSince1970: 10),
        modifiedAt: Date(timeIntervalSince1970: 20)
    )
}

private func registryInventory(
    sampledAt: TimeInterval,
    registries: [LocalRegistrySummary]
) throws -> LocalRuntimeResourceInventory {
    let binding = try makeRegistryBinding()
    let date = Date(timeIntervalSince1970: sampledAt)
    let provenance = LocalRuntimeResourceProvenance(binding: binding, sampledAt: date)
    return LocalRuntimeResourceInventory(
        binding: binding,
        attemptedAt: date,
        containers: .available([], provenance: provenance),
        images: .available([], provenance: provenance),
        volumes: .available([], provenance: provenance),
        networks: .available([], provenance: provenance),
        registries: .available(registries, provenance: provenance)
    )
}

private func registryIdentity(
    _ summary: LocalRegistrySummary,
    inventory: LocalRuntimeResourceInventory
) throws -> LocalRegistryIdentity {
    try LocalRegistryIdentity(
        binding: inventory.binding,
        sampledAt: inventory.registries.provenance!.sampledAt,
        endpoint: summary.endpoint,
        account: summary.account,
        modifiedAt: summary.modifiedAt
    )
}

private actor RegistryTruthStub: LocalRuntimeTruthReading {
    private var captures: [LocalRuntimeResourceInventory]

    init(captures: [LocalRuntimeResourceInventory]) { self.captures = captures }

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

private actor RegistryExecutorStub: LocalRegistryActionExecuting {
    private let status: Int32
    private var count = 0

    init(status: Int32) { self.status = status }

    func executeLogin(
        _ request: LocalRegistryActionRequest,
        secret: OneShotRegistrySecret
    ) async throws -> LocalProcessResult {
        count += 1
        _ = try await secret.take()
        return result(request)
    }

    func executeLogout(
        _ request: LocalRegistryActionRequest
    ) async throws -> LocalProcessResult {
        count += 1
        return result(request)
    }

    func executionCount() -> Int { count }

    private func result(_ request: LocalRegistryActionRequest) -> LocalProcessResult {
        let arguments = try! AppleContainerRegistryActionAdapter().preview(request).arguments
        return LocalProcessResult(
            requestID: request.id,
            executableURL: request.executableURL,
            arguments: arguments,
            standardOutput: "stdout-canary",
            standardError: "stderr-canary",
            terminationReason: .exit,
            terminationStatus: status,
            durationMilliseconds: 1
        )
    }
}

private actor RegistryAuditStoreStub: LocalRuntimeAuditStoring {
    private var values: [AuditRecord] = []

    func appendAudit(_ record: AuditRecord) async throws { values.append(record) }
    func records() -> [AuditRecord] { values }
    func hasBlockedRecord() -> Bool {
        values.contains { $0.kind == .localRuntimeMutationBlocked }
    }
}

private func XCTAssertThrowsErrorAsync<T>(
    _ expression: @autoclosure () async throws -> T,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        _ = try await expression()
        XCTFail("Expected error", file: file, line: line)
    } catch {}
}
