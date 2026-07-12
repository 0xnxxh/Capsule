import Crypto
import Foundation

public struct LocalStoredImageIdentity: Equatable, Sendable {
    public let requestedReference: LocalImageReference
    public let storedReference: LocalImageReference
    public let indexDigest: String
    public let manifestDigest: String
    public let platform: LocalImagePlatform

    public init(
        requestedReference: LocalImageReference,
        storedReference: LocalImageReference,
        indexDigest: String,
        manifestDigest: String,
        platform: LocalImagePlatform
    ) throws {
        guard indexDigest.hasPrefix("sha256:"),
              manifestDigest.hasPrefix("sha256:") else {
            throw LocalRuntimeActionFailure.buildReadinessUnavailable
        }
        self.requestedReference = requestedReference
        self.storedReference = storedReference
        self.indexDigest = indexDigest
        self.manifestDigest = manifestDigest
        self.platform = platform
    }
}

public struct LocalRuntimeImageBuildReadiness: Equatable, Sendable {
    public let appRoot: URL
    public let builder: LocalStoredImageIdentity
    public let baseImages: [LocalStoredImageIdentity]
    public let defaultKernelURL: URL

    public init(
        appRoot: URL,
        builder: LocalStoredImageIdentity,
        baseImages: [LocalStoredImageIdentity],
        defaultKernelURL: URL
    ) throws {
        guard appRoot.isFileURL,
              defaultKernelURL.isFileURL else {
            throw LocalRuntimeActionFailure.buildReadinessUnavailable
        }
        self.appRoot = appRoot.standardizedFileURL
        self.builder = builder
        self.baseImages = baseImages
        self.defaultKernelURL = defaultKernelURL.standardizedFileURL
    }
}

public protocol LocalRuntimeImageBuildReadinessProviding: Sendable {
    func capture(
        binding: AppleContainerRuntimeBinding,
        context: LocalImageBuildContext,
        platform: LocalImagePlatform?,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeImageBuildReadiness
}

public actor SystemLocalRuntimeImageBuildReadinessProvider:
    LocalRuntimeImageBuildReadinessProviding
{
    private let runner: any LocalProcessRunning
    private let environment: LocalProcessEnvironment

    public init(
        runner: any LocalProcessRunning = LocalProcessRunner(),
        environment: LocalProcessEnvironment? = nil
    ) {
        self.runner = runner
        self.environment = environment ?? Self.systemEnvironment()
    }

    public func capture(
        binding: AppleContainerRuntimeBinding,
        context: LocalImageBuildContext,
        platform: LocalImagePlatform?,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeImageBuildReadiness {
        do {
            guard binding.service.state == .running,
                  let appRoot = binding.service.appRoot,
                  LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
                throw LocalRuntimeActionFailure.buildReadinessUnavailable
            }
            let config = try await readBuildConfiguration(
                binding: binding,
                timeoutSeconds: timeoutSeconds
            )
            let store = try LocalOCIImageStore(appRoot: appRoot)
            let builder = try store.resolve(
                requestedReference: LocalImageReference(config.image),
                platform: try LocalImagePlatform("linux/arm64")
            )
            let defaultPlatform = try platform
                ?? LocalImagePlatform("linux/\(binding.host.architecture)")
            let baseImages = try context.baseImages.map { dependency in
                try store.resolve(
                    requestedReference: dependency.reference,
                    platform: dependency.platform ?? defaultPlatform
                )
            }
            let kernel = appRoot
                .appendingPathComponent("kernels")
                .appendingPathComponent(
                    "default.kernel-\(binding.host.architecture)"
                )
                .resolvingSymlinksInPath()
            guard FileManager.default.fileExists(atPath: kernel.path) else {
                throw LocalRuntimeActionFailure.buildReadinessUnavailable
            }
            return try LocalRuntimeImageBuildReadiness(
                appRoot: appRoot,
                builder: builder,
                baseImages: baseImages,
                defaultKernelURL: kernel
            )
        } catch let failure as LocalRuntimeActionFailure {
            throw failure
        } catch {
            throw LocalRuntimeActionFailure.buildReadinessUnavailable
        }
    }

    private func readBuildConfiguration(
        binding: AppleContainerRuntimeBinding,
        timeoutSeconds: Double
    ) async throws -> BuildConfiguration {
        let request = try LocalProcessRequest(
            executableURL: binding.binary.executableURL,
            arguments: ["system", "property", "list", "--format", "json"],
            environment: environment,
            timeoutSeconds: timeoutSeconds
        )
        let result = try await runner.execute(request)
        guard result.requestID == request.id,
              result.executableURL == request.executableURL,
              result.arguments == request.arguments,
              result.terminationReason == .exit,
              result.terminationStatus == 0 else {
            throw LocalRuntimeActionFailure.buildReadinessUnavailable
        }
        struct Payload: Decodable { let build: BuildConfiguration }
        return try JSONDecoder().decode(
            Payload.self,
            from: Data(result.standardOutput.utf8)
        ).build
    }

    private struct BuildConfiguration: Decodable {
        let image: String
    }

    private static func systemEnvironment() -> LocalProcessEnvironment {
        let source = ProcessInfo.processInfo.environment
        let values = ["HOME", "LANG", "LC_ALL", "LC_CTYPE", "LOGNAME", "TMPDIR", "USER"]
            .reduce(into: [String: String]()) { result, key in
                if let value = source[key] { result[key] = value }
            }
        return (try? LocalProcessEnvironment(values: values)) ?? .empty
    }
}

private struct LocalOCIImageStore {
    private let root: URL
    private let state: [String: StateEntry]

    var references: [String] { state.keys.sorted() }

    init(appRoot: URL) throws {
        root = appRoot.standardizedFileURL
        state = try JSONDecoder().decode(
            [String: StateEntry].self,
            from: Data(contentsOf: root.appendingPathComponent("state.json"))
        )
    }

    func resolve(
        requestedReference: LocalImageReference,
        platform: LocalImagePlatform
    ) throws -> LocalStoredImageIdentity {
        let candidates = referenceCandidates(requestedReference.rawValue)
        guard let match = candidates.compactMap({ candidate in
            state[candidate].map { (candidate, $0) }
        }).first else {
            throw LocalRuntimeActionFailure.buildReadinessUnavailable
        }
        let indexData = try blob(match.1.digest, expectedSize: match.1.size)
        let index = try JSONDecoder().decode(Index.self, from: indexData)
        let requested = platform.rawValue.split(separator: "/").map(String.init)
        guard let manifest = index.manifests.first(where: {
            $0.platform.os == requested[0]
                && $0.platform.architecture == requested[1]
                && (requested.count < 3 || $0.platform.variant == requested[2])
        }) else {
            throw LocalRuntimeActionFailure.buildReadinessUnavailable
        }
        let manifestData = try blob(manifest.digest, expectedSize: manifest.size)
        let manifestObject = try JSONDecoder().decode(Manifest.self, from: manifestData)
        _ = try blob(
            manifestObject.config.digest,
            expectedSize: manifestObject.config.size
        )
        for layer in manifestObject.layers {
            _ = try blob(layer.digest, expectedSize: layer.size)
        }
        return try LocalStoredImageIdentity(
            requestedReference: requestedReference,
            storedReference: LocalImageReference(match.0),
            indexDigest: match.1.digest,
            manifestDigest: manifest.digest,
            platform: platform
        )
    }

    private func blob(_ digest: String, expectedSize: Int) throws -> Data {
        guard digest.hasPrefix("sha256:") else {
            throw LocalRuntimeActionFailure.buildReadinessUnavailable
        }
        let data = try Data(
            contentsOf: root
                .appendingPathComponent("content/blobs/sha256")
                .appendingPathComponent(String(digest.dropFirst(7)))
        )
        guard data.count == expectedSize,
              "sha256:" + SHA256.hash(data: data).map({
                  String(format: "%02x", $0)
              }).joined() == digest else {
            throw LocalRuntimeActionFailure.buildReadinessUnavailable
        }
        return data
    }

    private func referenceCandidates(_ value: String) -> [String] {
        var candidates = [value]
        if !value.contains("/") {
            candidates.append("docker.io/library/\(value)")
        } else if value.firstIndex(of: "/").map({
            let host = value[..<$0]
            return !host.contains(".") && !host.contains(":") && host != "localhost"
        }) == true {
            candidates.append("docker.io/\(value)")
        }
        return candidates
    }

    private struct StateEntry: Decodable {
        let digest: String
        let size: Int
    }

    private struct Descriptor: Decodable {
        let digest: String
        let size: Int
    }

    private struct Index: Decodable {
        let manifests: [PlatformDescriptor]
    }

    private struct PlatformDescriptor: Decodable {
        let digest: String
        let size: Int
        let platform: Platform
    }

    private struct Platform: Decodable {
        let os: String
        let architecture: String
        let variant: String?
    }

    private struct Manifest: Decodable {
        let config: Descriptor
        let layers: [Descriptor]
    }
}
