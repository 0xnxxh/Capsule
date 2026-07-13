import Foundation
import XCTest

final class BrandAssetTests: XCTestCase {
    func testBrandAssetsAndBundleIconContract() throws {
        let logoURL = repositoryRoot.appendingPathComponent(
            "Resources/Brand/CapsuleLogo.svg"
        )
        let appIconURL = repositoryRoot.appendingPathComponent(
            "Resources/Brand/CapsuleAppIcon.svg"
        )
        let icnsURL = repositoryRoot.appendingPathComponent(
            "Resources/Capsule.icns"
        )

        for url in [logoURL, appIconURL, icnsURL] {
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: url.path),
                url.path
            )
        }

        let logo = try String(contentsOf: logoURL, encoding: .utf8)
        XCTAssertTrue(logo.contains("viewBox=\"0 0 320 180\""))
        XCTAssertTrue(logo.contains("#69C4A3"))
        XCTAssertTrue(logo.contains("#18211E"))

        let info = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Resources/Info.plist"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(info.contains("CFBundleIconFile"))
        XCTAssertTrue(info.contains("Capsule.icns"))

        let packaging = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "scripts/package-app.sh"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(packaging.contains("Resources/Capsule.icns"))

        let sidebar = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/ApplicationSidebar.swift"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(sidebar.contains("CapsuleBrandMark("))
        XCTAssertFalse(sidebar.contains("shippingbox.fill"))
        XCTAssertFalse(sidebar.contains("Image(systemName: \"sidebar.left\")"))
        XCTAssertFalse(sidebar.contains("Text(\"Capsule\")"))
    }

    func testMainWindowUsesProductChromeInsteadOfSystemTitleBar() throws {
        let source = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/CapsuleApp.swift"
            ),
            encoding: .utf8
        )

        XCTAssertTrue(source.contains(".windowStyle(.hiddenTitleBar)"))
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
