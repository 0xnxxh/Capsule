import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerCoordinatorTests: XCTestCase {
    func testUnsupportedHostDoesNotExecuteCLI() async {
        let reader = DiscoveryReader()
        let coordinator = AppleContainerCoordinator(
            hostProvider: FixedAppleContainerHostProvider(
                platform: platform(major: 25, architecture: "x86_64")
            ),
            binaryLocator: FixedAppleContainerBinaryLocator(url: fixtureBinaryURL),
            identityProvider: FixedAppleContainerBinaryIdentityProvider(),
            reader: reader
        )

        let snapshot = await coordinator.discover(sampledAt: sampleDate)

        XCTAssertEqual(snapshot.hostSupport, .unsupportedArchitecture("x86_64"))
        XCTAssertEqual(snapshot.binaryState, .installed(fixtureIdentity))
        XCTAssertEqual(snapshot.versionState, .notProbed)
        let operations = await reader.operations()
        XCTAssertEqual(operations, [])
    }

    func testMissingBinaryProducesIndependentDiscoveryState() async {
        let reader = DiscoveryReader()
        let coordinator = AppleContainerCoordinator(
            hostProvider: FixedAppleContainerHostProvider(platform: platform()),
            binaryLocator: FixedAppleContainerBinaryLocator(url: nil),
            identityProvider: FixedAppleContainerBinaryIdentityProvider(),
            reader: reader
        )

        let snapshot = await coordinator.discover(sampledAt: sampleDate)

        XCTAssertEqual(snapshot.hostSupport, .supported)
        XCTAssertEqual(snapshot.binaryState, .missing)
        XCTAssertEqual(snapshot.versionState, .notInstalled)
        XCTAssertEqual(snapshot.serviceState, .notProbed)
        XCTAssertEqual(snapshot.runningResources, .notAvailable(.binaryMissing))
        let operations = await reader.operations()
        XCTAssertEqual(operations, [])
    }

    func testRunningDiscoveryCollectsVersionCapabilitiesAndResourceCount() async {
        let reader = DiscoveryReader(serviceState: .running, containerCount: 2)
        let coordinator = AppleContainerCoordinator(
            hostProvider: FixedAppleContainerHostProvider(platform: platform()),
            binaryLocator: FixedAppleContainerBinaryLocator(url: fixtureBinaryURL),
            identityProvider: FixedAppleContainerBinaryIdentityProvider(),
            reader: reader
        )

        let snapshot = await coordinator.discover(sampledAt: sampleDate)

        XCTAssertEqual(snapshot.hostSupport, .supported)
        XCTAssertEqual(snapshot.binaryState, .installed(fixtureIdentity))
        guard case .installed(let version) = snapshot.versionState else {
            return XCTFail("Expected installed version")
        }
        XCTAssertEqual(version.version, try AppleContainerVersion.parse("1.1.0"))
        XCTAssertEqual(snapshot.serviceState.state, .running)
        XCTAssertEqual(snapshot.capabilities.values, Set(AppleContainerCapability.allCases))
        XCTAssertEqual(snapshot.runningResources, .count(2))
        XCTAssertEqual(snapshot.issues, [])
        XCTAssertEqual(snapshot.sampledAt, sampleDate)
    }

    func testStoppedServiceSkipsResourceListWithoutHidingVersion() async {
        let reader = DiscoveryReader(serviceState: .unregistered, containerCount: 9)
        let coordinator = AppleContainerCoordinator(
            hostProvider: FixedAppleContainerHostProvider(platform: platform()),
            binaryLocator: FixedAppleContainerBinaryLocator(url: fixtureBinaryURL),
            identityProvider: FixedAppleContainerBinaryIdentityProvider(),
            reader: reader
        )

        let snapshot = await coordinator.discover(sampledAt: sampleDate)

        guard case .installed = snapshot.versionState else {
            return XCTFail("Expected installed version")
        }
        XCTAssertEqual(snapshot.serviceState.state, .unregistered)
        XCTAssertEqual(snapshot.runningResources, .notAvailable(.serviceNotRunning))
        let operations = await reader.operations()
        XCTAssertFalse(operations.contains(.listRunningContainers))
    }

    func testMalformedVersionKeepsServiceAndCapabilitiesVisible() async {
        let reader = DiscoveryReader(versionFailure: .parserFailure(.systemVersion))
        let coordinator = AppleContainerCoordinator(
            hostProvider: FixedAppleContainerHostProvider(platform: platform()),
            binaryLocator: FixedAppleContainerBinaryLocator(url: fixtureBinaryURL),
            identityProvider: FixedAppleContainerBinaryIdentityProvider(),
            reader: reader
        )

        let snapshot = await coordinator.discover(sampledAt: sampleDate)

        XCTAssertEqual(snapshot.versionState, .unknown)
        XCTAssertEqual(snapshot.serviceState.state, .running)
        XCTAssertEqual(snapshot.runningResources, .count(0))
        XCTAssertEqual(snapshot.issues, [.versionUnavailable])
    }

    private let fixtureBinaryURL = URL(fileURLWithPath: "/tmp/capsule-fixture/container")
    private let sampleDate = Date(timeIntervalSince1970: 1_000)

    private var fixtureIdentity: AppleContainerBinaryIdentity {
        AppleContainerBinaryIdentity(
            executableURL: fixtureBinaryURL,
            fileSystemIdentifier: "1:2",
            sizeBytes: 1_024,
            modificationDate: Date(timeIntervalSince1970: 900)
        )
    }

    private func platform(
        major: Int = 27,
        architecture: String = "arm64"
    ) -> AppleContainerHostPlatform {
        AppleContainerHostPlatform(
            operatingSystemVersion: OperatingSystemVersion(
                majorVersion: major,
                minorVersion: 0,
                patchVersion: 0
            ),
            buildVersion: "fixture",
            architecture: architecture
        )
    }
}

private actor DiscoveryReader: AppleContainerReading {
    private let serviceState: AppleContainerServiceStateValue
    private let containerCount: Int
    private let versionFailure: AppleContainerFailure?
    private var recordedOperations: [AppleContainerReadOperation] = []

    init(
        serviceState: AppleContainerServiceStateValue = .running,
        containerCount: Int = 0,
        versionFailure: AppleContainerFailure? = nil
    ) {
        self.serviceState = serviceState
        self.containerCount = containerCount
        self.versionFailure = versionFailure
    }

    func execute(_ request: AppleContainerReadRequest) async throws -> AppleContainerReadPayload {
        recordedOperations.append(request.operation)
        switch request.operation {
        case .systemVersion:
            if let versionFailure { throw versionFailure }
            return .version(
                AppleContainerVersionInfo(
                    version: try .parse("1.1.0"),
                    buildType: "release",
                    commit: "fixture"
                )
            )
        case .systemStatus:
            return .service(
                AppleContainerServiceInfo(
                    state: serviceState,
                    apiServerVersion: serviceState == .running ? "1.1.0" : nil,
                    buildType: serviceState == .running ? "release" : nil,
                    commit: serviceState == .running ? "fixture" : nil
                )
            )
        case .capability(let capability):
            return .capability(capability, available: true)
        case .listRunningContainers:
            return .containerCount(containerCount)
        }
    }

    func cancelAll() async {}

    func operations() -> [AppleContainerReadOperation] {
        recordedOperations
    }
}

private struct FixedAppleContainerHostProvider: AppleContainerHostProviding {
    let platform: AppleContainerHostPlatform

    func currentPlatform() -> AppleContainerHostPlatform { platform }
}

private struct FixedAppleContainerBinaryLocator: AppleContainerBinaryLocating {
    let url: URL?

    func locate() -> URL? { url }
}

private struct FixedAppleContainerBinaryIdentityProvider: AppleContainerBinaryIdentityProviding {
    func identity(for executableURL: URL) throws -> AppleContainerBinaryIdentity {
        AppleContainerBinaryIdentity(
            executableURL: executableURL,
            fileSystemIdentifier: "1:2",
            sizeBytes: 1_024,
            modificationDate: Date(timeIntervalSince1970: 900)
        )
    }
}
