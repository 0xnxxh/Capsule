import Foundation

public struct LocalRuntimeSystemRoots: Equatable, Sendable {
    public static let production = Self(
        appRoot: nil,
        installRoot: nil,
        logRoot: nil,
        fixtureRunID: nil
    )

    public let appRoot: URL?
    public let installRoot: URL?
    public let logRoot: URL?
    public let fixtureRunID: String?

    public static func controlledFixture(
        appRoot: URL,
        installRoot: URL? = nil,
        logRoot: URL?,
        runID: String
    ) throws -> Self {
        guard runID.hasPrefix("capsule-g6-") || runID.hasPrefix("capsule-g7-"),
              validRunID(runID),
              validFixtureRoot(appRoot, runID: runID),
              installRoot.map({ validFixtureRoot($0, runID: runID) }) ?? true,
              logRoot.map({ validFixtureRoot($0, runID: runID) }) ?? true else {
            throw LocalRuntimeActionFailure.fixtureNotAuthorized
        }
        return Self(
            appRoot: appRoot.standardizedFileURL,
            installRoot: installRoot?.standardizedFileURL,
            logRoot: logRoot?.standardizedFileURL,
            fixtureRunID: runID
        )
    }

    private init(
        appRoot: URL?,
        installRoot: URL?,
        logRoot: URL?,
        fixtureRunID: String?
    ) {
        self.appRoot = appRoot
        self.installRoot = installRoot
        self.logRoot = logRoot
        self.fixtureRunID = fixtureRunID
    }

    private static func validFixtureRoot(_ url: URL, runID: String) -> Bool {
        let standardized = url.standardizedFileURL
        let resolved = standardized.resolvingSymlinksInPath()
        let temporary = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath().path
        return standardized.isFileURL
            && standardized.path.hasPrefix("/")
            && !standardized.path.contains("\n")
            && !standardized.path.contains("\r")
            && resolved.path.hasPrefix(temporary + "/")
            && resolved.pathComponents.contains(runID)
    }

    private static func validRunID(_ value: String) -> Bool {
        value.utf8.count <= 128
            && value.unicodeScalars.allSatisfy {
                CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0)
            }
    }
}

public enum LocalRuntimeSystemAction: Equatable, Sendable {
    case start(timeoutSeconds: Int, roots: LocalRuntimeSystemRoots)
    case stop

    var capability: AppleContainerOperationCapability {
        switch self {
        case .start: .systemStart
        case .stop: .systemStop
        }
    }
}

public struct LocalRuntimeSystemActionRequest: Equatable, Sendable {
    public let id: UUID
    public let executableURL: URL
    public let binding: AppleContainerRuntimeBinding
    public let action: LocalRuntimeSystemAction
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        executableURL: URL,
        binding: AppleContainerRuntimeBinding,
        action: LocalRuntimeSystemAction,
        timeoutSeconds: Double
    ) throws {
        let normalized = executableURL.standardizedFileURL
        guard normalized == binding.binary.executableURL.standardizedFileURL,
              binding.surface.supports(action.capability),
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        switch action {
        case .start(let actionTimeout, _):
            guard binding.service.state == .stopped
                    || binding.service.state == .unregistered,
                  (1...300).contains(actionTimeout) else {
                throw LocalRuntimeActionFailure.serviceUnavailable
            }
        case .stop:
            guard binding.service.state == .running else {
                throw LocalRuntimeActionFailure.serviceUnavailable
            }
        }
        self.id = id
        self.executableURL = normalized
        self.binding = binding
        self.action = action
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct AppleContainerSystemActionAdapter: Sendable {
    public init() {}

    public func render(
        _ request: LocalRuntimeSystemActionRequest
    ) throws -> LocalProcessRequest {
        try LocalProcessRequest(
            id: request.id,
            executableURL: request.executableURL,
            arguments: arguments(for: request.action),
            environment: .empty,
            timeoutSeconds: request.timeoutSeconds
        )
    }

    private func arguments(for action: LocalRuntimeSystemAction) -> [String] {
        switch action {
        case .start(let timeout, let roots):
            var values = [
                "system", "start", "--disable-kernel-install",
                "--timeout", String(timeout)
            ]
            if let appRoot = roots.appRoot {
                values.append(contentsOf: ["--app-root", appRoot.path])
            }
            if let installRoot = roots.installRoot {
                values.append(contentsOf: ["--install-root", installRoot.path])
            }
            if let logRoot = roots.logRoot {
                values.append(contentsOf: ["--log-root", logRoot.path])
            }
            return values
        case .stop:
            return ["system", "stop"]
        }
    }
}

public struct LocalRuntimeSystemStartReadiness: Equatable, Sendable {
    public let initImageReference: LocalImageReference
    public let initImageDigest: String
    public let manifestDigest: String
    public let snapshotURL: URL
    public let snapshotInfoURL: URL
    public let defaultKernelURL: URL

    public init(
        initImageReference: LocalImageReference,
        initImageDigest: String,
        manifestDigest: String,
        snapshotURL: URL,
        snapshotInfoURL: URL,
        defaultKernelURL: URL
    ) throws {
        guard initImageDigest.hasPrefix("sha256:"),
              manifestDigest.hasPrefix("sha256:"),
              snapshotURL.isFileURL,
              snapshotInfoURL.isFileURL,
              defaultKernelURL.isFileURL else {
            throw LocalRuntimeActionFailure.serviceStartReadinessUnavailable
        }
        self.initImageReference = initImageReference
        self.initImageDigest = initImageDigest
        self.manifestDigest = manifestDigest
        self.snapshotURL = snapshotURL.standardizedFileURL
        self.snapshotInfoURL = snapshotInfoURL.standardizedFileURL
        self.defaultKernelURL = defaultKernelURL.standardizedFileURL
    }
}

public protocol LocalRuntimeSystemStartReadinessProviding: Sendable {
    func capture(
        binding: AppleContainerRuntimeBinding,
        roots: LocalRuntimeSystemRoots
    ) throws -> LocalRuntimeSystemStartReadiness
}

public struct SystemLocalRuntimeStartReadinessProvider:
    LocalRuntimeSystemStartReadinessProviding
{
    private let applicationSupportRoot: URL

    public init(
        applicationSupportRoot: URL? = nil
    ) {
        self.applicationSupportRoot = applicationSupportRoot
            ?? FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first!.appendingPathComponent("com.apple.container")
    }

    public func capture(
        binding: AppleContainerRuntimeBinding,
        roots: LocalRuntimeSystemRoots
    ) throws -> LocalRuntimeSystemStartReadiness {
        let appRoot = roots.appRoot ?? applicationSupportRoot
        guard let dependencyVersion = dependencyVersion(
                  for: binding.surface.version.version
              ) else {
            throw LocalRuntimeActionFailure.serviceStartReadinessUnavailable
        }
        let stateURL = appRoot.appendingPathComponent("state.json")
        let state = try dictionary(at: stateURL)
        let expectedReference = "ghcr.io/apple/containerization/vminit:\(dependencyVersion)"
        let candidates = state.compactMap { key, value -> (String, [String: Any])? in
            guard key == expectedReference,
                  let object = value as? [String: Any] else { return nil }
            return (key, object)
        }
        guard candidates.count == 1,
              let candidate = candidates.first,
              let digest = candidate.1["digest"] as? String,
              digest.hasPrefix("sha256:") else {
            throw LocalRuntimeActionFailure.serviceStartReadinessUnavailable
        }
        let indexURL = appRoot
            .appendingPathComponent("content/blobs/sha256")
            .appendingPathComponent(String(digest.dropFirst("sha256:".count)))
        let index = try dictionary(at: indexURL)
        guard let manifests = index["manifests"] as? [[String: Any]],
              let manifest = manifests.first(where: { item in
                  guard let platform = item["platform"] as? [String: Any] else {
                      return false
                  }
                  return platform["os"] as? String == "linux"
                      && platform["architecture"] as? String
                        == binding.host.architecture
              }),
              let manifestDigest = manifest["digest"] as? String,
              manifestDigest.hasPrefix("sha256:") else {
            throw LocalRuntimeActionFailure.serviceStartReadinessUnavailable
        }
        let snapshotRoot = appRoot
            .appendingPathComponent("snapshots")
            .appendingPathComponent(
                String(manifestDigest.dropFirst("sha256:".count))
            )
        let snapshot = snapshotRoot.appendingPathComponent("snapshot")
        let snapshotInfo = snapshotRoot.appendingPathComponent("snapshot-info")
        let kernel = appRoot
            .appendingPathComponent("kernels")
            .appendingPathComponent(
                "default.kernel-\(binding.host.architecture)"
            )
            .resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: snapshot.path),
              FileManager.default.fileExists(atPath: snapshotInfo.path),
              FileManager.default.fileExists(atPath: kernel.path) else {
            throw LocalRuntimeActionFailure.serviceStartReadinessUnavailable
        }
        return try LocalRuntimeSystemStartReadiness(
            initImageReference: LocalImageReference(candidate.0),
            initImageDigest: digest,
            manifestDigest: manifestDigest,
            snapshotURL: snapshot,
            snapshotInfoURL: snapshotInfo,
            defaultKernelURL: kernel
        )
    }

    private func dependencyVersion(
        for cliVersion: AppleContainerVersion
    ) -> String? {
        switch (cliVersion.major, cliVersion.minor) {
        case (1, 0): "0.33.3"
        case (1, 1): "0.35.0"
        default: nil
        }
    }

    private func dictionary(at url: URL) throws -> [String: Any] {
        do {
            guard let value = try JSONSerialization.jsonObject(
                with: Data(contentsOf: url)
            ) as? [String: Any] else {
                throw LocalRuntimeActionFailure.serviceStartReadinessUnavailable
            }
            return value
        } catch let failure as LocalRuntimeActionFailure {
            throw failure
        } catch {
            throw LocalRuntimeActionFailure.serviceStartReadinessUnavailable
        }
    }
}
