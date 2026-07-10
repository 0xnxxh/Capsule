import Foundation
import XCTest
@testable import CapsuleCore

final class SSHBenchmarkTests: XCTestCase {
    func testTwentyHostBenchmark() async throws {
        let environment = try BenchmarkEnvironment.load()
        let presentation = try await capturePresentation(environment: environment)
        var candidates: [BenchmarkCandidate] = []

        for concurrency in [1, 2, 4, 8] {
            let fixture = try await BenchmarkFixture(
                environment: environment,
                presentation: presentation,
                concurrency: concurrency
            )
            _ = await measureRound(fixture)

            var roundMilliseconds: [Double] = []
            var hostMilliseconds: [Double] = []
            var successes = 0
            var failures = 0
            var cancellations = 0

            for _ in 0..<10 {
                let result = await measureRound(fixture)
                roundMilliseconds.append(result.roundMilliseconds)
                hostMilliseconds.append(contentsOf: result.hostMilliseconds)
                successes += result.successes
                failures += result.failures
                cancellations += result.cancellations
            }

            let activity = await fixture.service.activity()
            XCTAssertEqual(activity.activeOperations, 0)
            XCTAssertEqual(activity.transportChannels, 0)
            XCTAssertEqual(activity.sessionChannels, 0)
            XCTAssertLessThanOrEqual(activity.peakOperations, concurrency)
            XCTAssertEqual(failures, 0)
            XCTAssertEqual(cancellations, 0)

            candidates.append(
                BenchmarkCandidate(
                    concurrency: concurrency,
                    roundP50Milliseconds: percentile(roundMilliseconds, 0.50),
                    roundP95Milliseconds: percentile(roundMilliseconds, 0.95),
                    hostP50Milliseconds: percentile(hostMilliseconds, 0.50),
                    hostP95Milliseconds: percentile(hostMilliseconds, 0.95),
                    successes: successes,
                    failures: failures,
                    cancellations: cancellations,
                    peakOperations: activity.peakOperations,
                    activeOperationsAfterRun: activity.activeOperations,
                    transportChannelsAfterRun: activity.transportChannels,
                    sessionChannelsAfterRun: activity.sessionChannels
                )
            )
            if concurrency == HostRefreshPolicy.concurrencyLimit {
                XCTAssertLessThanOrEqual(
                    percentile(roundMilliseconds, 0.95),
                    HostRefreshPolicy.benchmarkRoundP95Milliseconds,
                    "Confirmed 20 Host p95 threshold exceeded"
                )
            }
        }

        let report = BenchmarkReport(
            measuredAt: Date(),
            commit: environment.commit,
            macOS: environment.macOS,
            architecture: environment.architecture,
            swiftVersion: environment.swiftVersion,
            xcodeVersion: environment.xcodeVersion,
            containerVersion: environment.containerVersion,
            hostCount: 20,
            authentication: "password",
            fixture: "one controlled OpenSSH container published through 20 local ports",
            timeoutSeconds: 8,
            warmupRounds: 1,
            measuredRounds: 10,
            candidates: candidates
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        print("CAPSULE_BENCHMARK_JSON=\(json.replacingOccurrences(of: "\n", with: ""))")
        for candidate in candidates {
            print(
                "BENCHMARK concurrency=\(candidate.concurrency) "
                    + "round_p50_ms=\(format(candidate.roundP50Milliseconds)) "
                    + "round_p95_ms=\(format(candidate.roundP95Milliseconds)) "
                    + "host_p95_ms=\(format(candidate.hostP95Milliseconds)) "
                    + "peak=\(candidate.peakOperations) leaked=\(candidate.activeOperationsAfterRun)"
            )
        }
    }

    private func measureRound(_ fixture: BenchmarkFixture) async -> RoundResult {
        let roundStart = ContinuousClock.now
        let results = await withTaskGroup(of: (Double, HostRefreshOutcome).self) { group in
            for host in fixture.hosts {
                group.addTask {
                    let startedAt = ContinuousClock.now
                    let outcome = await fixture.coordinator.refresh(
                        hostID: host.id,
                        trigger: .background
                    )
                    return (startedAt.duration(to: .now).capsuleMilliseconds, outcome)
                }
            }
            var values: [(Double, HostRefreshOutcome)] = []
            for await value in group {
                values.append(value)
            }
            return values
        }

        var successes = 0
        var failures = 0
        var cancellations = 0
        for (_, outcome) in results {
            switch outcome {
            case .succeeded: successes += 1
            case .cancelled: cancellations += 1
            default: failures += 1
            }
        }
        return RoundResult(
            roundMilliseconds: roundStart.duration(to: .now).capsuleMilliseconds,
            hostMilliseconds: results.map(\.0),
            successes: successes,
            failures: failures,
            cancellations: cancellations
        )
    }

    private func capturePresentation(
        environment: BenchmarkEnvironment
    ) async throws -> HostKeyPresentation {
        let host = CapsuleCore.Host(
            name: "Benchmark discovery",
            hostname: environment.host,
            port: environment.port,
            username: "capsule",
            credentialReferenceID: UUID()
        )
        do {
            _ = try await SSHProbeService().probe(
                host: host,
                credential: .password(environment.password),
                knownHost: nil,
                timeoutSeconds: 8
            )
            throw CapsuleError.connectionFailed(.knownHost)
        } catch let CapsuleError.trustRequired(presentation) {
            return presentation
        }
    }

    private func percentile(_ values: [Double], _ quantile: Double) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let position = Int(ceil(Double(sorted.count) * quantile)) - 1
        return sorted[max(0, min(position, sorted.count - 1))]
    }

    private func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

private struct BenchmarkFixture: Sendable {
    let coordinator: HostRefreshCoordinator
    let service: SSHProbeService
    let hosts: [CapsuleCore.Host]

    init(
        environment: BenchmarkEnvironment,
        presentation: HostKeyPresentation,
        concurrency: Int
    ) async throws {
        let directory = environment.stateDirectory
            .appendingPathComponent("benchmark-\(concurrency)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let metadataURL = directory.appendingPathComponent("metadata.json")
        let vault = EncryptedCredentialVault(fileURL: directory.appendingPathComponent("credentials.vault"))
        try await vault.create(
            masterPassword: Data("benchmark-master-password".utf8),
            parameters: VaultKDFParameters(operationsLimit: 2, memoryLimit: 67_108_864)
        )
        let entry = try await vault.addCredential(
            displayName: "Benchmark password",
            secret: .password(environment.password)
        )
        let reference = CredentialReference(
            kind: .password,
            vaultEntryID: entry.id,
            displayName: entry.displayName
        )

        let createdHosts = (0..<20).map { index in
            CapsuleCore.Host(
                name: "Benchmark Host \(index + 1)",
                hostname: environment.host,
                port: environment.benchmarkPortStart + index,
                username: "capsule",
                credentialReferenceID: reference.id
            )
        }
        let knownHosts = createdHosts.map { host in
                KnownHostRecord(
                    hostID: host.id,
                    algorithm: presentation.algorithm,
                    openSSHKey: presentation.openSSHKey,
                    fingerprint: presentation.fingerprint
                )
        }
        let document = MetadataDocument(
            hosts: createdHosts,
            credentialReferences: [reference],
            knownHosts: knownHosts
        )
        try JSONEncoder.capsule.encode(document).write(to: metadataURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o600))],
            ofItemAtPath: metadataURL.path
        )
        let store = try MetadataStore(fileURL: metadataURL)

        service = SSHProbeService()
        coordinator = HostRefreshCoordinator(
            store: store,
            vault: vault,
            probe: service,
            concurrencyLimit: concurrency
        )
        hosts = createdHosts
    }
}

private struct RoundResult {
    let roundMilliseconds: Double
    let hostMilliseconds: [Double]
    let successes: Int
    let failures: Int
    let cancellations: Int
}

private struct BenchmarkCandidate: Codable {
    let concurrency: Int
    let roundP50Milliseconds: Double
    let roundP95Milliseconds: Double
    let hostP50Milliseconds: Double
    let hostP95Milliseconds: Double
    let successes: Int
    let failures: Int
    let cancellations: Int
    let peakOperations: Int
    let activeOperationsAfterRun: Int
    let transportChannelsAfterRun: Int
    let sessionChannelsAfterRun: Int
}

private struct BenchmarkReport: Codable {
    let measuredAt: Date
    let commit: String
    let macOS: String
    let architecture: String
    let swiftVersion: String
    let xcodeVersion: String
    let containerVersion: String
    let hostCount: Int
    let authentication: String
    let fixture: String
    let timeoutSeconds: Int
    let warmupRounds: Int
    let measuredRounds: Int
    let candidates: [BenchmarkCandidate]
}

private struct BenchmarkEnvironment: Sendable {
    let host: String
    let port: Int
    let benchmarkPortStart: Int
    let password: Data
    let stateDirectory: URL
    let commit: String
    let macOS: String
    let architecture: String
    let swiftVersion: String
    let xcodeVersion: String
    let containerVersion: String

    static func load() throws -> Self {
        let values = ProcessInfo.processInfo.environment
        guard let host = values["CAPSULE_SSH_HOST"],
              let portValue = values["CAPSULE_SSH_PORT"],
              let port = Int(portValue),
              let benchmarkPortValue = values["CAPSULE_SSH_BENCHMARK_PORT_START"],
              let benchmarkPortStart = Int(benchmarkPortValue),
              let passwordPath = values["CAPSULE_SSH_PASSWORD_PATH"],
              let statePath = values["CAPSULE_INTEGRATION_STATE_DIR"],
              let commit = values["CAPSULE_BENCHMARK_COMMIT"],
              let macOS = values["CAPSULE_BENCHMARK_MACOS"],
              let architecture = values["CAPSULE_BENCHMARK_ARCH"],
              let swiftVersion = values["CAPSULE_BENCHMARK_SWIFT"],
              let xcodeVersion = values["CAPSULE_BENCHMARK_XCODE"],
              let containerVersion = values["CAPSULE_BENCHMARK_CONTAINER"] else {
            throw XCTSkip("Controlled SSH benchmark environment is not active")
        }
        return Self(
            host: host,
            port: port,
            benchmarkPortStart: benchmarkPortStart,
            password: try Data(contentsOf: URL(fileURLWithPath: passwordPath)),
            stateDirectory: URL(fileURLWithPath: statePath, isDirectory: true),
            commit: commit,
            macOS: macOS,
            architecture: architecture,
            swiftVersion: swiftVersion,
            xcodeVersion: xcodeVersion,
            containerVersion: containerVersion
        )
    }
}
