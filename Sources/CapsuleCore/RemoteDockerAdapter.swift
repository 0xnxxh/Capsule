import Foundation

public struct RemoteDockerAdapter: Sendable {
    private static let minimumDockerVersion = RemoteDockerSemanticVersion(
        major: 24,
        minor: 0,
        patch: 9,
        suffix: nil
    )
    private static let minimumComposeVersion = RemoteDockerSemanticVersion(
        major: 2,
        minor: 24,
        patch: 7,
        suffix: nil
    )

    public init() {}

    public func render(_ request: RemoteDockerReadRequest) throws -> RemoteDockerCommand {
        let command: String
        switch request.operation {
        case .dockerClientVersion:
            command = "docker --version"
        case .dockerServerVersion:
            command = "docker version --format '{{json .Server}}'"
        case .composeVersion:
            command = "docker compose version --format json"
        case .capabilityProbe(let capability):
            command = capabilityProbeCommand(capability)
        case .listImages:
            command = "docker image ls --all --no-trunc --format '{{json .}}'"
        case .listContainers:
            command = "docker container ls --all --no-trunc --format '{{json .}}'"
        case .listStats:
            command = "docker container stats --all --no-stream --no-trunc --format '{{json .}}'"
        case .listComposeProjects:
            command = "docker compose ls --all --format json"
        case .composeContainers(let project):
            command = composePrefix(project) + " ps --all --format json"
        case .containerLogs(let identity, let tail):
            command = "docker container logs --tail \(tail) \(quote(identity.id))"
        case .containerInspect(let identity), .containerPorts(let identity):
            command = "docker container inspect \(quote(identity.id))"
        case .composeConfig(let project):
            command = composePrefix(project) + " config --format json"
        }
        return RemoteDockerCommand(
            requestID: request.id,
            hostID: request.hostID,
            command: command,
            outputPolicy: try outputPolicy(for: request.operation)
        )
    }

    public func parse(
        _ request: RemoteDockerReadRequest,
        result: RemoteCommandResult,
        sampledAt: Date = Date()
    ) throws -> RemoteDockerReadResult {
        guard request.id == result.requestID else {
            throw RemoteDockerFailure.requestMismatch
        }
        let parsed = try parsePayload(
            request: request,
            result: result,
            sampledAt: sampledAt
        )
        return RemoteDockerReadResult(
            requestID: request.id,
            hostID: request.hostID,
            sampledAt: sampledAt,
            capabilityVersion: parsed.capability,
            durationMilliseconds: result.durationMilliseconds,
            standardError: result.standardError,
            payload: parsed.payload
        )
    }

    private func parsePayload(
        request: RemoteDockerReadRequest,
        result: RemoteCommandResult,
        sampledAt: Date
    ) throws -> (
        capability: RemoteDockerCapabilityVersion,
        payload: RemoteDockerReadPayload
    ) {
        switch request.operation {
        case .dockerClientVersion:
            return try parseClient(request, result.standardOutput, sampledAt)
        case .dockerServerVersion:
            return try parseEngine(request, result.standardOutput, sampledAt)
        case .composeVersion:
            return try parseCompose(request, result.standardOutput, sampledAt)
        case .capabilityProbe(let capability):
            return try parseCapability(request, capability, result.standardOutput)
        case .listImages:
            return (request.capabilityVersion, .images(try parseImages(request, result.standardOutput, sampledAt)))
        case .listContainers:
            return (request.capabilityVersion, .containers(try parseContainers(request, result.standardOutput, sampledAt, parser: .containers)))
        case .listStats:
            return (request.capabilityVersion, .stats(try parseStats(request, result.standardOutput, sampledAt)))
        case .listComposeProjects:
            return (request.capabilityVersion, .composeProjects(try parseProjects(request, result.standardOutput, sampledAt)))
        case .composeContainers:
            return (request.capabilityVersion, .composeContainers(try parseContainers(request, result.standardOutput, sampledAt, parser: .composeContainers)))
        case .containerLogs(let identity, _):
            return (
                request.capabilityVersion,
                .logs(RemoteDockerLogs(
                    hostID: request.hostID,
                    sampledAt: sampledAt,
                    capabilityVersion: request.capabilityVersion,
                    containerID: identity.id,
                    standardOutput: result.standardOutput,
                    standardError: result.standardError
                ))
            )
        case .containerInspect:
            return (request.capabilityVersion, .inspect(try parseInspect(request, result.standardOutput, sampledAt)))
        case .containerPorts(let identity):
            return (request.capabilityVersion, .ports(try parsePorts(request, identity, result.standardOutput, sampledAt)))
        case .composeConfig(let project):
            return (request.capabilityVersion, .composeConfig(try parseConfig(request, project, result.standardOutput, sampledAt)))
        }
    }

    private func parseClient(
        _ request: RemoteDockerReadRequest,
        _ output: String,
        _ sampledAt: Date
    ) throws -> (RemoteDockerCapabilityVersion, RemoteDockerReadPayload) {
        let prefix = "Docker version "
        guard output.hasPrefix(prefix),
              let rawVersion = output.dropFirst(prefix.count)
                .split(separator: ",")
                .first else {
            throw RemoteDockerFailure.parserFailure(.discovery)
        }
        let version = try RemoteDockerSemanticVersion.parse(String(rawVersion))
        guard version >= Self.minimumDockerVersion else {
            throw RemoteDockerFailure.unsupportedVersion
        }
        var capability = request.capabilityVersion
        capability.dockerCLI = version
        let info = RemoteDockerClientInfo(
            hostID: request.hostID,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            version: version,
            apiVersion: nil
        )
        return (capability, .dockerClient(info))
    }

    private func parseEngine(
        _ request: RemoteDockerReadRequest,
        _ output: String,
        _ sampledAt: Date
    ) throws -> (RemoteDockerCapabilityVersion, RemoteDockerReadPayload) {
        let object = try jsonObject(output, parser: .discovery)
        let version = try versionValue(object, parser: .discovery)
        guard version >= Self.minimumDockerVersion else {
            throw RemoteDockerFailure.unsupportedVersion
        }
        var capability = request.capabilityVersion
        capability.engine = version
        capability.apiVersion = string(object, keys: ["ApiVersion", "APIVersion"])
            ?? capability.apiVersion
        let info = RemoteDockerEngineInfo(
            hostID: request.hostID,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            version: version,
            apiVersion: capability.apiVersion
        )
        return (capability, .dockerEngine(info))
    }

    private func parseCompose(
        _ request: RemoteDockerReadRequest,
        _ output: String,
        _ sampledAt: Date
    ) throws -> (RemoteDockerCapabilityVersion, RemoteDockerReadPayload) {
        let object = try jsonObject(output, parser: .discovery)
        guard let raw = string(object, keys: ["version", "Version"]) else {
            throw RemoteDockerFailure.parserFailure(.discovery)
        }
        let version = try RemoteDockerSemanticVersion.parse(raw)
        guard version >= Self.minimumComposeVersion else {
            throw RemoteDockerFailure.unsupportedVersion
        }
        var capability = request.capabilityVersion
        capability.compose = version
        let info = RemoteDockerComposeInfo(
            hostID: request.hostID,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            version: version,
            apiVersion: nil
        )
        return (capability, .compose(info))
    }

    private func parseCapability(
        _ request: RemoteDockerReadRequest,
        _ capabilityValue: RemoteDockerCapability,
        _ output: String
    ) throws -> (RemoteDockerCapabilityVersion, RemoteDockerReadPayload) {
        guard capabilityRequirements(capabilityValue).allSatisfy(output.contains) else {
            throw RemoteDockerFailure.unsupportedOutput
        }
        var capability = request.capabilityVersion
        capability.capabilities.insert(capabilityValue)
        return (capability, .capability(capabilityValue))
    }

    private func parseImages(
        _ request: RemoteDockerReadRequest,
        _ output: String,
        _ sampledAt: Date
    ) throws -> [RemoteDockerImage] {
        try jsonLines(output, parser: .images).map { object in
            guard let id = string(object, keys: ["ID", "Id"]) else {
                throw RemoteDockerFailure.parserFailure(.images)
            }
            return RemoteDockerImage(
                hostID: request.hostID,
                sampledAt: sampledAt,
                capabilityVersion: request.capabilityVersion,
                id: id,
                repository: string(object, keys: ["Repository"]) ?? "<none>",
                tag: string(object, keys: ["Tag"]) ?? "<none>",
                digest: string(object, keys: ["Digest"]) ?? "<none>",
                createdAt: string(object, keys: ["CreatedAt", "CreatedSince"]) ?? "",
                size: string(object, keys: ["Size"]) ?? ""
            )
        }
    }

    private func parseContainers(
        _ request: RemoteDockerReadRequest,
        _ output: String,
        _ sampledAt: Date,
        parser: RemoteDockerParser
    ) throws -> [RemoteDockerContainer] {
        try jsonRecords(output, parser: parser).map { object in
            guard let id = string(object, keys: ["ID", "Id"]) else {
                throw RemoteDockerFailure.parserFailure(parser)
            }
            let labels = labelMap(object["Labels"])
            return RemoteDockerContainer(
                hostID: request.hostID,
                sampledAt: sampledAt,
                capabilityVersion: request.capabilityVersion,
                id: id,
                name: string(object, keys: ["Names", "Name"]) ?? id,
                image: string(object, keys: ["Image"]) ?? "",
                command: string(object, keys: ["Command"]) ?? "",
                createdAt: string(object, keys: ["CreatedAt", "Created"]) ?? "",
                status: string(object, keys: ["Status"]) ?? "",
                state: string(object, keys: ["State"]) ?? "",
                ports: string(object, keys: ["Ports", "Publishers"]) ?? "",
                composeProject: string(object, keys: ["Project"])
                    ?? labels["com.docker.compose.project"],
                composeService: string(object, keys: ["Service"])
                    ?? labels["com.docker.compose.service"],
                composeWorkingDirectory: string(object, keys: ["WorkingDir"])
                    ?? labels["com.docker.compose.project.working_dir"],
                composeConfigFiles: splitCSV(
                    string(object, keys: ["ConfigFiles"])
                        ?? labels["com.docker.compose.project.config_files"]
                )
            )
        }
    }

    private func parseStats(
        _ request: RemoteDockerReadRequest,
        _ output: String,
        _ sampledAt: Date
    ) throws -> [RemoteDockerStats] {
        try jsonLines(output, parser: .stats).map { object in
            guard let id = string(object, keys: ["Container", "ID"]) else {
                throw RemoteDockerFailure.parserFailure(.stats)
            }
            return RemoteDockerStats(
                hostID: request.hostID,
                sampledAt: sampledAt,
                capabilityVersion: request.capabilityVersion,
                containerID: id,
                name: string(object, keys: ["Name"]) ?? id,
                cpuPercent: percent(string(object, keys: ["CPUPerc"])),
                memoryUsage: string(object, keys: ["MemUsage"]) ?? "",
                memoryPercent: percent(string(object, keys: ["MemPerc"])),
                networkIO: string(object, keys: ["NetIO"]) ?? "",
                blockIO: string(object, keys: ["BlockIO"]) ?? "",
                pids: string(object, keys: ["PIDs"]).flatMap(Int.init)
            )
        }
    }

    private func parseProjects(
        _ request: RemoteDockerReadRequest,
        _ output: String,
        _ sampledAt: Date
    ) throws -> [RemoteDockerComposeProject] {
        try jsonRecords(output, parser: .composeProjects).map { object in
            guard let name = string(object, keys: ["Name"]) else {
                throw RemoteDockerFailure.parserFailure(.composeProjects)
            }
            let configFiles = splitCSV(string(object, keys: ["ConfigFiles"]))
            guard !configFiles.isEmpty else {
                throw RemoteDockerFailure.parserFailure(.composeProjects)
            }
            return RemoteDockerComposeProject(
                hostID: request.hostID,
                sampledAt: sampledAt,
                capabilityVersion: request.capabilityVersion,
                name: name,
                status: string(object, keys: ["Status"]) ?? "",
                configFiles: configFiles
            )
        }
    }

    private func parseInspect(
        _ request: RemoteDockerReadRequest,
        _ output: String,
        _ sampledAt: Date
    ) throws -> RemoteDockerInspect {
        let object = try singleArrayObject(output, parser: .inspect)
        let config = dictionary(object["Config"])
        let state = dictionary(object["State"])
        let hostConfig = dictionary(object["HostConfig"])
        guard let id = string(object, keys: ["Id", "ID"]) else {
            throw RemoteDockerFailure.parserFailure(.inspect)
        }
        let mounts = array(object["Mounts"]).compactMap { value -> RemoteDockerMount? in
            guard let mount = value as? [String: Any] else { return nil }
            return RemoteDockerMount(
                type: string(mount, keys: ["Type"]) ?? "",
                source: string(mount, keys: ["Source"]) ?? "",
                destination: string(mount, keys: ["Destination"]) ?? "",
                mode: string(mount, keys: ["Mode"]) ?? "",
                readWrite: mount["RW"] as? Bool ?? false
            )
        }
        return RemoteDockerInspect(
            hostID: request.hostID,
            sampledAt: sampledAt,
            capabilityVersion: request.capabilityVersion,
            id: id,
            name: (string(object, keys: ["Name"]) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/")),
            image: string(config, keys: ["Image"]) ?? "",
            state: string(state, keys: ["Status"]) ?? "",
            running: state["Running"] as? Bool ?? false,
            networkMode: string(hostConfig, keys: ["NetworkMode"]) ?? "",
            labels: stringDictionary(config["Labels"]),
            mounts: mounts
        )
    }

    private func parsePorts(
        _ request: RemoteDockerReadRequest,
        _ identity: RemoteDockerContainerIdentity,
        _ output: String,
        _ sampledAt: Date
    ) throws -> [RemoteDockerPortBinding] {
        let object = try singleArrayObject(output, parser: .ports)
        let network = dictionary(object["NetworkSettings"])
        let ports = dictionary(network["Ports"])
        return try ports.keys.sorted().flatMap { key -> [RemoteDockerPortBinding] in
            let components = key.split(separator: "/", maxSplits: 1)
            guard components.count == 2, let containerPort = Int(components[0]) else {
                throw RemoteDockerFailure.parserFailure(.ports)
            }
            let base = { (hostIP: String?, hostPort: Int?) in
                RemoteDockerPortBinding(
                    hostID: request.hostID,
                    sampledAt: sampledAt,
                    capabilityVersion: request.capabilityVersion,
                    containerID: identity.id,
                    containerPort: containerPort,
                    protocolName: String(components[1]),
                    hostIP: hostIP,
                    hostPort: hostPort
                )
            }
            guard let bindings = ports[key] as? [[String: Any]], !bindings.isEmpty else {
                return [base(nil, nil)]
            }
            return bindings.map { binding in
                base(
                    string(binding, keys: ["HostIp"]),
                    string(binding, keys: ["HostPort"]).flatMap(Int.init)
                )
            }
        }
    }

    private func parseConfig(
        _ request: RemoteDockerReadRequest,
        _ project: RemoteDockerComposeProjectIdentity,
        _ output: String,
        _ sampledAt: Date
    ) throws -> RemoteDockerComposeConfigSummary {
        let object = try jsonObject(output, parser: .composeConfig)
        return RemoteDockerComposeConfigSummary(
            hostID: request.hostID,
            sampledAt: sampledAt,
            capabilityVersion: request.capabilityVersion,
            projectName: string(object, keys: ["name"]) ?? project.name,
            services: dictionary(object["services"]).keys.sorted(),
            networks: dictionary(object["networks"]).keys.sorted(),
            volumes: dictionary(object["volumes"]).keys.sorted()
        )
    }

    private func composePrefix(_ project: RemoteDockerComposeProjectIdentity) -> String {
        var values = ["docker compose", "--project-name", quote(project.name)]
        for file in project.configFiles {
            values.append(contentsOf: ["--file", quote(file)])
        }
        return values.joined(separator: " ")
    }

    private func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    private func outputPolicy(
        for operation: RemoteDockerReadOperation
    ) throws -> RemoteCommandOutputPolicy {
        switch operation {
        case .containerLogs, .containerInspect, .containerPorts, .composeConfig:
            try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 8 * 1_024 * 1_024,
                maximumStandardErrorBytes: 1 * 1_024 * 1_024,
                maximumCombinedOutputBytes: 9 * 1_024 * 1_024
            )
        default:
            try RemoteCommandOutputPolicy(
                maximumStandardOutputBytes: 4 * 1_024 * 1_024,
                maximumStandardErrorBytes: 1 * 1_024 * 1_024,
                maximumCombinedOutputBytes: 5 * 1_024 * 1_024
            )
        }
    }

    private func capabilityProbeCommand(_ capability: RemoteDockerCapability) -> String {
        switch capability {
        case .imageJSON: "docker image ls --help"
        case .containerJSON: "docker container ls --help"
        case .statsJSON: "docker container stats --help"
        case .inspectJSON: "docker container inspect --help"
        case .composeJSON: "docker compose ls --help"
        case .composeConfigJSON: "docker compose config --help"
        }
    }

    private func capabilityRequirements(_ capability: RemoteDockerCapability) -> [String] {
        switch capability {
        case .imageJSON, .containerJSON, .inspectJSON:
            ["--format"]
        case .statsJSON:
            ["--format", "--no-stream"]
        case .composeJSON:
            ["--format", "json"]
        case .composeConfigJSON:
            ["--format", "json"]
        }
    }

}
