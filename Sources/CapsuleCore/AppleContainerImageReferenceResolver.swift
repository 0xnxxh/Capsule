import Foundation

public protocol LocalRuntimeImageReferenceResolving: Sendable {
    func resolveTagTarget(
        _ reference: LocalImageReference,
        binding: AppleContainerRuntimeBinding,
        timeoutSeconds: Double
    ) async throws -> LocalImageReference
}

public actor SystemLocalRuntimeImageReferenceResolver:
    LocalRuntimeImageReferenceResolving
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

    public func resolveTagTarget(
        _ reference: LocalImageReference,
        binding: AppleContainerRuntimeBinding,
        timeoutSeconds: Double
    ) async throws -> LocalImageReference {
        do {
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
                throw LocalRuntimeActionFailure.truthUnavailable
            }
            let payload = try JSONDecoder().decode(
                Configuration.self,
                from: Data(result.standardOutput.utf8)
            )
            return try LocalImageReference(
                Self.normalized(reference.rawValue, domain: payload.registry.domain)
            )
        } catch let failure as LocalRuntimeActionFailure {
            throw failure
        } catch {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
    }

    private static func normalized(_ value: String, domain: String) -> String {
        let first = value.split(separator: "/", maxSplits: 1).first.map(String.init) ?? value
        let hasDomain = first.contains(".") || first.contains(":") || first == "localhost"
        var normalized = hasDomain ? value : "\(domain)/\(value)"
        let tail = normalized.split(separator: "/").last.map(String.init) ?? normalized
        if !tail.contains(":"), !tail.contains("@") {
            normalized += ":latest"
        }
        if ["docker.io", "registry-1.docker.io"].contains(domain),
           !hasDomain,
           !value.contains("/") {
            normalized = "\(domain)/library/\(value)"
            if !tail.contains(":"), !tail.contains("@") {
                normalized += ":latest"
            }
        }
        return normalized
    }

    private struct Configuration: Decodable {
        let registry: Registry
        struct Registry: Decodable { let domain: String }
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
