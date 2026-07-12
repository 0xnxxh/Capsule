import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerResourceModelsTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")

    func testKnownCLIVersionsExposeProvenGate6ReadSurface() throws {
        for version in ["1.0.0", "1.1.0"] {
            let surface = try AppleContainerCLISurface.proven(
                version: AppleContainerVersionInfo(
                    version: AppleContainerVersion.parse(version),
                    buildType: "release",
                    commit: "official-\(version)"
                )
            )

            XCTAssertEqual(surface.schemaVersion, 1)
            XCTAssertTrue(surface.supports(.containerList))
            XCTAssertTrue(surface.supports(.containerInspect))
            XCTAssertTrue(surface.supports(.imageList))
            XCTAssertTrue(surface.supports(.imageInspect))
            XCTAssertTrue(surface.supports(.volumeList))
            XCTAssertTrue(surface.supports(.volumeInspect))
            XCTAssertTrue(surface.supports(.networkList))
            XCTAssertTrue(surface.supports(.networkInspect))
            XCTAssertTrue(surface.requirement(for: .containerList).requiresService)
            XCTAssertEqual(
                surface.requirement(for: .systemStart).service,
                .notRunning
            )
            XCTAssertEqual(
                surface.requirement(for: .systemStop).service,
                .running
            )
            XCTAssertEqual(
                surface.requirement(for: .containerLogs).output,
                .streamingText
            )
            XCTAssertTrue(surface.requirement(for: .containerDelete).isMutation)
            XCTAssertEqual(surface.commandPath(for: .imageBuild), ["build"])
            XCTAssertEqual(surface.commandPath(for: .imageInspect), ["image", "inspect"])
            XCTAssertEqual(surface.commandPath(for: .volumeList), ["volume", "list"])
            XCTAssertEqual(surface.commandPath(for: .networkInspect), ["network", "inspect"])
        }
    }

    func testUnknownFutureVersionDoesNotInheritGate6Surface() throws {
        XCTAssertThrowsError(
            try AppleContainerCLISurface.proven(
                version: AppleContainerVersionInfo(
                    version: AppleContainerVersion.parse("1.2.0"),
                    buildType: "release",
                    commit: "future"
                )
            )
        ) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .unsupportedVersion)
        }
    }

    func testResourceReadRequestRejectsMismatchedBinaryAndUnsafeIdentity() throws {
        let binding = try makeBinding()
        let otherURL = URL(fileURLWithPath: "/tmp/capsule-g6/other-container")

        XCTAssertThrowsError(
            try AppleContainerResourceReadRequest(
                executableURL: otherURL,
                binding: binding,
                operation: .listContainers,
                timeoutSeconds: 10
            )
        ) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }

        XCTAssertThrowsError(try LocalContainerResourceID("bad\nidentifier")) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }
        XCTAssertThrowsError(try LocalImageReference("")) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }
        XCTAssertThrowsError(try LocalVolumeResourceID("bad/name")) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }
        XCTAssertThrowsError(try LocalNetworkResourceID("Uppercase")) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }
    }

    func testSnapshotDistinguishesEmptyPartialUnavailableAndLastKnown() throws {
        let binding = try makeBinding()
        let sampledAt = Date(timeIntervalSince1970: 100)
        let container = LocalContainerSummary(
            id: try LocalContainerResourceID("capsule-g6-one"),
            imageReference: "docker.io/library/alpine:latest",
            state: .running,
            createdAt: nil,
            labels: [:],
            mountCount: 0,
            networkCount: 1
        )

        let empty = LocalRuntimeResourceSnapshot<LocalContainerSummary>.available(
            [],
            provenance: .init(binding: binding, sampledAt: sampledAt)
        )
        XCTAssertTrue(empty.isEmptySuccess)

        let partial = LocalRuntimeResourceSnapshot<LocalContainerSummary>.partial(
            [container],
            issues: [.item(index: 1, reason: .missingIdentity)],
            provenance: .init(binding: binding, sampledAt: sampledAt)
        )
        XCTAssertEqual(partial.values, [container])
        XCTAssertEqual(partial.issues.count, 1)
        XCTAssertFalse(partial.isEmptySuccess)

        let unavailable = LocalRuntimeResourceSnapshot<LocalContainerSummary>.unavailable(
            .serviceNotRunning,
            attemptedAt: Date(timeIntervalSince1970: 200),
            binding: binding
        )
        XCTAssertNil(unavailable.lastKnownValues)

        let lastKnown = unavailable.retainingLastKnown(from: partial)
        XCTAssertEqual(lastKnown.lastKnownValues, [container])
        XCTAssertEqual(lastKnown.lastSuccessfulSampledAt, sampledAt)
        XCTAssertEqual(lastKnown.availability, .lastKnown(.serviceNotRunning))

        let stale = LocalRuntimeResourceSnapshot<LocalContainerSummary>.stale(
            [container],
            reason: .commandFailed,
            provenance: .init(binding: binding, sampledAt: sampledAt),
            attemptedAt: Date(timeIntervalSince1970: 300)
        )
        XCTAssertEqual(stale.availability, .stale(.commandFailed))
        XCTAssertEqual(stale.values, [container])

        let unknown = LocalRuntimeResourceSnapshot<LocalContainerSummary>.unknown(
            binding: binding,
            attemptedAt: Date(timeIntervalSince1970: 400)
        )
        XCTAssertEqual(unknown.availability, .unknown)
        XCTAssertTrue(unknown.values.isEmpty)
    }

    func testDiscoveryCreatesStrictRuntimeBinding() throws {
        let binding = try makeBinding()
        let discovery = LocalRuntimeDiscoverySnapshot(
            platform: binding.host,
            hostSupport: .supported,
            binaryState: .installed(binding.binary),
            versionState: .installed(binding.surface.version),
            serviceState: AppleContainerServiceDiscoveryState(info: binding.service),
            capabilities: AppleContainerCapabilitySnapshot(
                values: Set(AppleContainerCapability.allCases)
            ),
            runningResources: .count(0),
            sampledAt: Date(timeIntervalSince1970: 50),
            issues: []
        )

        XCTAssertEqual(try discovery.resourceBinding(), binding)

        let stopped = LocalRuntimeDiscoverySnapshot(
            platform: binding.host,
            hostSupport: .supported,
            binaryState: .installed(binding.binary),
            versionState: .installed(binding.surface.version),
            serviceState: .notProbed,
            capabilities: .empty,
            runningResources: .notAvailable(.serviceNotRunning),
            sampledAt: Date(timeIntervalSince1970: 51),
            issues: [.serviceUnavailable]
        )
        XCTAssertThrowsError(try stopped.resourceBinding()) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }
    }

    private func makeBinding() throws -> AppleContainerRuntimeBinding {
        let version = AppleContainerVersionInfo(
            version: try AppleContainerVersion.parse("1.1.0"),
            buildType: "release",
            commit: "5973b9c"
        )
        return AppleContainerRuntimeBinding(
            host: AppleContainerHostPlatform(
                operatingSystemVersion: OperatingSystemVersion(
                    majorVersion: 27,
                    minorVersion: 0,
                    patchVersion: 0
                ),
                buildVersion: "fixture",
                architecture: "arm64"
            ),
            binary: AppleContainerBinaryIdentity(
                executableURL: binaryURL,
                fileSystemIdentifier: "1:2",
                sizeBytes: 100,
                modificationDate: Date(timeIntervalSince1970: 10)
            ),
            surface: try AppleContainerCLISurface.proven(version: version),
            service: AppleContainerServiceInfo(
                state: .running,
                apiServerVersion: "1.1.0",
                buildType: "release",
                commit: "server"
            )
        )
    }
}
