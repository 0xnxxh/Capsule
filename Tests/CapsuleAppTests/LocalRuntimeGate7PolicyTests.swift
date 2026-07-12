import Foundation
import XCTest

final class LocalRuntimeGate7PolicyTests: XCTestCase {
    func testGate7ViewsExposeRequiredAccessibilityIdentifiers() throws {
        let managed = try source("LocalRuntimeManagedResourcesView.swift")
        let dashboard = try source("LocalRuntimeDashboardHistoryView.swift")
        let action = try source("LocalRuntimeActionView.swift")
        for identifier in [
            "local-runtime-volumes-card",
            "local-runtime-networks-card",
            "local-runtime-registries-card",
            "local-runtime-presets-card",
        ] {
            XCTAssertTrue(managed.contains("\"\(identifier)\""), identifier)
        }
        for identifier in [
            "local-runtime-dashboard",
            "local-runtime-history",
            "local-runtime-diagnostics",
        ] {
            XCTAssertTrue(dashboard.contains("\"\(identifier)\""), identifier)
        }
        XCTAssertTrue(action.contains("SecureField("))
        XCTAssertTrue(action.contains("\"local-runtime-registry-secret\""))
    }

    func testGate7MenuCommandsAndCancellationAreWired() throws {
        let source = try source("CapsuleApp.swift")
        XCTAssertTrue(source.contains(".keyboardShortcut(\"r\", modifiers: .command)"))
        XCTAssertTrue(
            source.contains(".keyboardShortcut(\"l\", modifiers: [.command, .shift])")
        )
        XCTAssertTrue(source.contains(".keyboardShortcut(\".\", modifiers: .command)"))
        XCTAssertTrue(source.contains("await model.cancelLocalRuntimeResources()"))
        XCTAssertTrue(source.contains("model?.localRuntimeOperationTask != nil"))
    }

    func testFinderAndTerminalHandoffRemainInsideApprovedAppKitBoundary() throws {
        let handoff = try source("TerminalSystemHandoff.swift")
        XCTAssertTrue(handoff.contains("NSWorkspace.shared.activateFileViewerSelecting"))
        XCTAssertTrue(handoff.contains("NSWorkspace.shared.open("))
        XCTAssertTrue(handoff.contains("path.hasPrefix(\"/\")"))
        let appSources = packageRoot.appendingPathComponent("Sources/CapsuleApp")
        let files = try FileManager.default.contentsOfDirectory(
            at: appSources,
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "swift" }
        let appKitFiles = try files.filter {
            try String(contentsOf: $0, encoding: .utf8).contains("import AppKit")
        }.map(\.lastPathComponent).sorted()
        XCTAssertEqual(
            appKitFiles,
            [
                "CapsuleApp.swift",
                "TerminalSystemHandoff.swift",
            ]
        )
    }

    private func source(_ name: String) throws -> String {
        try String(
            contentsOf: packageRoot.appendingPathComponent("Sources/CapsuleApp/\(name)"),
            encoding: .utf8
        )
    }

    private var packageRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
