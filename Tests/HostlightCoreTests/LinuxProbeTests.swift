import Foundation
import XCTest
@testable import HostlightCore

final class LinuxProbeTests: XCTestCase {
    func testParsesCompleteProbeOutput() throws {
        let hostID = UUID()
        let data = Data("""
        cpu_percent=12.50
        memory_percent=42.25
        disk_percent=61
        uptime_seconds=900
        """.utf8)

        let snapshot = try LinuxProbeParser.parse(
            data,
            hostID: hostID,
            latencyMilliseconds: 8.5
        )

        XCTAssertEqual(snapshot.hostID, hostID)
        XCTAssertEqual(snapshot.cpuPercent, 12.5)
        XCTAssertEqual(snapshot.memoryPercent, 42.25)
        XCTAssertEqual(snapshot.diskPercent, 61)
        XCTAssertEqual(snapshot.uptimeSeconds, 900)
        XCTAssertTrue(snapshot.fieldErrors.isEmpty)
    }

    func testPartialProbeReportsUnknownReasons() throws {
        let snapshot = try LinuxProbeParser.parse(
            Data("cpu_percent=invalid\nuptime_seconds=10\n".utf8),
            hostID: UUID(),
            latencyMilliseconds: 2
        )

        XCTAssertNil(snapshot.cpuPercent)
        XCTAssertNil(snapshot.memoryPercent)
        XCTAssertNil(snapshot.diskPercent)
        XCTAssertEqual(snapshot.uptimeSeconds, 10)
        XCTAssertEqual(snapshot.fieldErrors["cpu_percent"], "Invalid percentage")
        XCTAssertEqual(snapshot.fieldErrors["memory_percent"], "Missing from probe output")
    }

    func testRejectsOutputWithoutAnyKnownField() {
        XCTAssertThrowsError(
            try LinuxProbeParser.parse(
                Data("unexpected=value\n".utf8),
                hostID: UUID(),
                latencyMilliseconds: 1
            )
        ) { error in
            XCTAssertEqual(error as? HostlightError, .probeParseFailed)
        }
    }

    func testCommandDoesNotContainInterpolationMarkers() {
        XCTAssertFalse(LinuxProbeDefinition.command.contains("\\("))
        XCTAssertTrue(LinuxProbeDefinition.command.contains("/proc/stat"))
        XCTAssertTrue(LinuxProbeDefinition.command.contains("df -P /"))
    }
}
