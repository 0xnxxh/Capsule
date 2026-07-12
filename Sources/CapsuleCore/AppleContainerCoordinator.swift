import Foundation

public protocol AppleContainerHostProviding: Sendable {
    func currentPlatform() -> AppleContainerHostPlatform
}

public protocol AppleContainerBinaryLocating: Sendable {
    func locate() -> URL?
}

public protocol AppleContainerBinaryIdentityProviding: Sendable {
    func identity(for executableURL: URL) throws -> AppleContainerBinaryIdentity
}

public struct SystemAppleContainerHostProvider: AppleContainerHostProviding {
    public init() {}

    public func currentPlatform() -> AppleContainerHostPlatform {
        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        let architecture = "x86_64"
        #else
        let architecture = "unknown"
        #endif
        return AppleContainerHostPlatform(
            operatingSystemVersion: ProcessInfo.processInfo.operatingSystemVersion,
            buildVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: architecture
        )
    }
}

public struct SystemAppleContainerBinaryLocator: AppleContainerBinaryLocating {
    public init() {}

    public func locate() -> URL? {
        let path = "/usr/local/bin/container"
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }
}

public struct SystemAppleContainerBinaryIdentityProvider: AppleContainerBinaryIdentityProviding {
    public init() {}

    public func identity(for executableURL: URL) throws -> AppleContainerBinaryIdentity {
        let attributes = try FileManager.default.attributesOfItem(
            atPath: executableURL.path
        )
        guard let systemNumber = attributes[.systemNumber] as? NSNumber,
              let fileNumber = attributes[.systemFileNumber] as? NSNumber,
              let size = attributes[.size] as? NSNumber,
              let modificationDate = attributes[.modificationDate] as? Date else {
            throw AppleContainerFailure.invalidRequest
        }
        return AppleContainerBinaryIdentity(
            executableURL: executableURL,
            fileSystemIdentifier: "\(systemNumber):\(fileNumber)",
            sizeBytes: size.int64Value,
            modificationDate: modificationDate
        )
    }
}

public actor AppleContainerCoordinator {
    private let hostProvider: any AppleContainerHostProviding
    private let binaryLocator: any AppleContainerBinaryLocating
    private let identityProvider: any AppleContainerBinaryIdentityProviding
    private let reader: any AppleContainerReading
    private let environment: LocalProcessEnvironment

    public init(
        hostProvider: any AppleContainerHostProviding = SystemAppleContainerHostProvider(),
        binaryLocator: any AppleContainerBinaryLocating = SystemAppleContainerBinaryLocator(),
        identityProvider: any AppleContainerBinaryIdentityProviding = SystemAppleContainerBinaryIdentityProvider(),
        reader: any AppleContainerReading = AppleContainerService(),
        environment: LocalProcessEnvironment? = nil
    ) {
        self.hostProvider = hostProvider
        self.binaryLocator = binaryLocator
        self.identityProvider = identityProvider
        self.reader = reader
        self.environment = environment ?? Self.systemEnvironment()
    }

    public func discover(sampledAt: Date = Date()) async -> LocalRuntimeDiscoverySnapshot {
        let platform = hostProvider.currentPlatform()
        let support = Self.support(for: platform)
        guard let executableURL = binaryLocator.locate() else {
            return missingSnapshot(platform: platform, support: support, sampledAt: sampledAt)
        }
        var issues: [AppleContainerDiscoveryIssue] = []
        let binaryState = binaryState(executableURL, issues: &issues)
        guard support == .supported else {
            return unsupportedSnapshot(
                platform: platform,
                support: support,
                binaryState: binaryState,
                sampledAt: sampledAt,
                issues: issues
            )
        }
        let versionState = await readVersion(executableURL, issues: &issues)
        let serviceState = await readService(executableURL, issues: &issues)
        let capabilities = await readCapabilities(executableURL, issues: &issues)
        let runningResources = await readResources(
            executableURL,
            serviceState: serviceState,
            issues: &issues
        )
        return LocalRuntimeDiscoverySnapshot(
            platform: platform,
            hostSupport: support,
            binaryState: binaryState,
            versionState: versionState,
            serviceState: serviceState,
            capabilities: capabilities,
            runningResources: runningResources,
            sampledAt: sampledAt,
            issues: issues
        )
    }

    private func missingSnapshot(
        platform: AppleContainerHostPlatform,
        support: AppleContainerHostSupport,
        sampledAt: Date
    ) -> LocalRuntimeDiscoverySnapshot {
        LocalRuntimeDiscoverySnapshot(
            platform: platform,
            hostSupport: support,
            binaryState: .missing,
            versionState: .notInstalled,
            serviceState: .notProbed,
            capabilities: .empty,
            runningResources: .notAvailable(.binaryMissing),
            sampledAt: sampledAt,
            issues: []
        )
    }

    private func binaryState(
        _ executableURL: URL,
        issues: inout [AppleContainerDiscoveryIssue]
    ) -> AppleContainerBinaryState {
        do {
            return .installed(try identityProvider.identity(for: executableURL))
        } catch {
            issues.append(.binaryIdentityUnavailable)
            return .unknown
        }
    }

    private func unsupportedSnapshot(
        platform: AppleContainerHostPlatform,
        support: AppleContainerHostSupport,
        binaryState: AppleContainerBinaryState,
        sampledAt: Date,
        issues: [AppleContainerDiscoveryIssue]
    ) -> LocalRuntimeDiscoverySnapshot {
        LocalRuntimeDiscoverySnapshot(
            platform: platform,
            hostSupport: support,
            binaryState: binaryState,
            versionState: .notProbed,
            serviceState: .notProbed,
            capabilities: .empty,
            runningResources: .notAvailable(.unsupportedHost),
            sampledAt: sampledAt,
            issues: issues
        )
    }

    public func cancelAll() async {
        await reader.cancelAll()
    }

    private func readVersion(
        _ executableURL: URL,
        issues: inout [AppleContainerDiscoveryIssue]
    ) async -> AppleContainerInstalledVersionState {
        do {
            guard case .version(let info) = try await reader.execute(
                request(executableURL, .systemVersion)
            ) else {
                throw AppleContainerFailure.parserFailure(.systemVersion)
            }
            return .installed(info)
        } catch AppleContainerFailure.unsupportedVersion {
            issues.append(.versionUnavailable)
            return .unsupported
        } catch {
            issues.append(.versionUnavailable)
            return .unknown
        }
    }

    private func readService(
        _ executableURL: URL,
        issues: inout [AppleContainerDiscoveryIssue]
    ) async -> AppleContainerServiceDiscoveryState {
        do {
            guard case .service(let info) = try await reader.execute(
                request(executableURL, .systemStatus)
            ) else {
                throw AppleContainerFailure.parserFailure(.systemStatus)
            }
            return AppleContainerServiceDiscoveryState(info: info)
        } catch {
            issues.append(.serviceUnavailable)
            return .unknown
        }
    }

    private func readCapabilities(
        _ executableURL: URL,
        issues: inout [AppleContainerDiscoveryIssue]
    ) async -> AppleContainerCapabilitySnapshot {
        var values: Set<AppleContainerCapability> = []
        var unavailable = false
        for capability in AppleContainerCapability.allCases {
            do {
                guard case .capability(_, let available) = try await reader.execute(
                    request(executableURL, .capability(capability))
                ) else {
                    throw AppleContainerFailure.parserFailure(.capability)
                }
                if available { values.insert(capability) }
            } catch {
                unavailable = true
            }
        }
        if unavailable { issues.append(.capabilityUnavailable) }
        return AppleContainerCapabilitySnapshot(values: values)
    }

    private func readResources(
        _ executableURL: URL,
        serviceState: AppleContainerServiceDiscoveryState,
        issues: inout [AppleContainerDiscoveryIssue]
    ) async -> AppleContainerRunningResourceState {
        guard serviceState.state == .running else {
            return .notAvailable(.serviceNotRunning)
        }
        do {
            guard case .containerCount(let count) = try await reader.execute(
                request(executableURL, .listRunningContainers)
            ) else {
                throw AppleContainerFailure.parserFailure(.containerList)
            }
            return .count(count)
        } catch {
            issues.append(.resourceCountUnavailable)
            return .notAvailable(.discoveryFailed)
        }
    }

    private func request(
        _ executableURL: URL,
        _ operation: AppleContainerReadOperation
    ) throws -> AppleContainerReadRequest {
        try AppleContainerReadRequest(
            executableURL: executableURL,
            operation: operation,
            environment: environment,
            timeoutSeconds: 10
        )
    }

    private static func support(
        for platform: AppleContainerHostPlatform
    ) -> AppleContainerHostSupport {
        guard platform.architecture == "arm64" else {
            return .unsupportedArchitecture(platform.architecture)
        }
        guard platform.operatingSystemVersion.majorVersion >= 26 else {
            return .unsupportedOperatingSystem(platform.operatingSystemVersion)
        }
        return .supported
    }

    private static func systemEnvironment() -> LocalProcessEnvironment {
        let source = ProcessInfo.processInfo.environment
        let values = ["HOME", "LANG", "LC_ALL", "LC_CTYPE", "LOGNAME", "TMPDIR", "USER"]
            .reduce(into: [String: String]()) { result, key in
                if let value = source[key] { result[key] = value }
            }
        return (try? LocalProcessEnvironment(values: values))
            ?? (try! LocalProcessEnvironment())
    }
}
