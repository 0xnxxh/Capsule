import Foundation
import XCTest
@testable import CapsuleCore

final class LocalRuntimeMetadataTests: XCTestCase {
    func testLegacyV1MigratesAtomicallyWithEmptyGate7Metadata() async throws {
        let fixture = try MetadataFixture()
        let legacy = """
        {
          "formatVersion": 1,
          "hosts": [],
          "credentialReferences": [],
          "knownHosts": [],
          "snapshots": [],
          "auditRecords": [],
          "commandSnippets": [],
          "settings": {"probeTimeoutSeconds":12,"preferDarkAppearance":true}
        }
        """
        try Data(legacy.utf8).write(to: fixture.metadataURL)

        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let migrated = await store.currentDocument()
        XCTAssertEqual(migrated.localRuntimeHistory, [])
        XCTAssertEqual(migrated.localRuntimePresets, [])
        XCTAssertEqual(migrated.localRuntimePreferences, .init())
        XCTAssertEqual(migrated.formatVersion, MetadataDocument.currentFormatVersion)

        let persisted = try JSONDecoder.capsule.decode(
            MetadataDocument.self,
            from: Data(contentsOf: fixture.metadataURL)
        )
        XCTAssertEqual(persisted, migrated)
    }

    func testLegacyMigrationWriteFailurePreservesOriginalBytes() throws {
        let fixture = try MetadataFixture()
        let legacy = """
        {
          "formatVersion": 1,
          "hosts": [],
          "credentialReferences": [],
          "knownHosts": [],
          "snapshots": [],
          "auditRecords": [],
          "commandSnippets": [],
          "settings": {"probeTimeoutSeconds":12,"preferDarkAppearance":true}
        }
        """
        let original = Data(legacy.utf8)
        try original.write(to: fixture.metadataURL)

        XCTAssertThrowsError(
            try MetadataStore(fileURL: fixture.metadataURL) { _, _ in
                throw CapsuleError.storageWriteFailed
            }
        )
        XCTAssertEqual(try Data(contentsOf: fixture.metadataURL), original)
    }

    func testHistoryRetentionFilterClearAndRedactedExport() async throws {
        let fixture = try MetadataFixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        try await store.updateLocalRuntimePreferences(
            LocalRuntimePreferences(historyRetentionLimit: 2)
        )
        let first = try history(
            action: .containerStart,
            target: .init(kind: .container, value: "capsule-one"),
            outcome: .verified,
            time: 100
        )
        let second = try history(
            action: .volumeDelete,
            target: .init(kind: .volume, value: "capsule-volume"),
            outcome: .partialApplication,
            time: 200
        )
        let third = try history(
            action: .registryLogin,
            target: .init(kind: .registry, value: "localhost:5000"),
            outcome: .executedUnconfirmed,
            time: 300
        )
        try await store.appendLocalRuntimeHistory(first)
        try await store.appendLocalRuntimeHistory(second)
        try await store.appendLocalRuntimeHistory(third)

        var document = await store.currentDocument()
        XCTAssertEqual(document.localRuntimeHistory.map(\.id), [second.id, third.id])
        let filtered = await store.localRuntimeHistory(
            matching: .init(actions: [.registryLogin], outcomes: [.executedUnconfirmed])
        )
        XCTAssertEqual(filtered, [third])

        let exported = try LocalRuntimeHistoryExporter.data(
            entries: document.localRuntimeHistory,
            exportedAt: Date(timeIntervalSince1970: 400)
        )
        let text = String(decoding: exported, as: UTF8.self)
        XCTAssertTrue(text.contains("registryLogin"))
        XCTAssertTrue(text.contains("localhost:5000"))
        XCTAssertFalse(text.contains("arguments"))
        XCTAssertFalse(text.contains("standardOutput"))
        XCTAssertFalse(text.contains("standardError"))
        XCTAssertFalse(text.contains("stdin"))
        XCTAssertFalse(text.contains("secret"))
        XCTAssertFalse(text.contains("auditRecords"))

        try await store.clearLocalRuntimeHistory()
        document = await store.currentDocument()
        XCTAssertTrue(document.localRuntimeHistory.isEmpty)
    }

    func testTypedPresetsRoundTripAndRejectArbitraryFields() async throws {
        let fixture = try MetadataFixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let preset = try LocalRuntimePreset(
            name: "Loopback login",
            payload: .registryLogin(
                endpoint: "localhost:5000",
                account: "capsule-user",
                scheme: .http
            )
        )
        try await store.createLocalRuntimePreset(preset)
        let reopened = try MetadataStore(fileURL: fixture.metadataURL)
        let reopenedDocument = await reopened.currentDocument()
        XCTAssertEqual(reopenedDocument.localRuntimePresets, [preset])

        let valid = try JSONEncoder.capsule.encode(preset)
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: valid) as? [String: Any]
        )
        object["command"] = "arbitrary command"
        object["stdin"] = "forbidden"
        object["secret"] = "forbidden"
        let invalid = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(
            try JSONDecoder.capsule.decode(LocalRuntimePreset.self, from: invalid)
        )

        object = try XCTUnwrap(JSONSerialization.jsonObject(with: valid) as? [String: Any])
        object["arguments"] = ["--password", "forbidden"]
        let arbitraryArguments = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(
            try JSONDecoder.capsule.decode(LocalRuntimePreset.self, from: arbitraryArguments)
        )
    }

    func testInvalidRestoreAndWriteFailurePreserveOldDiskAndMemory() async throws {
        let fixture = try MetadataFixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let baseline = try history(
            action: .imagePrune,
            target: .init(kind: .image, value: "unused-images"),
            outcome: .verified,
            time: 100
        )
        try await store.appendLocalRuntimeHistory(baseline)
        let original = await store.currentDocument()
        let bytes = try Data(contentsOf: fixture.metadataURL)

        var invalid = original
        invalid.localRuntimePreferences = .init(historyRetentionLimit: 0)
        invalid.localRuntimeHistory = [baseline]
        do {
            try await store.replaceDocument(invalid)
            XCTFail("Expected invalid document")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .invalidBackup)
        }
        let unchanged = await store.currentDocument()
        XCTAssertEqual(unchanged, original)
        XCTAssertEqual(try Data(contentsOf: fixture.metadataURL), bytes)

        let blocked = fixture.directory.appendingPathComponent("blocked")
        try Data("occupied".utf8).write(to: blocked)
        let blockedStore = try MetadataStore(
            fileURL: blocked.appendingPathComponent("metadata.json")
        )
        let blockedOriginal = await blockedStore.currentDocument()
        do {
            try await blockedStore.appendLocalRuntimeHistory(baseline)
            XCTFail("Expected atomic write failure")
        } catch {
            XCTAssertEqual(error as? CapsuleError, .storageWriteFailed)
        }
        let blockedUnchanged = await blockedStore.currentDocument()
        XCTAssertEqual(blockedUnchanged, blockedOriginal)
    }

    func testMetadataBackupRoundTripsGate7CollectionsWithoutSecrets() async throws {
        let fixture = try MetadataFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(
            masterPassword: Data("test-password".utf8),
            parameters: VaultKDFParameters(operationsLimit: 2, memoryLimit: 67_108_864)
        )
        let source = try MetadataStore(fileURL: fixture.metadataURL)
        try await source.appendLocalRuntimeHistory(
            history(
                action: .networkCreate,
                target: .init(kind: .network, value: "capsule-network"),
                outcome: .verified,
                time: 100
            )
        )
        try await source.createLocalRuntimePreset(
            LocalRuntimePreset(
                name: "Volume preset",
                payload: .volumeCreate(name: "capsule-volume", sizeBytes: 1_024)
            )
        )
        let backup = try await LocalBackupService(store: source, vault: vault).exportMetadata()
        let text = String(decoding: backup, as: UTF8.self)
        XCTAssertTrue(text.contains("localRuntimeHistory"))
        XCTAssertTrue(text.contains("localRuntimePresets"))
        XCTAssertFalse(text.lowercased().contains("password-stdin"))
        XCTAssertFalse(text.lowercased().contains("standardoutput"))

        let restoredURL = fixture.directory.appendingPathComponent("restored.json")
        let restored = try MetadataStore(fileURL: restoredURL)
        try await LocalBackupService(store: restored, vault: vault).restoreMetadata(backup)
        let restoredDocument = await restored.currentDocument()
        let sourceDocument = await source.currentDocument()
        XCTAssertEqual(restoredDocument.localRuntimeHistory, sourceDocument.localRuntimeHistory)
        XCTAssertEqual(restoredDocument.localRuntimePresets, sourceDocument.localRuntimePresets)
    }

    func testTypedHistoryProjectionRejectsOutcomeMismatchAndRegistryAccount() throws {
        let binding = try metadataRuntimeBinding()
        let sampledAt = Date(timeIntervalSince1970: 100)
        let endpoint = try LocalRegistryEndpoint("localhost:5000")
        let account = try LocalRegistryAccount("capsule-private-account")
        let request = try LocalRegistryActionRequest(
            executableURL: binding.binary.executableURL,
            binding: binding,
            action: .login(
                try LocalRegistryLoginOptions(
                    endpoint: endpoint,
                    account: account,
                    scheme: .http
                )
            ),
            baselineSampledAt: sampledAt,
            timeoutSeconds: 30
        )
        let plan = LocalRegistryActionPlan(
            request: request,
            impact: LocalRuntimeActionImpact(
                binding: binding,
                sampledAt: sampledAt,
                risk: .standard,
                targets: [.init(kind: .registry, id: endpoint.rawValue, state: "logged-out")],
                dependencies: [],
                running: false,
                inUse: false,
                force: false,
                irreversible: false,
                dataLossRisk: false,
                recoveryGuidance: "Log out when no longer needed."
            ),
            preview: .init(
                executableURL: binding.binary.executableURL,
                arguments: ["registry", "login", "--password-stdin", endpoint.rawValue]
            ),
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
        let outcome = LocalRegistryActionOutcome(
            planID: plan.id,
            requestID: request.id,
            processResult: nil,
            verification: .notDispatched(.localProcess(.cancelled)),
            auditPersistenceFailed: false,
            history: .init(
                action: "registryLogin",
                endpoint: endpoint.rawValue,
                account: account.rawValue,
                outcome: "notDispatched"
            )
        )

        let entry = try LocalRuntimeHistoryEntry.registry(plan: plan, outcome: outcome)
        XCTAssertEqual(entry.target.value, endpoint.rawValue)
        XCTAssertNotEqual(entry.target.value, account.rawValue)
        XCTAssertEqual(entry.outcome, .notDispatched)

        let mismatched = LocalRegistryActionOutcome(
            planID: UUID(),
            requestID: request.id,
            processResult: nil,
            verification: .verified(emptyInventory(binding: binding, sampledAt: sampledAt)),
            auditPersistenceFailed: false,
            history: outcome.history
        )
        XCTAssertThrowsError(
            try LocalRuntimeHistoryEntry.registry(plan: plan, outcome: mismatched)
        )
    }

    private func history(
        action: LocalRuntimeHistoryAction,
        target: LocalRuntimeHistoryTarget,
        outcome: LocalRuntimeHistoryOutcome,
        time: TimeInterval
    ) throws -> LocalRuntimeHistoryEntry {
        try LocalRuntimeHistoryEntry(
            action: action,
            target: target,
            occurredAt: Date(timeIntervalSince1970: time),
            outcome: outcome
        )
    }
}

private func metadataRuntimeBinding() throws -> AppleContainerRuntimeBinding {
    AppleContainerRuntimeBinding(
        host: .init(
            operatingSystemVersion: .init(majorVersion: 27, minorVersion: 0, patchVersion: 0),
            buildVersion: "fixture",
            architecture: "arm64"
        ),
        binary: .init(
            executableURL: URL(fileURLWithPath: "/tmp/container"),
            fileSystemIdentifier: "fixture",
            sizeBytes: 1,
            modificationDate: Date(timeIntervalSince1970: 1)
        ),
        surface: try .proven(
            version: .init(
                version: .parse("1.1.0"),
                buildType: "release",
                commit: "fixture"
            )
        ),
        service: .init(
            state: .running,
            apiServerVersion: "1.1.0",
            buildType: "release",
            commit: "fixture"
        )
    )
}

private func emptyInventory(
    binding: AppleContainerRuntimeBinding,
    sampledAt: Date
) -> LocalRuntimeResourceInventory {
    let provenance = LocalRuntimeResourceProvenance(binding: binding, sampledAt: sampledAt)
    return LocalRuntimeResourceInventory(
        binding: binding,
        attemptedAt: sampledAt,
        containers: .available([], provenance: provenance),
        images: .available([], provenance: provenance),
        volumes: .available([], provenance: provenance),
        networks: .available([], provenance: provenance),
        registries: .available([], provenance: provenance)
    )
}

private struct MetadataFixture {
    let directory: URL
    let metadataURL: URL
    let vaultURL: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "Capsule-Gate7-Metadata-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        metadataURL = directory.appendingPathComponent("metadata.json")
        vaultURL = directory.appendingPathComponent("credentials.vault")
    }
}
