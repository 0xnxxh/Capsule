import Foundation
import XCTest
@testable import CapsuleCore

final class LocalRuntimeDashboardDiagnosticsTests: XCTestCase {
    func testDashboardProjectsEveryDomainWithoutPersistingRuntimeItems() throws {
        let binding = try dashboardBinding()
        let sampledAt = Date(timeIntervalSince1970: 100)
        let provenance = LocalRuntimeResourceProvenance(
            binding: binding,
            sampledAt: sampledAt
        )
        let inventory = LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: sampledAt,
            containers: .available([], provenance: provenance),
            images: .partial(
                [],
                issues: [.item(index: 0, reason: .invalidField)],
                provenance: provenance
            ),
            volumes: .unavailable(
                .commandFailed,
                attemptedAt: sampledAt,
                binding: binding
            ),
            networks: .stale(
                [],
                reason: .commandFailed,
                provenance: provenance,
                attemptedAt: sampledAt.addingTimeInterval(10)
            ),
            registries: .unknown(binding: binding, attemptedAt: sampledAt)
        )
        let dashboard = LocalRuntimeDashboard(inventory: inventory)

        XCTAssertEqual(dashboard.cliVersion, "1.1.0")
        XCTAssertEqual(dashboard.capabilitySchemaVersion, 1)
        XCTAssertEqual(dashboard.service, .running)
        XCTAssertEqual(dashboard.containers.availability, .available)
        XCTAssertEqual(dashboard.images.availability, .partial)
        XCTAssertEqual(dashboard.images.issueCount, 1)
        XCTAssertEqual(dashboard.volumes.availability, .unavailable(.commandFailed))
        XCTAssertEqual(dashboard.networks.availability, .stale(.commandFailed))
        XCTAssertEqual(dashboard.registries.availability, .unknown)
    }

    func testDiagnosticsPreviewAndExportContainOnlyAllowlistedSummaries() throws {
        let binding = try dashboardBinding()
        let sampledAt = Date(timeIntervalSince1970: 100)
        let provenance = LocalRuntimeResourceProvenance(binding: binding, sampledAt: sampledAt)
        let inventory = LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: sampledAt,
            containers: .available([], provenance: provenance),
            images: .available([], provenance: provenance),
            volumes: .available([], provenance: provenance),
            networks: .available([], provenance: provenance),
            registries: .available([], provenance: provenance)
        )
        let history = [
            try LocalRuntimeHistoryEntry(
                action: .registryLogin,
                target: .init(kind: .registry, value: "10.0.0.1:5000"),
                occurredAt: sampledAt,
                outcome: .verified
            )
        ]
        let preview = LocalRuntimeDiagnostics.preview()
        XCTAssertEqual(preview.formatVersion, 1)
        XCTAssertTrue(preview.sections.contains(.runtimeSummary))
        XCTAssertTrue(preview.excludedCategories.contains(.host))
        XCTAssertTrue(preview.excludedCategories.contains(.ipAddress))
        XCTAssertTrue(preview.excludedCategories.contains(.username))
        XCTAssertTrue(preview.excludedCategories.contains(.path))
        XCTAssertTrue(preview.excludedCategories.contains(.secret))
        XCTAssertTrue(preview.excludedCategories.contains(.rawCommand))
        XCTAssertTrue(preview.excludedCategories.contains(.rawOutput))
        XCTAssertTrue(preview.excludedCategories.contains(.inspectPayload))

        let service = LocalRuntimeDiagnostics()
        let data = try service.data(
            dashboard: LocalRuntimeDashboard(inventory: inventory),
            history: history,
            generatedAt: Date(timeIntervalSince1970: 200)
        )
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("registryLogin"))
        XCTAssertFalse(text.contains("10.0.0.1"))
        XCTAssertFalse(text.contains(binding.binary.executableURL.path))
        XCTAssertFalse(text.contains("username"))
        XCTAssertFalse(text.contains("arguments"))
        XCTAssertFalse(text.contains("standardOutput"))
        XCTAssertFalse(text.contains("inspect"))
    }

    func testDiagnosticsExportIsAtomicAndLeavesNoPartialFileOnFailure() throws {
        let binding = try dashboardBinding()
        let sampledAt = Date(timeIntervalSince1970: 100)
        let provenance = LocalRuntimeResourceProvenance(binding: binding, sampledAt: sampledAt)
        let inventory = LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: sampledAt,
            containers: .available([], provenance: provenance),
            images: .available([], provenance: provenance),
            volumes: .available([], provenance: provenance),
            networks: .available([], provenance: provenance),
            registries: .available([], provenance: provenance)
        )
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "Capsule-Diagnostics-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let target = root.appendingPathComponent("diagnostics.json")
        try LocalRuntimeDiagnostics().export(
            dashboard: LocalRuntimeDashboard(inventory: inventory),
            history: [],
            to: target,
            generatedAt: Date(timeIntervalSince1970: 200)
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
        XCTAssertEqual(
            (try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions]
                as? NSNumber)?.intValue,
            0o600
        )

        let blocked = root.appendingPathComponent("blocked")
        try Data("occupied".utf8).write(to: blocked)
        let impossible = blocked.appendingPathComponent("diagnostics.json")
        XCTAssertThrowsError(
            try LocalRuntimeDiagnostics().export(
                dashboard: LocalRuntimeDashboard(inventory: inventory),
                history: [],
                to: impossible
            )
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: impossible.path))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0.contains(".tmp") || $0.contains(".staged") }
        XCTAssertTrue(leftovers.isEmpty)
    }
}

private func dashboardBinding() throws -> AppleContainerRuntimeBinding {
    AppleContainerRuntimeBinding(
        host: AppleContainerHostPlatform(
            operatingSystemVersion: .init(majorVersion: 27, minorVersion: 0, patchVersion: 0),
            buildVersion: "fixture-build",
            architecture: "arm64"
        ),
        binary: AppleContainerBinaryIdentity(
            executableURL: URL(fileURLWithPath: "/tmp/private/path/container"),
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
            commit: "server",
            appRoot: URL(fileURLWithPath: "/tmp/private/app")
        )
    )
}
