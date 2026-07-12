import Foundation
import XCTest
@testable import CapsuleCore

final class AppleContainerObservationTests: XCTestCase {
    private let binaryURL = URL(fileURLWithPath: "/tmp/capsule-g6/container")

    func testLogsAndStatsRenderExactOfficialArgv() throws {
        let binding = try makeBinding()
        let identity = try makeIdentity(binding: binding)
        let adapter = AppleContainerObservationAdapter()
        let logs = try AppleContainerObservationRequest(
            executableURL: binaryURL,
            binding: binding,
            operation: .logs(identity, boot: true, follow: true, tail: 25),
            timeoutSeconds: 30
        )
        let stats = try AppleContainerObservationRequest(
            executableURL: binaryURL,
            binding: binding,
            operation: .stats([identity]),
            timeoutSeconds: 30
        )

        XCTAssertEqual(
            try adapter.renderLogs(logs).arguments,
            ["logs", "--boot", "--follow", "-n", "25", "capsule-g6-one"]
        )
        XCTAssertEqual(
            try adapter.renderStats(stats).arguments,
            ["stats", "capsule-g6-one", "--format", "json", "--no-stream"]
        )
        XCTAssertEqual(try adapter.renderLogs(logs).environment, .empty)
    }

    func testStatsParserPreservesPartialTruthAndProvenance() throws {
        let binding = try makeBinding()
        let identity = try makeIdentity(binding: binding)
        let request = try AppleContainerObservationRequest(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000621")!,
            executableURL: binaryURL,
            binding: binding,
            operation: .stats([identity]),
            sampledAt: Date(timeIntervalSince1970: 200),
            timeoutSeconds: 30
        )
        let result = LocalProcessResult(
            requestID: request.id,
            executableURL: binaryURL,
            arguments: ["stats", "capsule-g6-one", "--format", "json", "--no-stream"],
            standardOutput: #"[{"id":"capsule-g6-one","memoryUsageBytes":12,"memoryLimitBytes":24,"cpuUsageUsec":3,"networkRxBytes":4,"networkTxBytes":5,"blockReadBytes":6,"blockWriteBytes":7,"numProcesses":8,"future":true},{"id":""}]"#,
            standardError: "",
            terminationReason: .exit,
            terminationStatus: 0,
            durationMilliseconds: 2
        )

        let snapshot = try AppleContainerObservationAdapter().parseStats(
            result,
            for: request
        )

        XCTAssertEqual(snapshot.availability, .partial)
        XCTAssertEqual(snapshot.values.count, 1)
        XCTAssertEqual(snapshot.values.first?.id, identity.id)
        XCTAssertEqual(snapshot.values.first?.memoryUsageBytes, 12)
        XCTAssertEqual(snapshot.values.first?.numProcesses, 8)
        XCTAssertEqual(snapshot.issues, [.item(index: 1, reason: .missingIdentity)])
        XCTAssertEqual(snapshot.provenance?.binding, binding)
        XCTAssertEqual(snapshot.provenance?.sampledAt, request.sampledAt)
    }

    func testObservationRejectsUnboundedTailAndStoppedService() throws {
        let binding = try makeBinding()
        let identity = try makeIdentity(binding: binding)
        XCTAssertThrowsError(
            try AppleContainerObservationRequest(
                executableURL: binaryURL,
                binding: binding,
                operation: .logs(identity, boot: false, follow: false, tail: 0),
                timeoutSeconds: 30
            )
        ) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .invalidRequest)
        }

        let stopped = try makeBinding(service: .stopped)
        let stoppedIdentity = try makeIdentity(binding: stopped)
        XCTAssertThrowsError(
            try AppleContainerObservationRequest(
                executableURL: binaryURL,
                binding: stopped,
                operation: .stats([stoppedIdentity]),
                timeoutSeconds: 30
            )
        ) { error in
            XCTAssertEqual(error as? AppleContainerFailure, .serviceUnavailable)
        }
    }

    func testLogsFollowSessionCancellationIsVisibleAndLeakFree() async throws {
        let runner = LocalStreamingProcessRunner()
        let binding = try makeBinding(executableURL: URL(fileURLWithPath: "/usr/bin/yes"))
        let identity = try makeIdentity(binding: binding)
        let request = try AppleContainerObservationRequest(
            executableURL: binding.binary.executableURL,
            binding: binding,
            operation: .logs(identity, boot: false, follow: true, tail: nil),
            timeoutSeconds: 5
        )
        let policy = try LocalStreamingProcessPolicy(
            chunkBytes: 64,
            maximumBufferedEvents: 1,
            maximumStandardOutputBytes: 1_024 * 1_024,
            maximumStandardErrorBytes: 1_024,
            maximumCombinedOutputBytes: 1_025 * 1_024
        )
        let service = AppleContainerObservationService(streamingRunner: runner)

        let session = try await service.logs(request, policy: policy)
        try await Task.sleep(for: .milliseconds(50))
        let firstEvent = await session.nextEvent()
        XCTAssertNotNil(firstEvent)
        await session.cancel()
        while await session.nextEvent() != nil {}
        let result = await session.result()
        let activity = await runner.activity()

        XCTAssertEqual(result.failure, .cancelled)
        XCTAssertEqual(result.arguments, ["logs", "--follow", "capsule-g6-one"])
        XCTAssertEqual(activity.activeOperations, 0)
        XCTAssertEqual(activity.cleanupCompletions, 1)
    }

    private func makeIdentity(
        binding: AppleContainerRuntimeBinding
    ) throws -> LocalContainerIdentity {
        try LocalContainerIdentity(
            binding: binding,
            sampledAt: Date(timeIntervalSince1970: 100),
            id: LocalContainerResourceID("capsule-g6-one")
        )
    }

    private func makeBinding(
        service: AppleContainerServiceStateValue = .running,
        executableURL: URL? = nil
    ) throws -> AppleContainerRuntimeBinding {
        AppleContainerRuntimeBinding(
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
                executableURL: executableURL ?? binaryURL,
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
}
