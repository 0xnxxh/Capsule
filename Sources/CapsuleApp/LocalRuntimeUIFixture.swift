import CapsuleCore
import Foundation

enum LocalRuntimeUIFixture {
    @MainActor
    static func applyIfEnabled(
        to model: AppModel,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws {
        guard environment["CAPSULE_LOCAL_RUNTIME_UI_FIXTURE"] == "1" else {
            return
        }
        let payload = try Payload(environment: environment)

        model.destination = .localRuntime
        if environment["CAPSULE_LOCAL_RUNTIME_UI_STATE"] == "refreshing-retained" {
            model.localRuntimeDiscovery = .loading(previous: payload.discovery)
        } else {
            model.localRuntimeDiscovery = .loaded(payload.discovery)
        }
        model.localRuntimeResources = payload.resources
        model.localRuntimeStats = payload.stats
        model.localRuntimeResourceAction = payload.action
        model.document.localRuntimeHistory = payload.history
        model.freshnessNow = payload.sampledAt.addingTimeInterval(30)
        model.isReady = true
    }

    private struct Payload {
        let sampledAt: Date
        let discovery: LocalRuntimeDiscoverySnapshot
        let resources: AppModel.LocalRuntimeResourceState
        let stats: LocalRuntimeResourceSnapshot<LocalContainerStats>
        let action: AppModel.LocalRuntimeResourceActionState
        let history: [LocalRuntimeHistoryEntry]

        init(environment: [String: String]) throws {
            sampledAt = Date(timeIntervalSinceReferenceDate: 804_384_000)
            let binding = try runtimeBinding(sampledAt: sampledAt)
            let inventory = try resourceInventory(
                binding: binding,
                sampledAt: sampledAt
            )
            discovery = LocalRuntimeUIFixture.discovery(
                binding: binding,
                inventory: inventory,
                sampledAt: sampledAt
            )
            resources = resourceState(
                environment["CAPSULE_LOCAL_RUNTIME_UI_STATE"],
                inventory: inventory,
                attemptedAt: sampledAt.addingTimeInterval(120)
            )
            stats = LocalRuntimeUIFixture.stats(
                binding: binding,
                sampledAt: sampledAt,
                containers: inventory.containers.values
            )
            action = try actionState(
                environment["CAPSULE_LOCAL_RUNTIME_UI_STATE"],
                binding: binding,
                inventory: inventory,
                sampledAt: sampledAt
            )
            history = try LocalRuntimeUIFixture.history(sampledAt: sampledAt)
        }
    }

    private static func runtimeBinding(
        sampledAt: Date
    ) throws -> AppleContainerRuntimeBinding {
        let version = AppleContainerVersionInfo(
            version: try AppleContainerVersion.parse("1.1.0"),
            buildType: "release",
            commit: "gate8-local-runtime"
        )
        return AppleContainerRuntimeBinding(
            host: AppleContainerHostPlatform(
                operatingSystemVersion: .init(
                    majorVersion: 27,
                    minorVersion: 0,
                    patchVersion: 0
                ),
                buildVersion: "27A123",
                architecture: "arm64"
            ),
            binary: AppleContainerBinaryIdentity(
                executableURL: URL(fileURLWithPath: "/usr/local/bin/container"),
                fileSystemIdentifier: "fixture:container",
                sizeBytes: 8_388_608,
                modificationDate: sampledAt.addingTimeInterval(-86_400)
            ),
            surface: try .proven(version: version),
            service: AppleContainerServiceInfo(
                state: .running,
                apiServerVersion: "1.1.0",
                buildType: "release",
                commit: "gate8-local-runtime",
                appRoot: URL(fileURLWithPath: "/Library/Application Support/com.apple.container"),
                installRoot: URL(fileURLWithPath: "/usr/local"),
                logRoot: URL(fileURLWithPath: "/Library/Logs/com.apple.container")
            )
        )
    }

    private static func resourceInventory(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date
    ) throws -> LocalRuntimeResourceInventory {
        let provenance = LocalRuntimeResourceProvenance(
            binding: binding,
            sampledAt: sampledAt
        )
        let containers = try [
            container("nginx-proxy", image: "nginx:1.27", state: .running, mounts: 1, networks: 1),
            container("api-gateway", image: "capsule/api:2.8.4", state: .running, mounts: 2, networks: 1),
            container("queue-worker", image: "capsule/api:2.8.4", state: .stopping, mounts: 1, networks: 1),
            container("redis-cache", image: "redis:7.4", state: .running, mounts: 1, networks: 1)
        ]
        let images = try [
            image("capsule/api:2.8.4", digest: "sha256:0f8a4d3f71a4", size: 432_013_312),
            image("nginx:1.27", digest: "sha256:49c2f4d1384a", size: 201_326_592),
            image("redis:7.4", digest: "sha256:a9b0eb5014ad", size: 156_237_824)
        ]
        let volumes = try [
            LocalVolumeSummary(
                id: LocalVolumeResourceID("api-data"),
                driver: "virtiofs",
                format: "ext4",
                createdAt: sampledAt.addingTimeInterval(-604_800),
                labels: ["service": "api"],
                options: [:],
                sizeBytes: 21_474_836_480,
                isAnonymous: false
            ),
            LocalVolumeSummary(
                id: LocalVolumeResourceID("redis-data"),
                driver: "virtiofs",
                format: "ext4",
                createdAt: sampledAt.addingTimeInterval(-2_592_000),
                labels: ["service": "redis"],
                options: [:],
                sizeBytes: 8_589_934_592,
                isAnonymous: false
            ),
            LocalVolumeSummary(
                id: LocalVolumeResourceID("build-cache"),
                driver: "virtiofs",
                format: "ext4",
                createdAt: sampledAt.addingTimeInterval(-172_800),
                labels: [:],
                options: [:],
                sizeBytes: 4_294_967_296,
                isAnonymous: false
            )
        ]
        let networks = try [
            LocalNetworkSummary(
                id: LocalNetworkResourceID("runtime-default"),
                mode: "nat",
                createdAt: sampledAt.addingTimeInterval(-2_592_000),
                labels: ["scope": "runtime"],
                plugin: "default",
                ipv4Subnet: "192.168.64.0/24",
                ipv6Subnet: nil,
                isBuiltin: true
            ),
            LocalNetworkSummary(
                id: LocalNetworkResourceID("backend"),
                mode: "host-only",
                createdAt: sampledAt.addingTimeInterval(-604_800),
                labels: ["scope": "services"],
                plugin: "default",
                ipv4Subnet: "192.168.65.0/24",
                ipv6Subnet: "fd00:65::/64",
                isBuiltin: false
            )
        ]
        let registries = try [
            LocalRegistrySummary(
                endpoint: LocalRegistryEndpoint("registry.example.com"),
                account: LocalRegistryAccount("release-bot"),
                createdAt: sampledAt.addingTimeInterval(-2_592_000),
                modifiedAt: sampledAt.addingTimeInterval(-86_400)
            ),
            LocalRegistrySummary(
                endpoint: LocalRegistryEndpoint("ghcr.io"),
                account: LocalRegistryAccount("capsule-ci"),
                createdAt: sampledAt.addingTimeInterval(-1_209_600),
                modifiedAt: sampledAt.addingTimeInterval(-172_800)
            )
        ]
        return LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: sampledAt,
            containers: .available(containers, provenance: provenance),
            images: .available(images, provenance: provenance),
            volumes: .available(volumes, provenance: provenance),
            networks: .available(networks, provenance: provenance),
            registries: .available(registries, provenance: provenance)
        )
    }

    private static func container(
        _ id: String,
        image: String,
        state: LocalContainerState,
        mounts: Int,
        networks: Int
    ) throws -> LocalContainerSummary {
        LocalContainerSummary(
            id: try LocalContainerResourceID(id),
            imageReference: image,
            state: state,
            createdAt: Date(timeIntervalSinceReferenceDate: 803_779_200),
            labels: ["com.capsule.service": id],
            mountCount: mounts,
            networkCount: networks
        )
    }

    private static func image(
        _ reference: String,
        digest: String,
        size: Int64
    ) throws -> LocalImageSummary {
        LocalImageSummary(
            reference: try LocalImageReference(reference),
            digest: digest,
            createdAt: Date(timeIntervalSinceReferenceDate: 803_779_200),
            variants: [
                LocalImageVariant(
                    operatingSystem: "linux",
                    architecture: "arm64",
                    variant: nil,
                    digest: digest,
                    sizeBytes: size
                )
            ]
        )
    }

    private static func discovery(
        binding: AppleContainerRuntimeBinding,
        inventory: LocalRuntimeResourceInventory,
        sampledAt: Date
    ) -> LocalRuntimeDiscoverySnapshot {
        LocalRuntimeDiscoverySnapshot(
            platform: binding.host,
            hostSupport: .supported,
            binaryState: .installed(binding.binary),
            versionState: .installed(binding.surface.version),
            serviceState: .init(info: binding.service),
            capabilities: AppleContainerCapabilitySnapshot(
                values: Set(AppleContainerCapability.allCases)
            ),
            runningResources: .count(
                inventory.containers.values.filter { $0.state == .running }.count
            ),
            sampledAt: sampledAt,
            issues: []
        )
    }

    private static func resourceState(
        _ state: String?,
        inventory: LocalRuntimeResourceInventory,
        attemptedAt: Date
    ) -> AppModel.LocalRuntimeResourceState {
        if state == "refreshing-retained" {
            return .refreshing(previous: inventory)
        }
        guard state == "last-known" else { return .loaded(inventory) }
        let retained = LocalRuntimeResourceInventory(
            binding: inventory.binding,
            attemptedAt: attemptedAt,
            containers: LocalRuntimeResourceSnapshot<LocalContainerSummary>
                .unavailable(
                    .commandFailed,
                    attemptedAt: attemptedAt,
                    binding: inventory.binding
                ).retainingLastKnown(from: inventory.containers),
            images: LocalRuntimeResourceSnapshot<LocalImageSummary>
                .unavailable(
                    .commandFailed,
                    attemptedAt: attemptedAt,
                    binding: inventory.binding
                ).retainingLastKnown(from: inventory.images),
            volumes: LocalRuntimeResourceSnapshot<LocalVolumeSummary>
                .unavailable(
                    .commandFailed,
                    attemptedAt: attemptedAt,
                    binding: inventory.binding
                ).retainingLastKnown(from: inventory.volumes),
            networks: LocalRuntimeResourceSnapshot<LocalNetworkSummary>
                .unavailable(
                    .commandFailed,
                    attemptedAt: attemptedAt,
                    binding: inventory.binding
                ).retainingLastKnown(from: inventory.networks),
            registries: LocalRuntimeResourceSnapshot<LocalRegistrySummary>
                .unavailable(
                    .commandFailed,
                    attemptedAt: attemptedAt,
                    binding: inventory.binding
                ).retainingLastKnown(from: inventory.registries)
        )
        return .failed(lastKnown: retained, failure: .localProcess(.timedOut))
    }

    private static func stats(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        containers: [LocalContainerSummary]
    ) -> LocalRuntimeResourceSnapshot<LocalContainerStats> {
        let values = containers.enumerated().map { index, container in
            LocalContainerStats(
                id: container.id,
                memoryUsageBytes: UInt64(134_217_728 * (index + 1)),
                memoryLimitBytes: 1_073_741_824,
                cpuUsageMicroseconds: UInt64(150_000 * (index + 1)),
                networkReceiveBytes: UInt64(10_485_760 * (index + 1)),
                networkTransmitBytes: UInt64(6_291_456 * (index + 1)),
                blockReadBytes: UInt64(2_097_152 * (index + 1)),
                blockWriteBytes: UInt64(1_048_576 * (index + 1)),
                processCount: UInt64(8 + index * 5)
            )
        }
        return .available(
            values,
            provenance: LocalRuntimeResourceProvenance(
                binding: binding,
                sampledAt: sampledAt
            )
        )
    }

    private static func actionState(
        _ state: String?,
        binding: AppleContainerRuntimeBinding,
        inventory: LocalRuntimeResourceInventory,
        sampledAt: Date
    ) throws -> AppModel.LocalRuntimeResourceActionState {
        guard state == "review" || state == "outcome-unknown",
              let container = inventory.containers.values.first(where: {
                  $0.id.rawValue == "api-gateway"
              }) else {
            return .idle
        }
        let identity = try LocalContainerIdentity(
            binding: binding,
            sampledAt: sampledAt,
            id: container.id
        )
        let action = LocalContainerAction.containerDelete(identity, force: true)
        let request = try LocalRuntimeActionRequest(
            executableURL: binding.binary.executableURL,
            binding: binding,
            action: action,
            baselineSampledAt: sampledAt,
            timeoutSeconds: 45
        )
        let impact = LocalRuntimeActionImpact(
            binding: binding,
            sampledAt: sampledAt,
            risk: .elevated,
            targets: [
                .init(
                    kind: .container,
                    id: container.id.rawValue,
                    state: container.state.rawValue
                )
            ],
            dependencies: [
                .init(kind: .volume, id: "api-data", state: "attached"),
                .init(kind: .network, id: "backend", state: "attached")
            ],
            running: true,
            inUse: true,
            force: true,
            irreversible: true,
            dataLossRisk: true,
            recoveryGuidance: "Restore verified data, then recreate the container from the recorded image and settings."
        )
        let preview = LocalRuntimeActionCommandPreview(
            executableURL: binding.binary.executableURL,
            arguments: ["delete", "--force", container.id.rawValue]
        )
        let plan = LocalRuntimeActionPlan(
            request: request,
            impact: impact,
            preview: preview,
            preparedAt: sampledAt,
            expiresAt: sampledAt.addingTimeInterval(300)
        )
        if state == "outcome-unknown" {
            return .finished(
                .container(plan),
                .container(
                    LocalRuntimeActionOutcome(
                        planID: plan.id,
                        requestID: plan.request.id,
                        processResult: nil,
                        verification: .outcomeUnknown(
                            inventory,
                            .localProcess(.timedOut)
                        ),
                        auditPersistenceFailed: false
                    )
                )
            )
        }
        return .reviewing(.container(plan))
    }

    private static func history(
        sampledAt: Date
    ) throws -> [LocalRuntimeHistoryEntry] {
        try [
            LocalRuntimeHistoryEntry(
                action: .containerStart,
                target: LocalRuntimeHistoryTarget(
                    kind: .container,
                    value: "nginx-proxy"
                ),
                occurredAt: sampledAt.addingTimeInterval(-3_600),
                outcome: .verified
            ),
            LocalRuntimeHistoryEntry(
                action: .imagePull,
                target: LocalRuntimeHistoryTarget(
                    kind: .image,
                    value: "capsule/api:2.8.4"
                ),
                occurredAt: sampledAt.addingTimeInterval(-7_200),
                outcome: .verified
            ),
            LocalRuntimeHistoryEntry(
                action: .containerDelete,
                target: LocalRuntimeHistoryTarget(
                    kind: .container,
                    value: "old-worker"
                ),
                occurredAt: sampledAt.addingTimeInterval(-86_400),
                outcome: .executedUnconfirmed
            )
        ]
    }
}
