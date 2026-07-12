import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerResourceCoordinatorTests: XCTestCase {
    func testStoppedServiceReturnsUnavailableWithoutDispatch() async throws {
        let reader = ResourceReaderStub()
        let binding = try makeBinding(service: .unregistered)
        let coordinator = AppleContainerResourceCoordinator(reader: reader)

        let inventory = await coordinator.refresh(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 10
        )

        XCTAssertEqual(inventory.containers.availability, .unavailable(.serviceNotRunning))
        XCTAssertEqual(inventory.images.availability, .unavailable(.serviceNotRunning))
        XCTAssertEqual(inventory.volumes.availability, .unavailable(.serviceNotRunning))
        XCTAssertEqual(inventory.networks.availability, .unavailable(.serviceNotRunning))
        let stoppedOperations = await reader.operations()
        XCTAssertEqual(stoppedOperations, [])
    }

    func testStoppedServiceRetainsPriorLastKnownWithoutDispatch() async throws {
        let reader = ResourceReaderStub()
        let running = try makeBinding()
        await reader.setContainers([container(binding: running, sampledAt: 100)])
        await reader.setImages([image(binding: running, sampledAt: 100)])
        let coordinator = AppleContainerResourceCoordinator(reader: reader)
        let first = await coordinator.refresh(
            binding: running,
            sampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 10
        )
        let beforeStopOperations = await reader.operations().count
        let stopped = try makeBinding(service: .stopped)

        let second = await coordinator.refresh(
            binding: stopped,
            sampledAt: Date(timeIntervalSince1970: 200),
            timeoutSeconds: 10
        )

        XCTAssertEqual(second.containers.availability, .lastKnown(.serviceNotRunning))
        XCTAssertEqual(second.containers.lastKnownValues, first.containers.values)
        XCTAssertEqual(second.images.availability, .lastKnown(.serviceNotRunning))
        XCTAssertEqual(second.images.lastKnownValues, first.images.values)
        let afterStopOperations = await reader.operations().count
        XCTAssertEqual(afterStopOperations, beforeStopOperations)
    }

    func testRefreshKeepsDomainsIndependentAndRetainsImageLastKnown() async throws {
        let reader = ResourceReaderStub()
        let binding = try makeBinding()
        await reader.setContainers([container(binding: binding, sampledAt: 100)])
        await reader.setImages([image(binding: binding, sampledAt: 100)])
        await reader.setVolumes([volume(sampledAt: 100)])
        await reader.setNetworks([network(sampledAt: 100)])
        let coordinator = AppleContainerResourceCoordinator(reader: reader)

        let first = await coordinator.refresh(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 10
        )
        XCTAssertEqual(first.containers.values.count, 1)
        XCTAssertEqual(first.images.values.count, 1)
        XCTAssertEqual(first.volumes.values.count, 1)
        XCTAssertEqual(first.networks.values.count, 1)

        await reader.setContainers([container(binding: binding, sampledAt: 200)])
        await reader.setFailure(.parserFailure(.imageList), for: .listImages)
        await reader.setFailure(.parserFailure(.volumeList), for: .listVolumes)
        let second = await coordinator.refresh(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 200),
            timeoutSeconds: 10
        )

        XCTAssertEqual(second.containers.availability, .available)
        XCTAssertEqual(second.containers.provenance?.sampledAt, Date(timeIntervalSince1970: 200))
        XCTAssertEqual(second.images.availability, .lastKnown(.parserFailure))
        XCTAssertEqual(second.images.lastKnownValues, first.images.values)
        XCTAssertEqual(second.images.lastSuccessfulSampledAt, Date(timeIntervalSince1970: 100))
        XCTAssertEqual(second.volumes.availability, .lastKnown(.parserFailure))
        XCTAssertEqual(second.volumes.lastKnownValues, first.volumes.values)
        XCTAssertEqual(second.networks.availability, .available)
        XCTAssertEqual(second.networks.provenance?.sampledAt, Date(timeIntervalSince1970: 200))
    }

    func testCancellationPreservesPreviousInventory() async throws {
        let reader = ResourceReaderStub()
        let binding = try makeBinding()
        await reader.setContainers([container(binding: binding, sampledAt: 100)])
        await reader.setImages([image(binding: binding, sampledAt: 100)])
        let coordinator = AppleContainerResourceCoordinator(reader: reader)
        let first = await coordinator.refresh(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 10
        )

        await reader.setFailure(.localProcess(.cancelled), for: .listContainers)
        let cancelled = await coordinator.refresh(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 200),
            timeoutSeconds: 10
        )

        XCTAssertEqual(cancelled, first)
        let retained = await coordinator.inventory()
        XCTAssertEqual(retained, first)
    }

    func testInspectRejectsStaleIdentityBeforeDispatch() async throws {
        let reader = ResourceReaderStub()
        let binding = try makeBinding()
        await reader.setContainers([container(binding: binding, sampledAt: 100)])
        await reader.setImages([])
        let coordinator = AppleContainerResourceCoordinator(reader: reader)
        _ = await coordinator.refresh(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 10
        )
        let stale = try LocalContainerIdentity(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 99),
            id: LocalContainerResourceID("capsule-g6-one")
        )

        do {
            _ = try await coordinator.inspectContainer(
                stale,
                sampledAt: Date(timeIntervalSince1970: 101),
                timeoutSeconds: 10
            )
            XCTFail("Expected stale request failure")
        } catch {
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }
        let operations = await reader.operations()
        let inspectOperations = operations.filter {
            if case .inspectContainer = $0 { return true }
            return false
        }
        XCTAssertEqual(inspectOperations, [])
    }

    func testVolumeAndNetworkInspectRequireCurrentIdentity() async throws {
        let reader = ResourceReaderStub()
        let binding = try makeBinding()
        await reader.setContainers([])
        await reader.setImages([])
        await reader.setVolumes([volume(sampledAt: 100)])
        await reader.setNetworks([network(sampledAt: 100)])
        let coordinator = AppleContainerResourceCoordinator(reader: reader)
        let inventory = await coordinator.refresh(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            timeoutSeconds: 10
        )
        let volumeIdentity = try LocalVolumeIdentity(
            binding: binding,
            sampledAt: inventory.volumes.provenance!.sampledAt,
            id: inventory.volumes.values[0].id
        )
        let networkIdentity = try LocalNetworkIdentity(
            binding: binding,
            sampledAt: inventory.networks.provenance!.sampledAt,
            id: inventory.networks.values[0].id
        )

        let volumeDetail = try await coordinator.inspectVolume(
            volumeIdentity,
            sampledAt: Date(timeIntervalSince1970: 101),
            timeoutSeconds: 10
        )
        let networkDetail = try await coordinator.inspectNetwork(
            networkIdentity,
            sampledAt: Date(timeIntervalSince1970: 101),
            timeoutSeconds: 10
        )
        XCTAssertEqual(volumeDetail.summary.id, volumeIdentity.id)
        XCTAssertEqual(networkDetail.summary.id, networkIdentity.id)

        let stale = try LocalVolumeIdentity(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 99),
            id: volumeIdentity.id
        )
        do {
            _ = try await coordinator.inspectVolume(stale, timeoutSeconds: 10)
            XCTFail("Expected stale volume identity rejection")
        } catch {
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }
    }

    private func makeBinding(
        service: AppleContainerServiceStateValue = .running
    ) throws -> AppleContainerRuntimeBinding {
        let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")
        return AppleContainerRuntimeBinding(
            host: AppleContainerHostPlatform(
                operatingSystemVersion: OperatingSystemVersion(
                    majorVersion: 27,
                    minorVersion: 0,
                    patchVersion: 0
                ),
                buildVersion: "fixture",
                architecture: "arm64"
            ),
            binary: AppleContainerBinaryIdentity(
                executableURL: binaryURL,
                fileSystemIdentifier: "1:2",
                sizeBytes: 100,
                modificationDate: Date(timeIntervalSince1970: 10)
            ),
            surface: try AppleContainerCLISurface.proven(
                version: AppleContainerVersionInfo(
                    version: AppleContainerVersion.parse("1.1.0"),
                    buildType: "release",
                    commit: "5973b9c"
                )
            ),
            service: AppleContainerServiceInfo(
                state: service,
                apiServerVersion: service == .running ? "1.1.0" : nil,
                buildType: service == .running ? "release" : nil,
                commit: service == .running ? "server" : nil
            )
        )
    }

    private func container(
        binding: AppleContainerRuntimeBinding,
        sampledAt: TimeInterval
    ) -> LocalContainerSummary {
        LocalContainerSummary(
            id: try! LocalContainerResourceID("capsule-g6-one"),
            imageReference: "alpine:latest",
            state: .running,
            createdAt: Date(timeIntervalSince1970: sampledAt),
            labels: [:],
            mountCount: 0,
            networkCount: 1
        )
    }

    private func image(
        binding: AppleContainerRuntimeBinding,
        sampledAt: TimeInterval
    ) -> LocalImageSummary {
        LocalImageSummary(
            reference: try! LocalImageReference("capsule-g6/image:one"),
            digest: "sha256:abc",
            createdAt: Date(timeIntervalSince1970: sampledAt),
            variants: []
        )
    }

    private func volume(sampledAt: TimeInterval) -> LocalVolumeSummary {
        LocalVolumeSummary(
            id: try! LocalVolumeResourceID("capsule-g7-volume"),
            driver: "local",
            format: "ext4",
            createdAt: Date(timeIntervalSince1970: sampledAt),
            labels: [:],
            options: [:],
            sizeBytes: 1_024,
            isAnonymous: false
        )
    }

    private func network(sampledAt: TimeInterval) -> LocalNetworkSummary {
        LocalNetworkSummary(
            id: try! LocalNetworkResourceID("capsule-g7-network"),
            mode: "nat",
            createdAt: Date(timeIntervalSince1970: sampledAt),
            labels: [:],
            plugin: "container-network-vmnet",
            ipv4Subnet: "192.168.64.0/24",
            ipv6Subnet: nil,
            isBuiltin: false
        )
    }
}

private actor ResourceReaderStub: AppleContainerResourceReading {
    private var containerValues: [LocalContainerSummary] = []
    private var imageValues: [LocalImageSummary] = []
    private var volumeValues: [LocalVolumeSummary] = []
    private var networkValues: [LocalNetworkSummary] = []
    private var failures: [ResourceOperationKey: AppleContainerFailure] = [:]
    private var recorded: [AppleContainerResourceReadOperation] = []

    func execute(
        _ request: AppleContainerResourceReadRequest
    ) async throws -> AppleContainerResourceReadPayload {
        recorded.append(request.operation)
        let key = ResourceOperationKey(request.operation)
        if let failure = failures[key] { throw failure }
        let provenance = LocalRuntimeResourceProvenance(
            binding: request.binding,
            sampledAt: request.sampledAt
        )
        switch request.operation {
        case .listContainers:
            return .containers(.available(containerValues, provenance: provenance))
        case .listImages:
            return .images(.available(imageValues, provenance: provenance))
        case .inspectContainer(let identity):
            guard let value = containerValues.first(where: { $0.id == identity.id }) else {
                throw AppleContainerFailure.parserFailure(.containerInspect)
            }
            return .containerDetail(
                LocalContainerDetail(
                    summary: value,
                    mountSources: [],
                    networkNames: [],
                    readOnly: false,
                    runtimeHandler: nil
                )
            )
        case .inspectImage(let identity):
            guard let value = imageValues.first(where: {
                $0.reference == identity.reference && $0.digest == identity.digest
            }) else {
                throw AppleContainerFailure.parserFailure(.imageInspect)
            }
            return .imageDetail(LocalImageDetail(summary: value))
        case .listVolumes:
            return .volumes(.available(volumeValues, provenance: provenance))
        case .inspectVolume(let identity):
            guard let value = volumeValues.first(where: { $0.id == identity.id }) else {
                throw AppleContainerFailure.parserFailure(.volumeInspect)
            }
            return .volumeDetail(LocalVolumeDetail(summary: value, source: "/tmp/volume"))
        case .listNetworks:
            return .networks(.available(networkValues, provenance: provenance))
        case .inspectNetwork(let identity):
            guard let value = networkValues.first(where: { $0.id == identity.id }) else {
                throw AppleContainerFailure.parserFailure(.networkInspect)
            }
            return .networkDetail(
                LocalNetworkDetail(summary: value, ipv4Gateway: "192.168.64.1", options: [:])
            )
        case .listRegistries:
            return .registries(.available([], provenance: provenance))
        }
    }

    func cancelAll() async {}

    func setContainers(_ values: [LocalContainerSummary]) { containerValues = values }
    func setImages(_ values: [LocalImageSummary]) { imageValues = values }
    func setVolumes(_ values: [LocalVolumeSummary]) { volumeValues = values }
    func setNetworks(_ values: [LocalNetworkSummary]) { networkValues = values }
    func setFailure(
        _ failure: AppleContainerFailure?,
        for operation: AppleContainerResourceReadOperation
    ) {
        failures[ResourceOperationKey(operation)] = failure
    }
    func operations() -> [AppleContainerResourceReadOperation] { recorded }
}

private enum ResourceOperationKey: Hashable {
    case listContainers
    case inspectContainer
    case listImages
    case inspectImage
    case listVolumes
    case inspectVolume
    case listNetworks
    case inspectNetwork
    case listRegistries

    init(_ operation: AppleContainerResourceReadOperation) {
        switch operation {
        case .listContainers: self = .listContainers
        case .inspectContainer: self = .inspectContainer
        case .listImages: self = .listImages
        case .inspectImage: self = .inspectImage
        case .listVolumes: self = .listVolumes
        case .inspectVolume: self = .inspectVolume
        case .listNetworks: self = .listNetworks
        case .inspectNetwork: self = .inspectNetwork
        case .listRegistries: self = .listRegistries
        }
    }
}
