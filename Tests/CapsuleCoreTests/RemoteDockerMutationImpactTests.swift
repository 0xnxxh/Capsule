import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerMutationImpactTests: XCTestCase {
    func testContainerRemoveImpactIncludesStateMountProjectAndFlags() throws {
        let fixture = try ImpactFixture()
        let request = try fixture.request(
            .containerRemove(
                fixture.container.identity,
                force: true,
                removeVolumes: true
            )
        )

        let impact = try RemoteDockerMutationImpactCalculator.calculate(
            request: request,
            snapshot: fixture.snapshot,
            containerInspects: [fixture.inspect],
            composeConfigs: [fixture.config]
        )

        XCTAssertEqual(impact.risk, .elevated)
        XCTAssertEqual(impact.targets.map(\.id), ["container1"])
        XCTAssertEqual(impact.targets.map(\.state), ["running"])
        XCTAssertEqual(
            impact.dependencies.map { "\($0.kind.rawValue):\($0.id)" },
            [
                "composeProject:demo",
                "image:sha256:image",
                "volume:volume-data"
            ]
        )
        XCTAssertEqual(impact.affectedCount, 1)
        XCTAssertTrue(impact.force)
        XCTAssertTrue(impact.removeVolumes)
        XCTAssertTrue(impact.irreversible)
        XCTAssertTrue(impact.dataLossRisk)
        XCTAssertNil(impact.reclaimableBytes)
        XCTAssertFalse(impact.recoveryGuidance.isEmpty)
    }

    func testImageRemoveAndPruneUseExactContainerImageDependencies() throws {
        let fixture = try ImpactFixture()
        let imageRequest = try fixture.request(
            .imageRemove(fixture.image.identity, force: false, pruneChildren: true)
        )
        let imageImpact = try RemoteDockerMutationImpactCalculator.calculate(
            request: imageRequest,
            snapshot: fixture.snapshot,
            containerInspects: [fixture.inspect],
            composeConfigs: []
        )

        XCTAssertEqual(imageImpact.targets.map(\.id), ["sha256:image"])
        XCTAssertEqual(imageImpact.dependencies.map(\.id), ["container1"])
        XCTAssertTrue(imageImpact.inUse)
        XCTAssertNil(imageImpact.reclaimableBytes)

        let prune = try fixture.request(.imagePrune(allUnused: true))
        let pruneImpact = try RemoteDockerMutationImpactCalculator.calculate(
            request: prune,
            snapshot: fixture.snapshot,
            containerInspects: [fixture.inspect],
            composeConfigs: []
        )
        XCTAssertEqual(pruneImpact.targets.map(\.id), ["sha256:unused"])
        XCTAssertFalse(pruneImpact.inUse)
        XCTAssertNil(pruneImpact.reclaimableBytes)

        let dangling = RemoteDockerImage(
            hostID: fixture.host.id,
            sampledAt: fixture.sampledAt,
            capabilityVersion: fixture.capability,
            id: "sha256:dangling",
            repository: "<none>",
            tag: "<none>",
            digest: "<none>",
            createdAt: "now",
            size: "2MB"
        )
        let danglingSnapshot = RemoteDockerSnapshot(
            hostID: fixture.snapshot.hostID,
            sampledAt: fixture.snapshot.sampledAt,
            capabilityVersion: fixture.snapshot.capabilityVersion,
            images: fixture.snapshot.images + [dangling],
            containers: fixture.snapshot.containers,
            stats: fixture.snapshot.stats,
            composeProjects: fixture.snapshot.composeProjects,
            composeServices: fixture.snapshot.composeServices,
            composeContainers: fixture.snapshot.composeContainers,
            composeAvailability: fixture.snapshot.composeAvailability
        )
        let danglingOnly = try fixture.request(.imagePrune(allUnused: false))
        let danglingImpact = try RemoteDockerMutationImpactCalculator.calculate(
            request: danglingOnly,
            snapshot: danglingSnapshot,
            containerInspects: [fixture.inspect],
            composeConfigs: []
        )
        XCTAssertEqual(danglingImpact.targets.map(\.id), ["sha256:dangling"])
    }

    func testImageRemoveTargetsOnlyTheBoundReferenceForSharedImageID() throws {
        let fixture = try ImpactFixture()
        let alias = RemoteDockerImage(
            hostID: fixture.host.id,
            sampledAt: fixture.sampledAt,
            capabilityVersion: fixture.capability,
            id: fixture.image.id,
            repository: "capsule",
            tag: "alias",
            digest: "<none>",
            createdAt: "now",
            size: "10MB"
        )
        let snapshot = RemoteDockerSnapshot(
            hostID: fixture.snapshot.hostID,
            sampledAt: fixture.snapshot.sampledAt,
            capabilityVersion: fixture.snapshot.capabilityVersion,
            images: [alias] + fixture.snapshot.images,
            containers: fixture.snapshot.containers,
            stats: fixture.snapshot.stats,
            composeProjects: fixture.snapshot.composeProjects,
            composeServices: fixture.snapshot.composeServices,
            composeContainers: fixture.snapshot.composeContainers,
            composeAvailability: fixture.snapshot.composeAvailability
        )
        let request = try fixture.request(
            .imageRemove(fixture.image.identity, force: true, pruneChildren: true)
        )

        let impact = try RemoteDockerMutationImpactCalculator.calculate(
            request: request,
            snapshot: snapshot,
            containerInspects: [fixture.inspect],
            composeConfigs: []
        )

        XCTAssertEqual(
            impact.targets.map(\.name),
            ["capsule:latest"]
        )
    }

    func testComposeDownImpactIncludesProjectResourcesAndDataLoss() throws {
        let fixture = try ImpactFixture()
        let request = try fixture.request(
            .composeDown(
                fixture.project.identity,
                removeVolumes: true,
                removeOrphans: true
            )
        )

        let impact = try RemoteDockerMutationImpactCalculator.calculate(
            request: request,
            snapshot: fixture.snapshot,
            containerInspects: [fixture.inspect],
            composeConfigs: [fixture.config]
        )

        XCTAssertEqual(impact.projects, ["demo"])
        XCTAssertEqual(impact.services, ["web"])
        XCTAssertEqual(impact.containers, ["container1"])
        XCTAssertEqual(impact.networks, ["default"])
        XCTAssertEqual(impact.volumes, ["data"])
        XCTAssertTrue(impact.removeVolumes)
        XCTAssertTrue(impact.removeOrphans)
        XCTAssertTrue(impact.dataLossRisk)
        XCTAssertEqual(impact.risk, .elevated)
    }

    func testKillAndForceRecreateAreElevated() throws {
        let fixture = try ImpactFixture()
        let kill = try fixture.request(
            .containerKill(fixture.container.identity, signal: "SIGKILL")
        )
        let killImpact = try RemoteDockerMutationImpactCalculator.calculate(
            request: kill,
            snapshot: fixture.snapshot,
            containerInspects: [],
            composeConfigs: []
        )
        XCTAssertEqual(killImpact.risk, .elevated)
        XCTAssertTrue(killImpact.irreversible)

        let recreate = try fixture.request(
            .composeUp(
                fixture.project.identity,
                services: ["web"],
                forceRecreate: true,
                removeOrphans: true
            )
        )
        let recreateImpact = try RemoteDockerMutationImpactCalculator.calculate(
            request: recreate,
            snapshot: fixture.snapshot,
            containerInspects: [],
            composeConfigs: [fixture.config]
        )
        XCTAssertEqual(recreateImpact.risk, .elevated)
        XCTAssertTrue(recreateImpact.forceRecreate)
        XCTAssertTrue(recreateImpact.removeOrphans)
        XCTAssertEqual(recreateImpact.services, ["web"])
    }

    func testIncompleteImageUseAndUnknownComposeServiceFailClosed() throws {
        let fixture = try ImpactFixture()
        let remove = try fixture.request(
            .imageRemove(fixture.image.identity, force: false, pruneChildren: false)
        )
        XCTAssertThrowsError(
            try RemoteDockerMutationImpactCalculator.calculate(
                request: remove,
                snapshot: fixture.snapshot,
                containerInspects: [],
                composeConfigs: []
            )
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .impactUnavailable) }

        let unknownService = try fixture.request(
            .composeStart(fixture.project.identity, services: ["worker"])
        )
        XCTAssertThrowsError(
            try RemoteDockerMutationImpactCalculator.calculate(
                request: unknownService,
                snapshot: fixture.snapshot,
                containerInspects: [],
                composeConfigs: [fixture.config]
            )
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .impactUnavailable) }
    }

    func testMissingExactImpactDataFailsClosed() throws {
        let fixture = try ImpactFixture()
        let removeContainer = try fixture.request(
            .containerRemove(
                fixture.container.identity,
                force: false,
                removeVolumes: false
            )
        )
        XCTAssertThrowsError(
            try RemoteDockerMutationImpactCalculator.calculate(
                request: removeContainer,
                snapshot: fixture.snapshot,
                containerInspects: [],
                composeConfigs: []
            )
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .impactUnavailable) }

        let down = try fixture.request(
            .composeDown(
                fixture.project.identity,
                removeVolumes: false,
                removeOrphans: false
            )
        )
        XCTAssertThrowsError(
            try RemoteDockerMutationImpactCalculator.calculate(
                request: down,
                snapshot: fixture.snapshot,
                containerInspects: [fixture.inspect],
                composeConfigs: []
            )
        ) { XCTAssertEqual($0 as? RemoteDockerFailure, .impactUnavailable) }
    }
}

struct ImpactFixture {
    let host: CapsuleCore.Host
    let capability: RemoteDockerCapabilityVersion
    let sampledAt = Date(timeIntervalSince1970: 700)
    let container: RemoteDockerContainer
    let image: RemoteDockerImage
    let unusedImage: RemoteDockerImage
    let project: RemoteDockerComposeProject
    let inspect: RemoteDockerInspect
    let config: RemoteDockerComposeConfigSummary
    let snapshot: RemoteDockerSnapshot

    init() throws {
        host = CapsuleCore.Host(
            name: "Docker Host",
            hostname: "127.0.0.1",
            username: "capsule",
            credentialReferenceID: UUID(),
            environment: .development
        )
        capability = RemoteDockerCapabilityVersion(
            dockerCLI: try .parse("24.0.9"),
            engine: try .parse("24.0.9"),
            apiVersion: "1.43",
            compose: try .parse("2.24.7"),
            capabilities: Set(RemoteDockerCapability.allCases)
        )
        container = RemoteDockerContainer(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "container1",
            name: "web-1",
            image: "capsule:latest",
            command: "sleep",
            createdAt: "now",
            status: "Up",
            state: "running",
            ports: "",
            composeProject: "demo",
            composeService: "web",
            composeWorkingDirectory: "/srv/demo",
            composeConfigFiles: ["/srv/demo/compose.yaml"]
        )
        image = RemoteDockerImage(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "sha256:image",
            repository: "capsule",
            tag: "latest",
            digest: "<none>",
            createdAt: "now",
            size: "10MB"
        )
        unusedImage = RemoteDockerImage(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: "sha256:unused",
            repository: "capsule-unused",
            tag: "latest",
            digest: "<none>",
            createdAt: "now",
            size: "5MB"
        )
        project = RemoteDockerComposeProject(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            name: "demo",
            status: "running(1)",
            configFiles: ["/srv/demo/compose.yaml"]
        )
        inspect = RemoteDockerInspect(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            id: container.id,
            name: container.name,
            image: container.image,
            imageID: image.id,
            state: container.state,
            running: true,
            networkMode: "demo_default",
            labels: ["com.docker.compose.project": "demo"],
            mounts: [
                RemoteDockerMount(
                    type: "volume",
                    source: "volume-data",
                    destination: "/data",
                    mode: "rw",
                    readWrite: true
                )
            ]
        )
        config = RemoteDockerComposeConfigSummary(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            projectName: project.name,
            services: ["web"],
            networks: ["default"],
            volumes: ["data"]
        )
        snapshot = RemoteDockerSnapshot(
            hostID: host.id,
            sampledAt: sampledAt,
            capabilityVersion: capability,
            images: [image, unusedImage],
            containers: [container],
            stats: [],
            composeProjects: [project],
            composeServices: [
                RemoteDockerComposeService(
                    hostID: host.id,
                    sampledAt: sampledAt,
                    capabilityVersion: capability,
                    projectName: "demo",
                    name: "web",
                    containerIDs: [container.id]
                )
            ],
            composeContainers: [container],
            composeAvailability: .available(try .parse("2.24.7"))
        )
    }

    func request(
        _ action: RemoteDockerMutationAction
    ) throws -> RemoteDockerMutationRequest {
        try RemoteDockerMutationRequest(
            host: host,
            action: action,
            capabilityVersion: capability,
            baselineSampledAt: sampledAt,
            timeoutSeconds: 30
        )
    }
}
