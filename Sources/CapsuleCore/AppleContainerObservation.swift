import Foundation

public struct LocalContainerStats: Equatable, Sendable {
    public let id: LocalContainerResourceID
    public let memoryUsageBytes: UInt64?
    public let memoryLimitBytes: UInt64?
    public let cpuUsageMicroseconds: UInt64?
    public let networkReceiveBytes: UInt64?
    public let networkTransmitBytes: UInt64?
    public let blockReadBytes: UInt64?
    public let blockWriteBytes: UInt64?
    public let processCount: UInt64?

    public init(
        id: LocalContainerResourceID,
        memoryUsageBytes: UInt64?,
        memoryLimitBytes: UInt64?,
        cpuUsageMicroseconds: UInt64?,
        networkReceiveBytes: UInt64?,
        networkTransmitBytes: UInt64?,
        blockReadBytes: UInt64?,
        blockWriteBytes: UInt64?,
        processCount: UInt64?
    ) {
        self.id = id
        self.memoryUsageBytes = memoryUsageBytes
        self.memoryLimitBytes = memoryLimitBytes
        self.cpuUsageMicroseconds = cpuUsageMicroseconds
        self.networkReceiveBytes = networkReceiveBytes
        self.networkTransmitBytes = networkTransmitBytes
        self.blockReadBytes = blockReadBytes
        self.blockWriteBytes = blockWriteBytes
        self.processCount = processCount
    }

    public var numProcesses: UInt64? { processCount }
}

public enum AppleContainerObservationOperation: Equatable, Sendable {
    case logs(
        LocalContainerIdentity,
        boot: Bool,
        follow: Bool,
        tail: Int?
    )
    case stats([LocalContainerIdentity])

    var capability: AppleContainerOperationCapability {
        switch self {
        case .logs: .containerLogs
        case .stats: .containerStats
        }
    }
}

public struct AppleContainerObservationRequest: Equatable, Sendable {
    public let id: UUID
    public let executableURL: URL
    public let binding: AppleContainerRuntimeBinding
    public let operation: AppleContainerObservationOperation
    public let environment: LocalProcessEnvironment
    public let sampledAt: Date
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        executableURL: URL,
        binding: AppleContainerRuntimeBinding,
        operation: AppleContainerObservationOperation,
        environment: LocalProcessEnvironment = .empty,
        sampledAt: Date = Date(),
        timeoutSeconds: Double
    ) throws {
        let normalized = executableURL.standardizedFileURL
        guard normalized == binding.binary.executableURL.standardizedFileURL,
              binding.surface.supports(operation.capability),
              binding.service.state == .running,
              sampledAt.timeIntervalSince1970 >= 0,
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            if binding.service.state != .running {
                throw AppleContainerFailure.serviceUnavailable
            }
            throw AppleContainerFailure.invalidRequest
        }
        try Self.validate(operation, binding: binding)
        self.id = id
        self.executableURL = normalized
        self.binding = binding
        self.operation = operation
        self.environment = environment
        self.sampledAt = sampledAt
        self.timeoutSeconds = timeoutSeconds
    }

    private static func validate(
        _ operation: AppleContainerObservationOperation,
        binding: AppleContainerRuntimeBinding
    ) throws {
        let identities: [LocalContainerIdentity]
        switch operation {
        case .logs(let identity, _, _, let tail):
            guard tail == nil || (1...100_000).contains(tail!) else {
                throw AppleContainerFailure.invalidRequest
            }
            identities = [identity]
        case .stats(let values):
            guard values.count <= 256,
                  Set(values.map(\.id)).count == values.count else {
                throw AppleContainerFailure.invalidRequest
            }
            identities = values
        }
        guard identities.allSatisfy({ $0.binding == binding }) else {
            throw AppleContainerFailure.invalidRequest
        }
    }
}

public struct AppleContainerObservationAdapter: Sendable {
    public init() {}

    public func renderLogs(
        _ request: AppleContainerObservationRequest,
        policy: LocalStreamingProcessPolicy = .standard
    ) throws -> LocalStreamingProcessRequest {
        guard case .logs = request.operation else {
            throw AppleContainerFailure.invalidRequest
        }
        return LocalStreamingProcessRequest(
            base: try processRequest(request),
            policy: policy
        )
    }

    public func renderStats(
        _ request: AppleContainerObservationRequest
    ) throws -> LocalProcessRequest {
        guard case .stats = request.operation else {
            throw AppleContainerFailure.invalidRequest
        }
        return try processRequest(request)
    }

    public func parseStats(
        _ result: LocalProcessResult,
        for request: AppleContainerObservationRequest
    ) throws -> LocalRuntimeResourceSnapshot<LocalContainerStats> {
        guard case .stats = request.operation,
              result.requestID == request.id,
              result.executableURL.standardizedFileURL == request.executableURL,
              result.arguments == arguments(for: request.operation) else {
            throw AppleContainerFailure.invalidRequest
        }
        guard result.terminationReason == .exit,
              result.terminationStatus == 0 else {
            throw AppleContainerFailure.commandFailed(
                .containerStats,
                exitStatus: result.terminationStatus
            )
        }
        let objects: [[String: Any]]
        do {
            guard let values = try JSONSerialization.jsonObject(
                with: Data(result.standardOutput.utf8)
            ) as? [[String: Any]] else {
                throw AppleContainerFailure.parserFailure(.containerStats)
            }
            objects = values
        } catch let failure as AppleContainerFailure {
            throw failure
        } catch {
            throw AppleContainerFailure.parserFailure(.containerStats)
        }
        var values: [LocalContainerStats] = []
        var issues: [LocalRuntimeResourceIssue] = []
        for (index, object) in objects.enumerated() {
            do {
                values.append(try parseStats(object))
            } catch {
                issues.append(.item(index: index, reason: .missingIdentity))
            }
        }
        let provenance = LocalRuntimeResourceProvenance(
            binding: request.binding,
            sampledAt: request.sampledAt
        )
        return issues.isEmpty
            ? .available(values, provenance: provenance)
            : .partial(values, issues: issues, provenance: provenance)
    }

    private func processRequest(
        _ request: AppleContainerObservationRequest
    ) throws -> LocalProcessRequest {
        try LocalProcessRequest(
            id: request.id,
            executableURL: request.executableURL,
            arguments: arguments(for: request.operation),
            environment: request.environment,
            timeoutSeconds: request.timeoutSeconds
        )
    }

    private func arguments(
        for operation: AppleContainerObservationOperation
    ) -> [String] {
        switch operation {
        case .logs(let identity, let boot, let follow, let tail):
            var values = ["logs"]
            if boot { values.append("--boot") }
            if follow { values.append("--follow") }
            if let tail { values.append(contentsOf: ["-n", String(tail)]) }
            values.append(identity.id.rawValue)
            return values
        case .stats(let identities):
            return ["stats"] + identities.map(\.id.rawValue)
                + ["--format", "json", "--no-stream"]
        }
    }

    private func parseStats(_ object: [String: Any]) throws -> LocalContainerStats {
        guard let rawID = object["id"] as? String, !rawID.isEmpty else {
            throw AppleContainerFailure.parserFailure(.containerStats)
        }
        return LocalContainerStats(
            id: try LocalContainerResourceID(rawID),
            memoryUsageBytes: number(object["memoryUsageBytes"]),
            memoryLimitBytes: number(object["memoryLimitBytes"]),
            cpuUsageMicroseconds: number(object["cpuUsageUsec"]),
            networkReceiveBytes: number(object["networkRxBytes"]),
            networkTransmitBytes: number(object["networkTxBytes"]),
            blockReadBytes: number(object["blockReadBytes"]),
            blockWriteBytes: number(object["blockWriteBytes"]),
            processCount: number(object["numProcesses"])
        )
    }

    private func number(_ value: Any?) -> UInt64? {
        guard let number = value as? NSNumber else { return nil }
        return number.uint64Value
    }
}

public actor AppleContainerObservationService {
    private let adapter: AppleContainerObservationAdapter
    private let runner: any LocalProcessRunning
    private let streamingRunner: any LocalStreamingProcessRunning

    public init(
        adapter: AppleContainerObservationAdapter = AppleContainerObservationAdapter(),
        runner: any LocalProcessRunning = LocalProcessRunner(),
        streamingRunner: any LocalStreamingProcessRunning = LocalStreamingProcessRunner()
    ) {
        self.adapter = adapter
        self.runner = runner
        self.streamingRunner = streamingRunner
    }

    public func stats(
        _ request: AppleContainerObservationRequest
    ) async throws -> LocalRuntimeResourceSnapshot<LocalContainerStats> {
        do {
            let result = try await runner.execute(adapter.renderStats(request))
            return try adapter.parseStats(result, for: request)
        } catch let failure as AppleContainerFailure {
            throw failure
        } catch let failure as LocalProcessFailure {
            throw AppleContainerFailure.localProcess(failure)
        }
    }

    public func logs(
        _ request: AppleContainerObservationRequest,
        policy: LocalStreamingProcessPolicy = .standard
    ) async throws -> LocalStreamingProcessSession {
        do {
            return try await streamingRunner.start(
                adapter.renderLogs(request, policy: policy)
            )
        } catch let failure as AppleContainerFailure {
            throw failure
        } catch let failure as LocalProcessFailure {
            throw AppleContainerFailure.localProcess(failure)
        }
    }

    public func cancelAll() async {
        await runner.cancelAll()
        await streamingRunner.cancelAll()
    }
}
