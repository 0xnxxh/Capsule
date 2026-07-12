import Foundation
@testable import CapsuleCore

struct UpdateFixture {
    let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000601")!
    let planID = UUID(uuidString: "00000000-0000-0000-0000-000000000602")!
    let now = Date(timeIntervalSince1970: 2_000)
    let environment: RuntimeUpdateEnvironmentEvidence
    let release: AppleOfficialRelease
}

func makeUpdateFixture(current: String?, target: String) -> UpdateFixture {
    UpdateFixture(
        environment: RuntimeUpdateEnvironmentEvidence(
            discovery: makeDiscovery(version: current),
            receipt: current.map {
                RuntimePackageReceipt(
                    identifier: "com.apple.container-installer",
                    version: try! .parse($0),
                    installTime: Date(timeIntervalSince1970: 1_900)
                )
            },
            tools: RuntimeUpdateToolset(
                packageVerifier: makeTool("/usr/sbin/pkgutil", id: "tool:pkgutil"),
                installerPresenter: makeTool("/usr/bin/open", id: "tool:open"),
                installerApplication: makeTool(
                    "/System/Library/CoreServices/Installer.app",
                    id: "tool:installer-app"
                )
            )
        ),
        release: makeOfficialRelease(version: target)
    )
}

func makeDiscovery(
    version: String?,
    versionState: AppleContainerInstalledVersionState? = nil,
    service: AppleContainerServiceStateValue = .unregistered,
    runningCount: Int? = nil,
    sampledAt: Date = Date(timeIntervalSince1970: 2_000)
) -> LocalRuntimeDiscoverySnapshot {
    let executableURL = URL(fileURLWithPath: "/tmp/capsule-fixture/container")
    let resolvedVersionState: AppleContainerInstalledVersionState
    if let versionState {
        resolvedVersionState = versionState
    } else if let version {
        resolvedVersionState = .installed(
            AppleContainerVersionInfo(
                version: try! .parse(version),
                buildType: "release",
                commit: "fixture-\(version)"
            )
        )
    } else {
        resolvedVersionState = .notInstalled
    }
    return LocalRuntimeDiscoverySnapshot(
        platform: AppleContainerHostPlatform(
            operatingSystemVersion: OperatingSystemVersion(
                majorVersion: 27,
                minorVersion: 0,
                patchVersion: 0
            ),
            buildVersion: "fixture-build",
            architecture: "arm64"
        ),
        hostSupport: .supported,
        binaryState: version == nil
            ? .missing
            : .installed(
                AppleContainerBinaryIdentity(
                    executableURL: executableURL,
                    fileSystemIdentifier: "fixture:container",
                    sizeBytes: 1_024,
                    modificationDate: Date(timeIntervalSince1970: 1_900)
                )
            ),
        versionState: resolvedVersionState,
        serviceState: AppleContainerServiceDiscoveryState(
            info: AppleContainerServiceInfo(
                state: service,
                apiServerVersion: service == .running ? version : nil,
                buildType: service == .running ? "release" : nil,
                commit: service == .running ? "fixture" : nil
            )
        ),
        capabilities: AppleContainerCapabilitySnapshot(
            values: Set(AppleContainerCapability.allCases)
        ),
        runningResources: runningCount.map(AppleContainerRunningResourceState.count)
            ?? .notAvailable(.serviceNotRunning),
        sampledAt: sampledAt,
        issues: []
    )
}

func makeOfficialRelease(version: String) -> AppleOfficialRelease {
    let parsed = try! AppleContainerVersion.parse(version)
    let name = "container-\(version)-installer-signed.pkg"
    return AppleOfficialRelease(
        id: 349_799_048,
        repository: "apple/container",
        version: parsed,
        publishedAt: Date(timeIntervalSince1970: 1_990),
        releaseURL: URL(string: "https://github.com/apple/container/releases/tag/\(version)")!,
        asset: AppleOfficialInstallerAsset(
            id: 468_443_218,
            name: name,
            sizeBytes: 1_024,
            sha256: String(repeating: "a", count: 64),
            downloadURL: URL(
                string: "https://github.com/apple/container/releases/download/\(version)/\(name)"
            )!
        ),
        fetchedAt: Date(timeIntervalSince1970: 2_000)
    )
}

func makeTool(_ path: String, id: String) -> RuntimeUpdateToolIdentity {
    RuntimeUpdateToolIdentity(
        executableURL: URL(fileURLWithPath: path),
        fileSystemIdentifier: id,
        sizeBytes: 100,
        modificationDate: Date(timeIntervalSince1970: 1_800)
    )
}
