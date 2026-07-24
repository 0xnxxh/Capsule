import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

final class ToolsSettingsPresentationTests: XCTestCase {
    @MainActor
    func testUpdateCommandDelegatesToOwnedUpdater() {
        var checkCount = 0
        let updater = CapsuleUpdateController(checkAction: {
            checkCount += 1
        })

        updater.checkForUpdates()

        XCTAssertEqual(checkCount, 1)
    }

    func testUpdateDistributionContractUsesVersionedGitHubRelease() throws {
        let infoPlist = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Resources/Info.plist"
            ),
            encoding: .utf8
        )
        let package = try String(
            contentsOf: repositoryRoot.appendingPathComponent("Package.swift"),
            encoding: .utf8
        )

        XCTAssertTrue(package.contains("sparkle-project/Sparkle"))
        XCTAssertTrue(package.contains(".product(name: \"Sparkle\""))
        XCTAssertTrue(
            infoPlist.contains(
                "https://github.com/0xnxxh/Capsule/releases/latest/download/appcast.xml"
            )
        )
        XCTAssertTrue(infoPlist.contains("SUPublicEDKey"))
        XCTAssertTrue(infoPlist.contains("SUEnableDownloaderSystemProfiling"))
    }

    func testSettingsSectionsHaveStableCompleteIdentity() {
        XCTAssertEqual(
            SettingsSection.allCases.map(\.rawValue),
            ["general", "security", "localData", "terminal"]
        )
        XCTAssertEqual(SettingsSection.general.symbol, "gearshape")
        XCTAssertEqual(SettingsSection.security.symbol, "checkmark.shield")
        XCTAssertEqual(SettingsSection.localData.symbol, "externaldrive")
        XCTAssertEqual(SettingsSection.terminal.symbol, "apple.terminal")
    }

    func testToolsLayoutStacksBelowDesktopWidth() {
        XCTAssertEqual(ToolsWorkspaceLayout(width: 899), .stacked)
        XCTAssertEqual(ToolsWorkspaceLayout(width: 900), .split)
    }

    func testToolsVisualFixtureSelectsStateThemeLanguageAndRealisticData() throws {
        let fixture = VisualUIFixtureConfiguration(environment: [
            "CAPSULE_TOOLS_UI_FIXTURE": "1",
            "CAPSULE_TOOLS_UI_STATE": "local-data",
            "CAPSULE_TOOLS_UI_THEME": "light",
            "CAPSULE_TOOLS_UI_LANGUAGE": "simplifiedChinese"
        ])
        let document = try ToolsUIFixture.document()

        XCTAssertEqual(fixture.kind, .tools)
        XCTAssertEqual(fixture.toolsState, .localData)
        XCTAssertEqual(fixture.toolsState.destination, .settings)
        XCTAssertEqual(fixture.toolsState.settingsSection, .localData)
        XCTAssertEqual(fixture.appearance, .light)
        XCTAssertEqual(fixture.language, .simplifiedChinese)
        XCTAssertEqual(document.commandSnippets.count, 3)
        XCTAssertEqual(document.auditRecords.count, 5)
        XCTAssertEqual(document.credentialReferences.count, 2)
        XCTAssertEqual(document.knownHosts.count, 1)
    }

    func testSnippetFilterKeepsRiskEnvironmentAndTextTyped() throws {
        let production = try CommandSnippet(
            name: "Service status",
            summary: "Inspect a service",
            commandTemplate: "systemctl status {{service}} --no-pager",
            variables: [
                CommandSnippetVariable(
                    key: "service",
                    label: "Service",
                    kind: .text,
                    required: true
                )
            ],
            riskLevel: .low,
            allowedEnvironments: [.production, .staging]
        )
        let development = try CommandSnippet(
            name: "Package updates",
            summary: "List available packages",
            commandTemplate: "apt list --upgradable",
            variables: [],
            riskLevel: .medium,
            allowedEnvironments: [.development]
        )

        XCTAssertEqual(
            SnippetLibraryFilter(query: "service").apply(to: [development, production]),
            [production]
        )
        XCTAssertEqual(
            SnippetLibraryFilter(risk: .medium).apply(to: [production, development]),
            [development]
        )
        XCTAssertEqual(
            SnippetLibraryFilter(environment: .production).apply(
                to: [development, production]
            ),
            [production]
        )
    }

    func testAuditFilterKeepsHostOutcomeKindAndSummaryScopes() {
        let hostID = UUID()
        let success = AuditRecord(
            kind: .probeSucceeded,
            hostID: hostID,
            outcome: .success,
            summary: "Host probe completed"
        )
        let failure = AuditRecord(
            kind: .remoteCommandFailed,
            outcome: .failure,
            summary: "Command failed"
        )

        XCTAssertEqual(
            AuditLogFilter(hostID: hostID).apply(to: [failure, success]),
            [success]
        )
        XCTAssertEqual(
            AuditLogFilter(query: "command", outcome: .failure).apply(
                to: [success, failure]
            ),
            [failure]
        )
        XCTAssertEqual(
            AuditLogFilter(kind: .probeSucceeded).apply(to: [failure, success]),
            [success]
        )
    }

    func testToolsCopyResolvesInEnglishAndSimplifiedChinese() {
        for key in [
            "snippet.library.title",
            "snippet.editor.title.new",
            "audit.title",
            "audit.clear.title",
            "settings.section.general",
            "settings.section.security",
            "settings.section.localData",
            "settings.section.terminal",
            "settings.terminal.fixed.detail"
        ] {
            let english = CapsuleCopy.localized(
                key,
                locale: Locale(identifier: "en")
            )
            let chinese = CapsuleCopy.localized(
                key,
                locale: Locale(identifier: "zh-Hans")
            )
            XCTAssertNotEqual(english, key)
            XCTAssertNotEqual(chinese, key)
            XCTAssertNotEqual(english, chinese)
        }
    }

    func testOwnedToolsViewsUseSharedSurfacesAndNoSystemFallbacks() throws {
        let source = try ["CommandSnippetViews.swift", "AuditSettingsViews.swift"]
            .map(source(named:))
            .joined(separator: "\n")

        for marker in [
            "snippet.library",
            "snippet.editor",
            "snippet.delete.review",
            "audit.workspace",
            "audit.clear.review",
            "settings.workspace",
            "settings.section."
        ] {
            XCTAssertTrue(source.contains(marker), marker)
        }
        for forbidden in [
            "ContentUnavailableView(",
            "Form {",
            ".formStyle(",
            ".borderedProminent",
            ".confirmationDialog(",
            ".alert("
        ] {
            XCTAssertFalse(source.contains(forbidden), forbidden)
        }
        XCTAssertTrue(source.contains("if hostID == nil"))
        XCTAssertTrue(source.contains("TerminalPasteSafetyPolicy.maximumBytes"))
        XCTAssertTrue(source.contains("settings.terminal.fixed.detail"))
        XCTAssertGreaterThanOrEqual(
            source.components(separatedBy: "CapsuleSearchField(").count - 1,
            2
        )
        XCTAssertFalse(source.contains("CapsuleField(label: copy(\"snippet.search.label\")"))
        XCTAssertFalse(source.contains("CapsuleField(label: copy(\"audit.search.label\")"))
        XCTAssertTrue(source.contains(".environment(\\.locale, locale)"))
    }

    private func source(named name: String) throws -> String {
        try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/\(name)"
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
