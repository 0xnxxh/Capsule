import Foundation

extension RemoteDockerAdapter {
    public func render(
        _ request: RemoteDockerMutationRequest
    ) throws -> RemoteDockerCommand {
        let command: String
        switch request.action {
        case .containerStart(let identity):
            command = "docker container start \(quote(identity.id))"
        case .containerStop(let identity, let timeout):
            command = containerCommand("stop", identity, timeout: timeout)
        case .containerRestart(let identity, let timeout):
            command = containerCommand("restart", identity, timeout: timeout)
        case .containerKill(let identity, let signal):
            command = "docker container kill --signal \(quote(signal)) \(quote(identity.id))"
        case .containerRemove(let identity, let force, let removeVolumes):
            var values = ["docker container rm"]
            if force { values.append("--force") }
            if removeVolumes { values.append("--volumes") }
            values.append(quote(identity.id))
            command = values.joined(separator: " ")
        case .containerExec(let identity, let executable, let arguments):
            command = ([
                "docker container exec",
                quote(identity.id),
                quote(executable)
            ] + arguments.map(quote)).joined(separator: " ")
        case .imagePull(let reference):
            command = "docker image pull \(quote(reference))"
        case .imageTag(let identity, let target):
            command = "docker image tag \(quote(identity.id)) \(quote(target))"
        case .imageRemove(let identity, let force, let pruneChildren):
            var values = ["docker image rm"]
            if force { values.append("--force") }
            if !pruneChildren { values.append("--no-prune") }
            values.append(quote(identity.reference))
            command = values.joined(separator: " ")
        case .imagePrune(let allUnused):
            command = "docker image prune --force" + (allUnused ? " --all" : "")
        case .composePull(let project, let services):
            command = composeCommand(project, "pull", services: services)
        case .composeUp(
            let project,
            let services,
            let forceRecreate,
            let removeOrphans
        ):
            var options = ["--detach"]
            if forceRecreate { options.append("--force-recreate") }
            if removeOrphans { options.append("--remove-orphans") }
            command = composeCommand(
                project,
                "up",
                options: options,
                services: services
            )
        case .composeDown(let project, let removeVolumes, let removeOrphans):
            var options: [String] = []
            if removeVolumes { options.append("--volumes") }
            if removeOrphans { options.append("--remove-orphans") }
            command = composeCommand(project, "down", options: options)
        case .composeStart(let project, let services):
            command = composeCommand(project, "start", services: services)
        case .composeStop(let project, let services, let timeout):
            command = composeCommand(
                project,
                "stop",
                options: timeout.map { ["--timeout", String($0)] } ?? [],
                services: services
            )
        case .composeRestart(let project, let services, let timeout):
            command = composeCommand(
                project,
                "restart",
                options: timeout.map { ["--timeout", String($0)] } ?? [],
                services: services
            )
        case .composeLogs(let project, let services, let tail):
            command = composeCommand(
                project,
                "logs",
                options: ["--tail", String(tail)],
                services: services
            )
        }
        return RemoteDockerCommand(
            requestID: request.id,
            hostID: request.hostID,
            command: command,
            outputPolicy: request.outputPolicy
        )
    }

    func capabilityProbeCommand(
        _ capability: RemoteDockerCapability
    ) -> String {
        switch capability {
        case .imageJSON: "docker image ls --help"
        case .containerJSON: "docker container ls --help"
        case .statsJSON: "docker container stats --help"
        case .inspectJSON: "docker container inspect --help"
        case .composeJSON: "docker compose ls --help"
        case .composeConfigJSON: "docker compose config --help"
        case .containerMutations:
            probe([
                ("container_start", "docker container start --help"),
                ("container_stop", "docker container stop --help"),
                ("container_restart", "docker container restart --help"),
                ("container_kill", "docker container kill --help"),
                ("container_rm", "docker container rm --help")
            ])
        case .containerExec: "docker container exec --help"
        case .imageMutations:
            probe([
                ("image_pull", "docker image pull --help"),
                ("image_tag", "docker image tag --help"),
                ("image_rm", "docker image rm --help")
            ])
        case .imagePrune: "docker image prune --help"
        case .composeMutations:
            probe([
                ("compose_pull", "docker compose pull --help"),
                ("compose_up", "docker compose up --help"),
                ("compose_down", "docker compose down --help"),
                ("compose_start", "docker compose start --help"),
                ("compose_stop", "docker compose stop --help"),
                ("compose_restart", "docker compose restart --help")
            ])
        case .composeLogs: "docker compose logs --help"
        }
    }

    func supports(
        _ capability: RemoteDockerCapability,
        output: String
    ) -> Bool {
        switch capability {
        case .imageJSON, .containerJSON, .inspectJSON:
            output.contains("--format")
        case .statsJSON:
            contains(["--format", "--no-stream"], in: output)
        case .composeJSON, .composeConfigJSON:
            contains(["--format", "json"], in: output)
        case .containerMutations:
            section(output, "container_start", contains: ["Usage:"])
                && section(output, "container_stop", contains: ["--time"])
                && section(output, "container_restart", contains: ["--time"])
                && section(output, "container_kill", contains: ["--signal"])
                && section(output, "container_rm", contains: ["--force", "--volumes"])
        case .containerExec:
            contains(["CONTAINER", "COMMAND", "ARG"], in: output)
        case .imageMutations:
            section(output, "image_pull", contains: ["Usage:"])
                && section(output, "image_tag", contains: ["SOURCE_IMAGE", "TARGET_IMAGE"])
                && section(output, "image_rm", contains: ["--force", "--no-prune"])
        case .imagePrune:
            contains(["--all", "--force"], in: output)
        case .composeMutations:
            section(output, "compose_pull", contains: ["Usage:"])
                && section(output, "compose_up", contains: ["--detach", "--force-recreate", "--remove-orphans"])
                && section(output, "compose_down", contains: ["--volumes", "--remove-orphans"])
                && section(output, "compose_start", contains: ["Usage:"])
                && section(output, "compose_stop", contains: ["--timeout"])
                && section(output, "compose_restart", contains: ["--timeout"])
        case .composeLogs:
            output.contains("--tail")
        }
    }

    private func containerCommand(
        _ action: String,
        _ identity: RemoteDockerContainerIdentity,
        timeout: Int?
    ) -> String {
        var values = ["docker container \(action)"]
        if let timeout {
            values.append(contentsOf: ["--time", String(timeout)])
        }
        values.append(quote(identity.id))
        return values.joined(separator: " ")
    }

    private func composeCommand(
        _ project: RemoteDockerComposeProjectIdentity,
        _ action: String,
        options: [String] = [],
        services: [String] = []
    ) -> String {
        ([composePrefix(project), action] + options + services.map(quote))
            .joined(separator: " ")
    }

    private func probe(_ commands: [(String, String)]) -> String {
        commands.map { marker, command in
            "printf '__capsule_\(marker)__\\n'; \(command)"
        }.joined(separator: "; ")
    }

    private func contains(_ values: [String], in output: String) -> Bool {
        values.allSatisfy(output.contains)
    }

    private func section(
        _ output: String,
        _ marker: String,
        contains values: [String]
    ) -> Bool {
        let startMarker = "__capsule_\(marker)__"
        guard let start = output.range(of: startMarker) else { return false }
        let remainder = output[start.upperBound...]
        let end = remainder.range(of: "__capsule_")?.lowerBound
            ?? remainder.endIndex
        return contains(values, in: String(remainder[..<end]))
    }
}
