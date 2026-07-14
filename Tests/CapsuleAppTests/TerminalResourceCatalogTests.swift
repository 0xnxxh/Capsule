import Foundation
import XCTest
@testable import CapsuleApp

final class TerminalResourceCatalogTests: XCTestCase {
    func testApprovedXtermResourcesMatchVersionLicenseAndChecksums() throws {
        let resources = try TerminalResourceCatalog.verify()

        XCTAssertEqual(TerminalResourceCatalog.packageName, "@xterm/xterm")
        XCTAssertEqual(TerminalResourceCatalog.version, "6.0.0")
        XCTAssertEqual(TerminalResourceCatalog.license, "MIT")
        XCTAssertEqual(
            TerminalResourceCatalog.source,
            "https://registry.npmjs.org/@xterm/xterm/-/xterm-6.0.0.tgz"
        )
        XCTAssertGreaterThan(try Data(contentsOf: resources.runtime).count, 480_000)
        XCTAssertGreaterThan(try Data(contentsOf: resources.stylesheet).count, 7_000)
        XCTAssertTrue(
            try String(contentsOf: resources.license, encoding: .utf8)
                .contains("Permission is hereby granted")
        )
    }

    func testCatalogContainsOnlyApprovedRuntimeFilesAndLocalBridge() throws {
        let resources = try TerminalResourceCatalog.verify()
        let names = try FileManager.default.contentsOfDirectory(
            at: resources.directory,
            includingPropertiesForKeys: nil
        ).map(\.lastPathComponent).sorted()

        XCTAssertEqual(
            names,
            [
                "LICENSE.xterm.txt",
                "terminal-bridge.js",
                "terminal.css",
                "terminal.html",
                "xterm-metadata.json",
                "xterm.css",
                "xterm.js"
            ]
        )
    }

    func testLocalBridgeContainsNoNetworkClipboardNotificationOrLogAPI() throws {
        let resources = try TerminalResourceCatalog.verify()
        let bridge = try String(
            contentsOf: resources.directory.appendingPathComponent(
                "terminal-bridge.js"
            ),
            encoding: .utf8
        )

        for forbidden in [
            "fetch(",
            "XMLHttpRequest",
            "WebSocket",
            "navigator.clipboard",
            "new Notification",
            "console."
        ] {
            XCTAssertFalse(bridge.contains(forbidden), forbidden)
        }
        XCTAssertTrue(bridge.contains("logLevel: 'off'"))
        XCTAssertTrue(bridge.contains("registerOscHandler(52"))
        XCTAssertTrue(bridge.contains("registerOscHandler(777"))
        XCTAssertTrue(bridge.contains("registerOscHandler(1337"))
        XCTAssertTrue(bridge.contains("applyTheme(theme)"))
        XCTAssertTrue(bridge.contains("terminal.options.theme = normalized"))
    }

    func testTerminalResourcesDeclareModernReadablePresentation() throws {
        let resources = try TerminalResourceCatalog.verify()
        let bridge = try String(
            contentsOf: resources.directory.appendingPathComponent(
                "terminal-bridge.js"
            ),
            encoding: .utf8
        )
        let stylesheet = try String(
            contentsOf: resources.directory.appendingPathComponent(
                "terminal.css"
            ),
            encoding: .utf8
        )

        for marker in [
            "fontFamily:",
            "fontSize: 15",
            "lineHeight: 1.2",
            "cursorStyle: 'block'",
            "cursorBlink: true",
            "cursorInactiveStyle: 'outline'"
        ] {
            XCTAssertTrue(bridge.contains(marker), marker)
        }
        for marker in [
            "padding: 14px 16px",
            "::-webkit-scrollbar",
            "background-clip: content-box"
        ] {
            XCTAssertTrue(stylesheet.contains(marker), marker)
        }
    }
}
