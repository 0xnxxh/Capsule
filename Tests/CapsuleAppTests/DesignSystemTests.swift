import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import CapsuleApp

final class DesignSystemTests: XCTestCase {
    func testRecoverableErrorPresentationIsInlineAndNonBlocking() throws {
        let surfaces = try source(named: "DesignSystem/CapsuleSurfaces.swift")

        XCTAssertTrue(surfaces.contains("CapsuleNoticeBanner"))
        XCTAssertFalse(surfaces.contains(".accessibilityHidden(message != nil)"))
        XCTAssertFalse(surfaces.contains("identifier: \"security.error-overlay\""))
    }
    func testAppearanceModeProjectionAndInvalidStoredValue() {
        XCTAssertNil(AppearanceMode.system.preferredColorScheme)
        XCTAssertEqual(AppearanceMode.light.preferredColorScheme, .light)
        XCTAssertEqual(AppearanceMode.dark.preferredColorScheme, .dark)
        XCTAssertEqual(AppearanceMode(storedValue: "future-value"), .system)
    }

    func testLanguageProjectionAndInvalidStoredValue() {
        XCTAssertNil(AppLanguage.system.localeOverride)
        XCTAssertEqual(AppLanguage.english.localeOverride?.identifier, "en_US")
        XCTAssertEqual(
            AppLanguage.simplifiedChinese.localeOverride?
                .language.languageCode?.identifier,
            "zh"
        )
        XCTAssertEqual(
            AppLanguage.simplifiedChinese.localeOverride?
                .language.script?.identifier,
            "Hans"
        )
        XCTAssertEqual(AppLanguage(storedValue: "future-value"), .system)
    }

    func testPreferenceStoreIsIndependentFromMetadata() {
        let suiteName = "DesignSystemTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = AppPreferenceStore(defaults: defaults)

        XCTAssertEqual(store.appearanceMode, .system)
        XCTAssertEqual(store.language, .system)

        store.appearanceMode = .dark
        store.language = .simplifiedChinese
        XCTAssertTrue(store.sidebarExpanded)
        store.sidebarExpanded = false

        let reloaded = AppPreferenceStore(defaults: defaults)
        XCTAssertEqual(reloaded.appearanceMode, .dark)
        XCTAssertEqual(reloaded.language, .simplifiedChinese)
        XCTAssertFalse(reloaded.sidebarExpanded)
        XCTAssertNil(defaults.object(forKey: "preferDarkAppearance"))
    }

    func testSemanticPalettesCoverRequiredRoles() {
        let dark = CapsulePalette.dark
        let light = CapsulePalette.light

        XCTAssertNotEqual(dark.appBackground, light.appBackground)
        XCTAssertNotEqual(dark.primaryText, light.primaryText)
        XCTAssertNotEqual(dark.focus, dark.accent)
        XCTAssertNotEqual(light.disabledText, light.secondaryText)
        XCTAssertNotEqual(dark.warning, dark.danger)
        XCTAssertNotEqual(light.info, light.accent)
    }

    func testHighContrastPalettesStrengthenBordersAndSecondaryText() {
        let dark = CapsulePalette.resolve(
            colorScheme: .dark,
            contrast: .increased
        )
        let light = CapsulePalette.resolve(
            colorScheme: .light,
            contrast: .increased
        )

        XCTAssertEqual(dark, .darkHighContrast)
        XCTAssertEqual(light, .lightHighContrast)
        XCTAssertNotEqual(dark.defaultBorder, CapsulePalette.dark.defaultBorder)
        XCTAssertNotEqual(light.secondaryText, CapsulePalette.light.secondaryText)
    }

    func testTerminalThemesKeepANSIRolesDistinct() {
        for theme in [TerminalTheme.dark, .light] {
            let payload = theme.payload
            let ansiColors = [
                payload.black, payload.red, payload.green, payload.yellow,
                payload.blue, payload.magenta, payload.cyan, payload.white,
                payload.brightBlack, payload.brightRed, payload.brightGreen,
                payload.brightYellow, payload.brightBlue,
                payload.brightMagenta, payload.brightCyan,
                payload.brightWhite
            ]

            XCTAssertEqual(Set(ansiColors).count, ansiColors.count)
            XCTAssertNotEqual(payload.background, payload.foreground)
            XCTAssertNotEqual(payload.cursor, payload.selectionBackground)
        }
    }

    func testGalleryFixtureSupportsNarrowAndAccessibilityProofModes() {
        let fixture = DesignSystemGalleryFixture(environment: [
            "CAPSULE_DESIGN_SYSTEM_GALLERY_FIXTURE": "1",
            "CAPSULE_DESIGN_SYSTEM_GALLERY_WIDTH": "720",
            "CAPSULE_DESIGN_SYSTEM_GALLERY_HEIGHT": "420",
            "CAPSULE_DESIGN_SYSTEM_GALLERY_TEXT_SCALE": "200"
        ])

        XCTAssertTrue(fixture.isEnabled)
        XCTAssertEqual(fixture.defaultWidth, 760)
        XCTAssertEqual(fixture.defaultHeight, 480)
        XCTAssertEqual(fixture.dynamicTypeSize, .accessibility1)
    }

    func testSharedMotionAndModalContractsAreCentralized() throws {
        let controls = try source(named: "DesignSystem/CapsuleControls.swift")
        let surfaces = try source(named: "DesignSystem/CapsuleSurfaces.swift")
        let overlays = try [
            "CommandSnippetViews.swift",
            "AuditSettingsViews.swift",
            "TerminalView.swift",
            "RemoteDockerMutationStatusView.swift",
            "LocalRuntimeActionView.swift",
            "LocalRuntimeUpdateOverlay.swift",
            "SecuritySheets.swift"
        ].map(source(named:)).joined(separator: "\n")

        XCTAssertTrue(controls.contains("accessibilityReduceMotion"))
        XCTAssertTrue(controls.contains("reduceMotion ? nil"))
        XCTAssertTrue(surfaces.contains("struct CapsuleModalScrim"))
        XCTAssertFalse(overlays.contains("Color.black.opacity("))
        XCTAssertGreaterThanOrEqual(
            overlays.components(separatedBy: "CapsuleModalScrim(").count - 1,
            9
        )
        XCTAssertTrue(surfaces.contains("func capsuleSheet("))
        XCTAssertTrue(surfaces.contains("maxHeight: .infinity"))
        XCTAssertTrue(surfaces.contains(".presentationSizing("))
        XCTAssertTrue(surfaces.contains(".fitted\n                .fitted"))
        XCTAssertTrue(surfaces.contains(".fitted(horizontal: false, vertical: true)"))
        XCTAssertTrue(surfaces.contains(".sticky(horizontal: false, vertical: true)"))
        XCTAssertTrue(surfaces.contains("CapsuleSheetWindowConfigurator("))
        XCTAssertTrue(surfaces.contains(".gesture(WindowDragGesture())"))
        XCTAssertTrue(surfaces.contains(".allowsWindowActivationEvents(true)"))
        let app = try source(named: "CapsuleApp.swift")
        XCTAssertTrue(app.contains("CapsuleSheetWindowConfigurationView"))
        XCTAssertTrue(app.contains("override func viewDidMoveToWindow()"))
        XCTAssertTrue(app.contains("window.styleMask.insert(.resizable)"))
        XCTAssertTrue(app.contains("window.isMovable = true"))
        XCTAssertTrue(app.contains("window.isMovableByWindowBackground = true"))
        XCTAssertTrue(app.contains("window.minSize = minimumFrameSize"))
        XCTAssertTrue(app.contains("window.maxSize = NSSize("))
        XCTAssertTrue(app.contains("window.contentMinSize"))
        XCTAssertTrue(app.contains("window.contentMaxSize"))
        XCTAssertTrue(app.contains("window.contentView?.bounds.size"))
        XCTAssertTrue(app.contains("window.setContentSize("))
    }

    @MainActor
    func testSheetWindowConfigurationAppliesAfterViewAttachment() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let rootView = NSView(frame: .zero)
        window.contentView = rootView

        let configurationView = CapsuleSheetWindowConfigurationView(
            width: 620,
            minHeight: 520
        )
        rootView.addSubview(configurationView)

        XCTAssertTrue(window.styleMask.contains(.resizable))
        XCTAssertTrue(window.isMovable)
        XCTAssertTrue(window.isMovableByWindowBackground)
        XCTAssertEqual(window.contentMinSize, NSSize(width: 620, height: 520))
        XCTAssertEqual(window.contentMaxSize.width, 620)
        XCTAssertEqual(window.minSize.width, window.maxSize.width)
    }

    func testSearchAndSelectShareOneControlHeightWithoutSystemMenuChrome() throws {
        let controls = try source(named: "DesignSystem/CapsuleControls.swift")

        XCTAssertTrue(controls.contains("struct CapsuleSearchField"))
        XCTAssertTrue(controls.contains("struct CapsuleSelect"))
        XCTAssertTrue(controls.contains("struct CapsuleSelectField"))
        XCTAssertTrue(controls.contains(".menuIndicator(.hidden)"))
        XCTAssertGreaterThanOrEqual(
            controls.components(
                separatedBy: "maxHeight: CapsuleSize.controlHeight"
            ).count - 1,
            2
        )
    }

    func testTableTypographyCellsAreOwnedByTheDesignSystem() throws {
        let surfaces = try source(named: "DesignSystem/CapsuleSurfaces.swift")
        let consumers = try [
            "AuditSettingsViews.swift",
            "CommandSnippetViews.swift",
            "LocalRuntimeResourcesView.swift",
            "LocalRuntimeManagedResourcesView.swift"
        ].map(source(named:)).joined(separator: "\n")

        XCTAssertTrue(surfaces.contains("struct CapsuleTableHeaderCell"))
        XCTAssertTrue(surfaces.contains("struct CapsuleTableValueCell"))
        XCTAssertFalse(consumers.contains("private func column("))
        XCTAssertFalse(consumers.contains("private func value("))
    }

    func testInteractiveControlsDeclareFullHitTargets() throws {
        let controls = try source(named: "DesignSystem/CapsuleControls.swift")
        let surfaces = try source(named: "DesignSystem/CapsuleSurfaces.swift")
        let shell = try [
            "ApplicationSidebar.swift",
            "LocalRuntimeNavigation.swift",
            "HostRail.swift",
            "HostDetailView.swift",
            "AuditSettingsViews.swift",
            "RemoteDockerView.swift",
            "WorkspaceView.swift"
        ].map(source(named:)).joined(separator: "\n")

        for component in [
            "struct CapsuleButtonStyle",
            "struct CapsuleIconButton",
            "struct CapsuleSelect",
            "struct CapsuleSegmentedControl",
            "struct CapsuleToggle",
            "struct CapsuleDataTable"
        ] {
            XCTAssertTrue(controls.contains(component) || surfaces.contains(component), component)
        }

        // Plain buttons and tappable rows must declare an explicit content shape so
        // empty padding / trailing space remains part of the hit target on macOS.
        for source in [controls, surfaces, shell] {
            var searchStart = source.startIndex
            while let plainRange = source.range(
                of: ".buttonStyle(.plain)",
                range: searchStart..<source.endIndex
            ) {
                let prefix = source[source.startIndex..<plainRange.lowerBound]
                let windowStart = prefix.index(
                    prefix.endIndex,
                    offsetBy: -min(prefix.count, 700),
                    limitedBy: prefix.startIndex
                ) ?? prefix.startIndex
                let window = source[windowStart..<plainRange.lowerBound]
                XCTAssertTrue(
                    window.contains(".contentShape"),
                    "plain button missing contentShape near offset \(source.distance(from: source.startIndex, to: plainRange.lowerBound))"
                )
                searchStart = plainRange.upperBound
            }

            searchStart = source.startIndex
            while let tapRange = source.range(
                of: ".onTapGesture",
                range: searchStart..<source.endIndex
            ) {
                let prefix = source[source.startIndex..<tapRange.lowerBound]
                let windowStart = prefix.index(
                    prefix.endIndex,
                    offsetBy: -min(prefix.count, 300),
                    limitedBy: prefix.startIndex
                ) ?? prefix.startIndex
                let window = source[windowStart..<tapRange.lowerBound]
                XCTAssertTrue(
                    window.contains(".contentShape"),
                    "onTapGesture missing contentShape near offset \(source.distance(from: source.startIndex, to: tapRange.lowerBound))"
                )
                searchStart = tapRange.upperBound
            }
        }
    }

    func testSharedCopyResolvesEnglishAndSimplifiedChinese() {
        XCTAssertEqual(
            CapsuleCopy.localized("settings.title", locale: .init(identifier: "en")),
            "Settings"
        )
        XCTAssertEqual(
            CapsuleCopy.localized(
                "settings.title",
                locale: .init(identifier: "zh-Hans")
            ),
            "设置"
        )
        XCTAssertEqual(
            CapsuleCopy.localized(
                "appearance.system",
                locale: .init(identifier: "zh-Hans")
            ),
            "跟随系统"
        )
    }

    func testStringCatalogHasCompleteEnglishAndSimplifiedChineseValues() throws {
        let root = repositoryRoot
        let url = root.appendingPathComponent(
            "Sources/CapsuleApp/Resources/Localizable.xcstrings"
        )
        let data = try Data(contentsOf: url)
        let catalog = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])

        XCTAssertFalse(strings.isEmpty)
        for (key, rawEntry) in strings {
            let entry = try XCTUnwrap(rawEntry as? [String: Any], key)
            let localizations = try XCTUnwrap(
                entry["localizations"] as? [String: Any],
                key
            )
            for language in ["en", "zh-Hans"] {
                let localization = try XCTUnwrap(
                    localizations[language] as? [String: Any],
                    "\(key): \(language)"
                )
                let stringUnit = try XCTUnwrap(
                    localization["stringUnit"] as? [String: Any],
                    "\(key): \(language)"
                )
                let value = try XCTUnwrap(
                    stringUnit["value"] as? String,
                    "\(key): \(language)"
                )
                XCTAssertFalse(value.isEmpty, "\(key): \(language)")
            }
        }
    }

    func testFoundationSourceDoesNotExposeDefaultVisibleStyles() throws {
        let root = repositoryRoot
        let foundationURLs = try FileManager.default.contentsOfDirectory(
            at: root.appendingPathComponent("Sources/CapsuleApp/DesignSystem"),
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "swift" }
        let source = try foundationURLs.map {
            try String(contentsOf: $0, encoding: .utf8)
        }.joined(separator: "\n")

        for forbidden in [
            ".borderedProminent",
            ".roundedBorder",
            ".formStyle(",
            "ContentUnavailableView(",
            ".toggleStyle(.switch)",
            "try?"
        ] {
            XCTAssertFalse(source.contains(forbidden), forbidden)
        }
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(named name: String) throws -> String {
        try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/\(name)"
            ),
            encoding: .utf8
        )
    }
}
