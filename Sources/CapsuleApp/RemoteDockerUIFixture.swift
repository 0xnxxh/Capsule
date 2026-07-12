import CapsuleCore
import Foundation

enum RemoteDockerUIFixture {
    @MainActor
    static func applyIfEnabled(
        to model: AppModel,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        guard environment["CAPSULE_REMOTE_DOCKER_UI_FIXTURE"] == "1" else {
            return
        }
        let hostID = UUID(uuidString: "D0C4E700-0000-4000-8000-000000000001")!
        let credentialID = UUID(uuidString: "D0C4E700-0000-4000-8000-000000000002")!
        let sampledAt = Date(timeIntervalSinceReferenceDate: 804_384_000)
        let host = CapsuleCore.Host(
            id: hostID,
            name: "prod-web-01",
            hostname: "10.24.8.11",
            username: "ops",
            credentialReferenceID: credentialID,
            group: "Production",
            tags: ["edge", "web"],
            environment: .production,
            defaultRemotePath: "/srv/www",
            createdAt: sampledAt,
            updatedAt: sampledAt
        )
        let credential = CredentialReference(
            id: credentialID,
            kind: .privateKey,
            vaultEntryID: credentialID,
            displayName: "Production deploy key"
        )
        let capability = RemoteDockerCapabilityVersion(
            dockerCLI: .init(major: 27, minor: 5, patch: 1, suffix: nil),
            engine: .init(major: 27, minor: 5, patch: 1, suffix: nil),
            apiVersion: "1.47",
            compose: .init(major: 2, minor: 32, patch: 4, suffix: nil),
            capabilities: Set(RemoteDockerCapability.allCases)
        )
        let adapter = RemoteDockerAdapter()
        let images = parse(
            adapter: adapter,
            request: request(host: host, operation: .listImages, capability: capability, sampledAt: sampledAt),
            output: [
                #"{"ID":"sha256:capsule-api","Repository":"capsule/api","Tag":"2.8.4","Digest":"sha256:api","CreatedAt":"6 days ago","Size":"412 MB"}"#,
                #"{"ID":"sha256:nginx","Repository":"nginx","Tag":"1.27","Digest":"sha256:nginx","CreatedAt":"18 days ago","Size":"192 MB"}"#,
                #"{"ID":"sha256:redis","Repository":"redis","Tag":"7.4","Digest":"sha256:redis","CreatedAt":"31 days ago","Size":"149 MB"}"#
            ].joined(separator: "\n"),
            as: [RemoteDockerImage].self
        )
        let containers = parse(
            adapter: adapter,
            request: request(host: host, operation: .listContainers, capability: capability, sampledAt: sampledAt),
            output: [
                #"{"ID":"e4d9a2f1","Names":"nginx-proxy","Image":"nginx:1.27","Command":"nginx -g daemon off;","CreatedAt":"18 days ago","Status":"Up 18 days (healthy)","State":"running","Ports":"0.0.0.0:80->80/tcp, 0.0.0.0:443->443/tcp","Labels":"com.docker.compose.project=web-stack,com.docker.compose.service=proxy,com.docker.compose.project.working_dir=/srv/www,com.docker.compose.project.config_files=/srv/www/compose.yml"}"#,
                #"{"ID":"a7c3d8e2","Names":"api-gateway","Image":"capsule/api:2.8.4","Command":"./server","CreatedAt":"6 days ago","Status":"Up 6 days (healthy)","State":"running","Ports":"0.0.0.0:8080->8080/tcp","Labels":"com.docker.compose.project=web-stack,com.docker.compose.service=api,com.docker.compose.project.working_dir=/srv/www,com.docker.compose.project.config_files=/srv/www/compose.yml"}"#,
                #"{"ID":"f8b2c4d1","Names":"queue-worker","Image":"capsule/api:2.8.4","Command":"./worker","CreatedAt":"6 days ago","Status":"Restarting (1) 8 seconds ago","State":"restarting","Ports":"","Labels":"com.docker.compose.project=web-stack,com.docker.compose.service=worker,com.docker.compose.project.working_dir=/srv/www,com.docker.compose.project.config_files=/srv/www/compose.yml"}"#,
                #"{"ID":"b4d1e9a7","Names":"redis-cache","Image":"redis:7.4","Command":"redis-server","CreatedAt":"31 days ago","Status":"Up 31 days (healthy)","State":"running","Ports":"6379/tcp","Labels":"com.docker.compose.project=monitoring,com.docker.compose.service=cache,com.docker.compose.project.working_dir=/opt/monitoring,com.docker.compose.project.config_files=/opt/monitoring/compose.yml"}"#
            ].joined(separator: "\n"),
            as: [RemoteDockerContainer].self
        )
        let stats = parse(
            adapter: adapter,
            request: request(host: host, operation: .listStats, capability: capability, sampledAt: sampledAt),
            output: [
                #"{"ID":"e4d9a2f1","Name":"nginx-proxy","CPUPerc":"0.4%","MemUsage":"128 MiB / 1 GiB","MemPerc":"12.5%","NetIO":"1.2 GB / 840 MB","BlockIO":"4.1 MB / 0 B","PIDs":"12"}"#,
                #"{"ID":"a7c3d8e2","Name":"api-gateway","CPUPerc":"3.8%","MemUsage":"482 MiB / 1 GiB","MemPerc":"47.1%","NetIO":"2.8 GB / 1.9 GB","BlockIO":"19 MB / 8 MB","PIDs":"28"}"#,
                #"{"ID":"f8b2c4d1","Name":"queue-worker","CPUPerc":"0.0%","MemUsage":"—","MemPerc":"0%","NetIO":"0 B / 0 B","BlockIO":"0 B / 0 B","PIDs":"0"}"#,
                #"{"ID":"b4d1e9a7","Name":"redis-cache","CPUPerc":"1.2%","MemUsage":"244 MiB / 1 GiB","MemPerc":"23.8%","NetIO":"4.2 GB / 3.7 GB","BlockIO":"31 MB / 4 MB","PIDs":"6"}"#
            ].joined(separator: "\n"),
            as: [RemoteDockerStats].self
        )
        let projects = parse(
            adapter: adapter,
            request: request(host: host, operation: .listComposeProjects, capability: capability, sampledAt: sampledAt),
            output: #"[{"Name":"web-stack","Status":"running(3)","ConfigFiles":"/srv/www/compose.yml"},{"Name":"monitoring","Status":"running(1)","ConfigFiles":"/opt/monitoring/compose.yml"}]"#,
            as: [RemoteDockerComposeProject].self
        )
        let services = Dictionary(grouping: containers) {
            [$0.composeProject ?? "", $0.composeService ?? ""]
        }.compactMap { key, values -> RemoteDockerComposeService? in
            guard key.count == 2, !key[0].isEmpty, !key[1].isEmpty else {
                return nil
            }
            return RemoteDockerComposeService(
                hostID: hostID,
                sampledAt: sampledAt,
                capabilityVersion: capability,
                projectName: key[0],
                name: key[1],
                containerIDs: values.map(\.id).sorted()
            )
        }.sorted {
            ($0.projectName, $0.name) < ($1.projectName, $1.name)
        }
        let snapshot = RemoteDockerSnapshot(
            hostID: hostID,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            images: images,
            containers: containers,
            stats: stats,
            composeProjects: projects,
            composeServices: services,
            composeContainers: containers,
            composeAvailability: .available(capability.compose!)
        )
        model.document = MetadataDocument(
            hosts: [host],
            credentialReferences: [credential],
            snapshots: [
                HostSnapshot(
                    hostID: hostID,
                    sampledAt: sampledAt,
                    latencyMilliseconds: 42,
                    cpuPercent: 38,
                    memoryPercent: 64,
                    diskPercent: 51,
                    uptimeSeconds: 1_594_800
                )
            ]
        )
        model.destination = .allHosts
        model.selectedHostID = hostID
        model.freshnessNow = sampledAt.addingTimeInterval(30)
        model.remoteDockerPresentations[hostID] = RemoteDockerPresentation(
            host: host,
            state: runtimeState(
                environment["CAPSULE_REMOTE_DOCKER_UI_STATE"],
                snapshot: snapshot,
                sampledAt: sampledAt
            ),
            mutation: mutationState(
                environment["CAPSULE_REMOTE_DOCKER_UI_STATE"],
                host: host,
                snapshot: snapshot
            )
        )
        model.isReady = true
    }

    private static func runtimeState(
        _ state: String?,
        snapshot: RemoteDockerSnapshot,
        sampledAt: Date
    ) -> RemoteDockerRuntimeState {
        guard state == "last-known" else {
            return .success(snapshot, lastAttemptedAt: sampledAt)
        }
        return .failure(
            lastSuccess: snapshot,
            attemptedAt: sampledAt.addingTimeInterval(120),
            capabilityVersion: snapshot.capabilityVersion,
            failure: .ssh(.operationTimedOut)
        )
    }

    private static func mutationState(
        _ state: String?,
        host: CapsuleCore.Host,
        snapshot: RemoteDockerSnapshot
    ) -> RemoteDockerPresentation.Mutation {
        guard state == "review" || state == "outcome-unknown",
              let container = snapshot.containers.first else {
            return .idle
        }
        let action = RemoteDockerMutationAction.containerRemove(
            container.identity,
            force: true,
            removeVolumes: true
        )
        let request = try! RemoteDockerMutationRequest(
            host: host,
            action: action,
            capabilityVersion: snapshot.capabilityVersion,
            baselineSampledAt: snapshot.sampledAt,
            timeoutSeconds: 45
        )
        let impact = RemoteDockerMutationImpact(
            hostID: host.id,
            sampledAt: snapshot.sampledAt,
            capabilityVersion: snapshot.capabilityVersion,
            risk: .elevated,
            targets: [
                .init(
                    kind: .container,
                    id: container.id,
                    name: container.name,
                    state: container.state
                )
            ],
            dependencies: [
                .init(
                    kind: .volume,
                    id: "web-stack-cache",
                    name: "web-stack-cache",
                    state: "attached"
                ),
                .init(
                    kind: .network,
                    id: "web-stack-default",
                    name: "web-stack-default",
                    state: "attached"
                )
            ],
            inUse: true,
            force: true,
            removeVolumes: true,
            irreversible: true,
            dataLossRisk: true,
            recoveryGuidance: "Restore persistent data from a verified backup, then recreate the container from the recorded image and Compose configuration.",
            projects: [container.composeProject].compactMap { $0 },
            services: [container.composeService].compactMap { $0 },
            containers: [container.name],
            networks: ["web-stack-default"],
            volumes: ["web-stack-cache"]
        )
        let plan = RemoteDockerMutationPlan(request: request, impact: impact)
        guard state == "outcome-unknown" else {
            return .reviewing(plan)
        }
        return .finished(
            plan,
            RemoteDockerMutationOutcome(
                requestID: request.id,
                hostID: host.id,
                remoteResult: nil,
                verification: .outcomeUnknown(
                    refresh: snapshot,
                    failure: .ssh(.operationTimedOut)
                ),
                auditPersistenceFailed: false
            )
        )
    }

    private static func request(
        host: CapsuleCore.Host,
        operation: RemoteDockerReadOperation,
        capability: RemoteDockerCapabilityVersion,
        sampledAt: Date
    ) -> RemoteDockerReadRequest {
        try! RemoteDockerReadRequest(
            host: host,
            operation: operation,
            capabilityVersion: capability,
            sampledAt: sampledAt,
            timeoutSeconds: 30
        )
    }

    private static func parse<Value>(
        adapter: RemoteDockerAdapter,
        request: RemoteDockerReadRequest,
        output: String,
        as _: Value.Type
    ) -> Value {
        let result = try! adapter.parse(
            request,
            result: RemoteCommandResult(
                requestID: request.id,
                standardOutput: output,
                standardError: "",
                exitStatus: 0,
                durationMilliseconds: 1
            ),
            sampledAt: request.sampledAt
        )
        switch result.payload {
        case .images(let value): return value as! Value
        case .containers(let value): return value as! Value
        case .stats(let value): return value as! Value
        case .composeProjects(let value): return value as! Value
        default: preconditionFailure("Unexpected Docker UI fixture payload")
        }
    }
}
