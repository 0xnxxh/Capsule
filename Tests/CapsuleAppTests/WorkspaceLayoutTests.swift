import XCTest
@testable import CapsuleApp

final class WorkspaceLayoutTests: XCTestCase {
    func testBreakpointProjectionMatchesDesignContract() {
        XCTAssertEqual(WorkspaceLayoutMode(width: 1_440), .expansive)
        XCTAssertEqual(WorkspaceLayoutMode(width: 1_180), .desktop)
        XCTAssertEqual(WorkspaceLayoutMode(width: 961), .compact)
        XCTAssertEqual(WorkspaceLayoutMode(width: 960), .narrow)
        XCTAssertEqual(WorkspaceLayoutMode(width: 760), .narrow)

        XCTAssertEqual(WorkspaceLayoutMode.expansive.sidebarWidth, 216)
        XCTAssertEqual(WorkspaceLayoutMode.desktop.railWidth, 276)
        XCTAssertEqual(WorkspaceLayoutMode.compact.sidebarWidth, 68)
        XCTAssertFalse(WorkspaceLayoutMode.narrow.keepsContextNavigationVisible)
    }

    func testSidebarChromeRespectsPersistedExpansionAndNarrowOverlay() {
        let wideExpanded = SidebarChrome.resolve(width: 1_200, sidebarExpanded: true)
        XCTAssertTrue(wideExpanded.showsDockedLabels)
        XCTAssertEqual(wideExpanded.dockedWidth, 216)
        XCTAssertFalse(wideExpanded.requiresOverlayForLabels)

        let wideCollapsed = SidebarChrome.resolve(width: 1_200, sidebarExpanded: false)
        XCTAssertFalse(wideCollapsed.showsDockedLabels)
        XCTAssertEqual(wideCollapsed.dockedWidth, 68)
        XCTAssertFalse(wideCollapsed.requiresOverlayForLabels)

        let narrowExpanded = SidebarChrome.resolve(width: 800, sidebarExpanded: true)
        XCTAssertFalse(narrowExpanded.showsDockedLabels)
        XCTAssertEqual(narrowExpanded.dockedWidth, 58)
        XCTAssertTrue(narrowExpanded.requiresOverlayForLabels)
        XCTAssertEqual(narrowExpanded.labeledWidth, 216)

        let narrowCollapsed = SidebarChrome.resolve(width: 800, sidebarExpanded: false)
        XCTAssertFalse(narrowCollapsed.showsDockedLabels)
        XCTAssertEqual(narrowCollapsed.dockedWidth, 58)
        XCTAssertTrue(narrowCollapsed.requiresOverlayForLabels)
    }

    func testLocalRuntimeNavigationHasStableCompleteIdentity() {
        XCTAssertEqual(
            LocalRuntimeSection.allCases,
            [
                .dashboard, .containers, .images, .volumes, .networks,
                .registries, .system, .history, .diagnostics
            ]
        )
        XCTAssertEqual(
            Set(LocalRuntimeSection.allCases.map(\.id)).count,
            LocalRuntimeSection.allCases.count
        )
        XCTAssertTrue(
            LocalRuntimeSection.allCases.allSatisfy {
                !$0.copyKey.isEmpty && !$0.symbol.isEmpty
            }
        )
        XCTAssertEqual(
            CapsuleCopy.localized(
                LocalRuntimeSection.containers.copyKey,
                locale: Locale(identifier: "zh-Hans")
            ),
            "容器"
        )
    }

    func testHostWorkspaceTabsMatchInformationArchitecture() {
        XCTAssertEqual(
            HostWorkspaceSection.allCases,
            [.overview, .docker, .commands, .terminal, .audit]
        )
        XCTAssertEqual(
            CapsuleCopy.localized(
                HostWorkspaceSection.commands.copyKey,
                locale: Locale(identifier: "zh-Hans")
            ),
            "命令"
        )
    }

    func testMainWindowFixtureSupportsResponsiveMatrixMinimums() {
        let fixture = DesignSystemGalleryFixture(environment: [
            "CAPSULE_WINDOW_WIDTH": "700",
            "CAPSULE_WINDOW_HEIGHT": "420"
        ])

        XCTAssertFalse(fixture.isEnabled)
        XCTAssertTrue(fixture.hasExplicitWindowSize)
        XCTAssertEqual(fixture.defaultWidth, 760)
        XCTAssertEqual(fixture.defaultHeight, 480)
    }

    func testShellSourceContainsDrawerFocusAndKeyboardContracts() throws {
        let source = try [
            "WorkspaceView.swift",
            "ApplicationSidebar.swift",
            "HostRail.swift",
            "LocalRuntimeNavigation.swift",
            "HostDetailView.swift"
        ].map { fileName in
            try String(
                contentsOf: repositoryRoot.appendingPathComponent(
                    "Sources/CapsuleApp/\(fileName)"
                ),
                encoding: .utf8
            )
        }.joined(separator: "\n")
        let app = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/CapsuleApp.swift"
            ),
            encoding: .utf8
        )

        for marker in [
            "workspace.sidebar",
            "workspace.host-rail",
            "workspace.host-tabs",
            "workspace.context-drawer",
            "workspace.sidebar.expand",
            "workspace.sidebar.collapse",
            "workspace.sidebar.overlay",
            "chromeVerticalPadding",
            "chromeRowHeight",
            ".onExitCommand",
            ".accessibilityHidden",
            ".contentShape",
            ".focusEffectDisabled()"
        ] {
            XCTAssertTrue(source.contains(marker), marker)
        }
        XCTAssertTrue(app.contains(".keyboardShortcut(\"k\", modifiers: .command)"))
        XCTAssertTrue(app.contains("await model.cancelCurrentOperation()"))
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
