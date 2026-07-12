import Foundation

public struct AppleContainerImageActionAdapter: Sendable {
    public init() {}

    public func renderOneShot(
        _ request: LocalRuntimeImageActionRequest
    ) throws -> LocalProcessRequest {
        guard !request.action.requiresStreaming else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        return try processRequest(request)
    }

    public func renderStreaming(
        _ request: LocalRuntimeImageActionRequest,
        policy: LocalStreamingProcessPolicy = .standard
    ) throws -> LocalStreamingProcessRequest {
        guard request.action.requiresStreaming else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        return LocalStreamingProcessRequest(
            base: try processRequest(request),
            policy: policy
        )
    }

    private func processRequest(
        _ request: LocalRuntimeImageActionRequest
    ) throws -> LocalProcessRequest {
        try LocalProcessRequest(
            id: request.id,
            executableURL: request.executableURL,
            arguments: arguments(for: request.action),
            environment: .empty,
            timeoutSeconds: request.timeoutSeconds
        )
    }

    private func arguments(for action: LocalRuntimeImageAction) -> [String] {
        switch action {
        case .pull(let reference, let platform, _):
            var values = [
                "image", "pull", "--scheme", "http", "--progress", "plain"
            ]
            if let platform {
                values.append(contentsOf: ["--platform", platform.rawValue])
            }
            values.append(reference.rawValue)
            return values
        case .build(let context, let tag, let platform, let noCache):
            var values = [
                "build", "--file", context.dockerfileURL.path,
                "--tag", tag.rawValue
            ]
            if let platform {
                values.append(contentsOf: ["--platform", platform.rawValue])
            }
            values.append(contentsOf: ["--progress", "plain"])
            if noCache { values.append("--no-cache") }
            values.append(context.contextURL.path)
            return values
        case .tag(let identity, let target):
            return [
                "image", "tag", identity.reference.rawValue, target.rawValue
            ]
        case .push(let identity, _):
            return [
                "image", "push", "--scheme", "http", "--progress", "plain",
                identity.reference.rawValue
            ]
        case .delete(let identity, let force):
            return ["image", "delete"] + (force ? ["--force"] : [])
                + [identity.reference.rawValue]
        case .prune(let allUnused):
            return ["image", "prune"] + (allUnused ? ["--all"] : [])
        }
    }
}
