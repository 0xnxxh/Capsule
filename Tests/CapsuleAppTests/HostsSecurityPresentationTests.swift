import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

final class HostsSecurityPresentationTests: XCTestCase {
    func testHostHealthProjectsTruthStatesWithoutOptimisticFallback() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let hostID = UUID()
        let failure = ProbeFailure(
            stage: .authentication,
            code: "AUTH_REJECTED",
            message: "Authentication was rejected"
        )

        XCTAssertEqual(HostHealth(snapshot: nil, now: now).freshness, .neverRefreshed)

        let unavailable = HostSnapshot(
            hostID: hostID,
            sampledAt: nil,
            lastAttemptedAt: now,
            failure: failure
        )
        XCTAssertEqual(HostHealth(snapshot: unavailable, now: now).state, .offline)
        XCTAssertEqual(HostHealth(snapshot: unavailable, now: now).freshness, .unavailable)

        let lastKnown = HostSnapshot(
            hostID: hostID,
            sampledAt: now.addingTimeInterval(-30),
            lastAttemptedAt: now,
            cpuPercent: 12,
            failure: failure
        )
        XCTAssertEqual(HostHealth(snapshot: lastKnown, now: now).state, .offline)
        XCTAssertEqual(HostHealth(snapshot: lastKnown, now: now).freshness, .lastKnown)

        let stale = HostSnapshot(
            hostID: hostID,
            sampledAt: now.addingTimeInterval(-HostRefreshPolicy.staleInterval - 1),
            cpuPercent: 12
        )
        XCTAssertEqual(HostHealth(snapshot: stale, now: now).state, .stale)

        let warning = HostSnapshot(
            hostID: hostID,
            sampledAt: now,
            memoryPercent: 85
        )
        XCTAssertEqual(HostHealth(snapshot: warning, now: now).state, .warning)

        let healthy = HostSnapshot(
            hostID: hostID,
            sampledAt: now,
            cpuPercent: 12,
            memoryPercent: 20,
            diskPercent: 30
        )
        XCTAssertEqual(HostHealth(snapshot: healthy, now: now).state, .healthy)
    }

    func testOwnedHostAndSecurityFlowsUseWorkbenchComponents() throws {
        let source = try ownedFiles.map(source(named:)).joined(separator: "\n")

        for marker in [
            "host.editor",
            "vault.sheet",
            "trust.sheet",
            "passphrase.sheet",
            "workspace.host-tabs",
            "host.snapshot.loading",
            "host.snapshot.never",
            "host.snapshot.offline",
            "host.snapshot.fresh",
            "host.activity.viewAll",
            "host.connection.knownHost"
        ] {
            XCTAssertTrue(source.contains(marker), marker)
        }

        let surfaces = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/DesignSystem/CapsuleSurfaces.swift"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(surfaces.contains("feature.notice"))
        XCTAssertFalse(surfaces.contains("security.error-overlay"))
        XCTAssertGreaterThanOrEqual(
            source.components(separatedBy: ".capsuleSheet(").count - 1,
            4
        )
        XCTAssertTrue(source.contains(".environment(\\.locale, locale)"))

        for forbidden in [
            "Form {",
            ".formStyle(",
            ".borderedProminent",
            "ContentUnavailableView(",
            ".confirmationDialog(",
            ".alert("
        ] {
            XCTAssertFalse(source.contains(forbidden), forbidden)
        }
    }

    func testRestoreReviewsAndOneTimeSecretClearingRemainExplicit() throws {
        let security = try source(named: "SecuritySheets.swift")
        let settings = try source(named: "AuditSettingsViews.swift")

        XCTAssertTrue(security.contains("vault.restore.review"))
        XCTAssertTrue(settings.contains("settings.metadata-restore.review"))
        XCTAssertGreaterThanOrEqual(
            security.components(separatedBy: "OneTimeSecretInput.take").count - 1,
            5
        )
        XCTAssertTrue(security.contains("interactiveDismissDisabled"))
    }

    func testHostCopyCoversEnglishAndSimplifiedChineseStateLabels() {
        XCTAssertEqual(
            CapsuleCopy.localized(
                "host.snapshot.offline.title",
                locale: Locale(identifier: "en")
            ),
            "Host Offline"
        )
        XCTAssertEqual(
            CapsuleCopy.localized(
                "host.snapshot.never.title",
                locale: Locale(identifier: "zh-Hans")
            ),
            "从未刷新"
        )
    }

    private let ownedFiles = [
        "HostEditorSheet.swift",
        "SecuritySheets.swift",
        "WorkspaceView.swift",
        "HostDetailView.swift",
        "HostRail.swift"
    ]

    private func source(named fileName: String) throws -> String {
        try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/\(fileName)"
            ),
            encoding: .utf8
        )
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
