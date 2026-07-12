import Crypto
import Foundation

public struct LocalImagePlatform: Equatable, Sendable {
    public let rawValue: String

    public init(_ rawValue: String) throws {
        let parts = rawValue.split(separator: "/", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count),
              parts.allSatisfy({ Self.valid(String($0)) }) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        self.rawValue = rawValue
    }

    private static func valid(_ value: String) -> Bool {
        (1...64).contains(value.utf8.count)
            && value.unicodeScalars.allSatisfy {
                CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0)
            }
    }
}

public enum LocalRuntimeRegistryAuthorization: Equatable, Sendable {
    case blocked
    case anonymousLoopback(host: String, port: Int, runID: String)
    case authenticatedLoopback(
        endpoint: LocalRegistryEndpoint,
        account: LocalRegistryAccount,
        modifiedAt: Date,
        runID: String
    )

    public static func controlledAnonymousLoopback(
        host: String,
        port: Int,
        runID: String
    ) throws -> Self {
        guard (1...65_535).contains(port),
              runID.hasPrefix("capsule-g6-"),
              Self.validRunID(runID),
              host == "\(runID).localhost" else {
            throw LocalRuntimeActionFailure.registryNotAuthorized
        }
        return .anonymousLoopback(host: host, port: port, runID: runID)
    }

    public static func controlledAuthenticatedLoopback(
        identity: LocalRegistryIdentity,
        runID: String
    ) throws -> Self {
        guard runID.hasPrefix("capsule-g7-"),
              Self.validRunID(runID),
              identity.endpoint.rawValue.hasPrefix("\(runID).localhost:") else {
            throw LocalRuntimeActionFailure.registryNotAuthorized
        }
        return .authenticatedLoopback(
            endpoint: identity.endpoint,
            account: identity.account,
            modifiedAt: identity.modifiedAt,
            runID: runID
        )
    }

    func validate(reference: LocalImageReference) throws {
        switch self {
        case .anonymousLoopback(let host, let port, let runID):
            guard reference.rawValue.hasPrefix("\(host):\(port)/\(runID)") else {
                throw LocalRuntimeActionFailure.registryNotAuthorized
            }
        case .authenticatedLoopback(let endpoint, _, _, let runID):
            guard reference.rawValue.hasPrefix("\(endpoint.rawValue)/\(runID)/") else {
                throw LocalRuntimeActionFailure.registryNotAuthorized
            }
        case .blocked:
            throw LocalRuntimeActionFailure.registryNotAuthorized
        }
    }

    func validate(inventory: LocalRuntimeResourceInventory) throws {
        switch self {
        case .anonymousLoopback:
            return
        case .authenticatedLoopback(let endpoint, let account, let modifiedAt, _):
            let registries = try inventory.registries.requireAvailable()
            guard registries.contains(where: {
                $0.endpoint == endpoint
                    && $0.account == account
                    && $0.modifiedAt == modifiedAt
            }) else {
                throw LocalRuntimeActionFailure.stateDrift
            }
        case .blocked:
            throw LocalRuntimeActionFailure.registryNotAuthorized
        }
    }

    private static func validRunID(_ value: String) -> Bool {
        value.utf8.count <= 128
            && value.unicodeScalars.allSatisfy {
                CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0)
            }
    }
}

public struct LocalImageBuildContext: Equatable, Sendable {
    private static let sensitiveNames: Set<String> = [
        ".env", ".netrc", "id_rsa", "id_ed25519", "credentials", "config.json"
    ]

    public let contextURL: URL
    public let dockerfileURL: URL
    public let totalBytes: Int64
    public let fileCount: Int
    public let identity: String
    public let maximumBytes: Int64
    public let maximumFiles: Int
    public let baseImages: [LocalImageBuildDependency]

    public init(
        contextURL: URL,
        dockerfileURL: URL,
        maximumBytes: Int64 = 256 * 1_024 * 1_024,
        maximumFiles: Int = 10_000
    ) throws {
        let context = URL(
            fileURLWithPath: contextURL.standardizedFileURL.resolvingSymlinksInPath().path
        )
        let dockerfile = URL(
            fileURLWithPath: dockerfileURL.standardizedFileURL.resolvingSymlinksInPath().path
        )
        let contextPath = context.path.hasSuffix("/") ? context.path : context.path + "/"
        guard context.isFileURL,
              dockerfile.isFileURL,
              context.path.hasPrefix("/"),
              dockerfile.path.hasPrefix(contextPath),
              FileManager.default.fileExists(atPath: dockerfile.path),
              ["Dockerfile", "Containerfile"].contains(dockerfile.lastPathComponent),
              maximumBytes > 0,
              maximumFiles > 0 else {
            throw LocalRuntimeActionFailure.unsafeBuildContext
        }
        let scan = try Self.scan(
            context: context,
            maximumBytes: maximumBytes,
            maximumFiles: maximumFiles
        )
        self.contextURL = context
        self.dockerfileURL = dockerfile
        totalBytes = scan.bytes
        fileCount = scan.paths.count
        self.maximumBytes = maximumBytes
        self.maximumFiles = maximumFiles
        baseImages = try Self.parseBaseImages(dockerfile)
        identity = Self.identity(
            context: context,
            dockerfile: dockerfile,
            paths: scan.paths,
            bytes: scan.bytes
        )
    }

    private static func parseBaseImages(
        _ dockerfile: URL
    ) throws -> [LocalImageBuildDependency] {
        let data = try Data(contentsOf: dockerfile)
        guard data.count < 16 * 1_024,
              let text = String(data: data, encoding: .utf8) else {
            throw LocalRuntimeActionFailure.unsafeBuildContext
        }
        var stages = Set<String>()
        var dependencies: [LocalImageBuildDependency] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.lowercased().hasPrefix("# syntax=") {
                throw LocalRuntimeActionFailure.unsafeBuildContext
            }
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            guard !line.contains("\\") else {
                throw LocalRuntimeActionFailure.unsafeBuildContext
            }
            let fields = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard fields.first?.lowercased() == "from" else { continue }
            var index = 1
            var platform: LocalImagePlatform?
            if fields.indices.contains(index), fields[index].hasPrefix("--platform=") {
                let value = String(fields[index].dropFirst("--platform=".count))
                guard !value.contains("$") else {
                    throw LocalRuntimeActionFailure.unsafeBuildContext
                }
                platform = try LocalImagePlatform(value)
                index += 1
            }
            guard fields.indices.contains(index),
                  !fields[index].contains("$") else {
                throw LocalRuntimeActionFailure.unsafeBuildContext
            }
            let rawReference = fields[index]
            if rawReference.lowercased() != "scratch",
               !stages.contains(rawReference.lowercased()) {
                let reference: LocalImageReference
                do {
                    reference = try LocalImageReference(rawReference)
                } catch {
                    throw LocalRuntimeActionFailure.unsafeBuildContext
                }
                let dependency = LocalImageBuildDependency(
                    reference: reference,
                    platform: platform
                )
                if !dependencies.contains(dependency) {
                    dependencies.append(dependency)
                }
            }
            index += 1
            if fields.indices.contains(index) {
                guard fields[index].lowercased() == "as",
                      fields.indices.contains(index + 1),
                      fields.count == index + 2 else {
                    throw LocalRuntimeActionFailure.unsafeBuildContext
                }
                stages.insert(fields[index + 1].lowercased())
            }
        }
        return dependencies
    }

    private static func scan(
        context: URL,
        maximumBytes: Int64,
        maximumFiles: Int
    ) throws -> (paths: [String], bytes: Int64) {
        let keys: [URLResourceKey] = [
            .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: context,
            includingPropertiesForKeys: keys,
            options: []
        ) else { throw LocalRuntimeActionFailure.unsafeBuildContext }
        var paths: [String] = []
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: Set(keys))
            guard values.isSymbolicLink != true,
                  values.isDirectory == true || values.isRegularFile == true,
                  !sensitiveNames.contains(url.lastPathComponent.lowercased()) else {
                throw LocalRuntimeActionFailure.unsafeBuildContext
            }
            if values.isRegularFile == true {
                total += Int64(values.fileSize ?? 0)
                let normalizedURL = URL(
                    fileURLWithPath: url.standardizedFileURL.resolvingSymlinksInPath().path
                )
                let relativePath = normalizedURL.pathComponents
                    .dropFirst(context.pathComponents.count)
                    .joined(separator: "/")
                guard !relativePath.isEmpty,
                      !relativePath.hasPrefix("../") else {
                    throw LocalRuntimeActionFailure.unsafeBuildContext
                }
                paths.append(relativePath)
            }
            guard total <= maximumBytes,
                  paths.count <= maximumFiles else {
                throw LocalRuntimeActionFailure.unsafeBuildContext
            }
        }
        return (paths.sorted(), total)
    }

    private static func identity(
        context: URL,
        dockerfile: URL,
        paths: [String],
        bytes: Int64
    ) -> String {
        var input = Data()
        let dockerfileRelative = dockerfile.pathComponents
            .dropFirst(context.pathComponents.count)
            .joined(separator: "/")
        for value in [context.path, dockerfileRelative, String(bytes)] {
            input.append(Data(value.utf8))
            input.append(0)
        }
        for path in paths {
            input.append(Data(path.utf8))
            input.append(0)
            let data = try? Data(
                contentsOf: context.appendingPathComponent(path),
                options: []
            )
            input.append(data ?? Data())
            input.append(0)
        }
        return SHA256.hash(data: input).map {
            String(format: "%02x", $0)
        }.joined()
    }
}

public struct LocalImageBuildDependency: Equatable, Sendable {
    public let reference: LocalImageReference
    public let platform: LocalImagePlatform?

    public init(
        reference: LocalImageReference,
        platform: LocalImagePlatform?
    ) {
        self.reference = reference
        self.platform = platform
    }
}

public enum LocalRuntimeImageAction: Equatable, Sendable {
    case pull(
        reference: LocalImageReference,
        platform: LocalImagePlatform?,
        registry: LocalRuntimeRegistryAuthorization
    )
    case build(
        context: LocalImageBuildContext,
        tag: LocalImageReference,
        platform: LocalImagePlatform?,
        noCache: Bool
    )
    case tag(LocalImageIdentity, target: LocalImageReference)
    case push(LocalImageIdentity, registry: LocalRuntimeRegistryAuthorization)
    case delete(LocalImageIdentity, force: Bool)
    case prune(allUnused: Bool)

    var capability: AppleContainerOperationCapability {
        switch self {
        case .pull: .imagePull
        case .build: .imageBuild
        case .tag: .imageTag
        case .push: .imagePush
        case .delete: .imageDelete
        case .prune: .imagePrune
        }
    }

    var requiresStreaming: Bool {
        switch self {
        case .pull, .build, .push: true
        case .tag, .delete, .prune: false
        }
    }
}

public struct LocalRuntimeImageActionRequest: Equatable, Sendable {
    public let id: UUID
    public let executableURL: URL
    public let binding: AppleContainerRuntimeBinding
    public let action: LocalRuntimeImageAction
    public let baselineSampledAt: Date
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        executableURL: URL,
        binding: AppleContainerRuntimeBinding,
        action: LocalRuntimeImageAction,
        baselineSampledAt: Date,
        timeoutSeconds: Double
    ) throws {
        let normalized = executableURL.standardizedFileURL
        guard normalized == binding.binary.executableURL.standardizedFileURL,
              binding.service.state == .running,
              binding.surface.supports(action.capability),
              baselineSampledAt.timeIntervalSince1970 >= 0,
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw binding.service.state == .running
                ? LocalRuntimeActionFailure.invalidRequest
                : LocalRuntimeActionFailure.serviceUnavailable
        }
        try Self.validate(action, binding: binding, sampledAt: baselineSampledAt)
        self.id = id
        self.executableURL = normalized
        self.binding = binding
        self.action = action
        self.baselineSampledAt = baselineSampledAt
        self.timeoutSeconds = timeoutSeconds
    }

    private static func validate(
        _ action: LocalRuntimeImageAction,
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date
    ) throws {
        switch action {
        case .pull(let reference, _, let registry):
            try validateMutationReference(reference)
            try registry.validate(reference: reference)
        case .push(let identity, let registry):
            try validate(identity, binding: binding, sampledAt: sampledAt)
            try validateMutationReference(identity.reference)
            try registry.validate(reference: identity.reference)
        case .tag(let identity, let target):
            try validate(identity, binding: binding, sampledAt: sampledAt)
            try validateMutationReference(identity.reference)
            try validateMutationReference(target)
        case .delete(let identity, _):
            try validate(identity, binding: binding, sampledAt: sampledAt)
            try validateMutationReference(identity.reference)
        case .build(_, let tag, _, _):
            try validateMutationReference(tag)
        case .prune:
            break
        }
    }

    private static func validateMutationReference(
        _ reference: LocalImageReference
    ) throws {
        guard !reference.rawValue.hasPrefix("-"),
              !reference.rawValue.contains(where: { $0.isWhitespace }) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
    }

    private static func validate(
        _ identity: LocalImageIdentity,
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date
    ) throws {
        guard identity.binding == binding,
              identity.sampledAt == sampledAt else {
            throw LocalRuntimeActionFailure.requestStale
        }
    }
}
