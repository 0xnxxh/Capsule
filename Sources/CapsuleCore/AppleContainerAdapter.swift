import Foundation

public struct AppleContainerAdapter: Sendable {
    private let outputPolicy: LocalProcessOutputPolicy

    public init(outputPolicy: LocalProcessOutputPolicy = .standard) {
        self.outputPolicy = outputPolicy
    }

    public func render(_ request: AppleContainerReadRequest) throws -> LocalProcessRequest {
        try LocalProcessRequest(
            id: request.id,
            executableURL: request.executableURL,
            arguments: arguments(for: request.operation),
            environment: request.environment,
            timeoutSeconds: request.timeoutSeconds,
            outputPolicy: outputPolicy
        )
    }

    public func parse(
        _ result: LocalProcessResult,
        for request: AppleContainerReadRequest
    ) throws -> AppleContainerReadPayload {
        guard result.requestID == request.id else {
            throw AppleContainerFailure.invalidRequest
        }
        try validateTermination(result, operation: request.operation)
        if case .systemStatus = request.operation {
            return .service(try parseStatusResult(result))
        }
        try requireZeroExit(result, operation: request.operation)
        switch request.operation {
        case .systemVersion:
            return .version(try parseVersion(result.standardOutput))
        case .systemStatus:
            throw AppleContainerFailure.invalidRequest
        case .capability(let capability):
            return .capability(
                capability,
                available: capabilityAvailable(capability, help: result.standardOutput)
            )
        case .listRunningContainers:
            return .containerCount(try parseArrayCount(result.standardOutput))
        }
    }

    private func validateTermination(
        _ result: LocalProcessResult,
        operation: AppleContainerReadOperation
    ) throws {
        guard result.terminationReason == .exit else {
            throw AppleContainerFailure.commandFailed(
                operation.parser,
                exitStatus: result.terminationStatus
            )
        }
    }

    private func requireZeroExit(
        _ result: LocalProcessResult,
        operation: AppleContainerReadOperation
    ) throws {
        guard result.terminationStatus == 0 else {
            throw AppleContainerFailure.commandFailed(
                operation.parser,
                exitStatus: result.terminationStatus
            )
        }
    }

    private func parseStatusResult(
        _ result: LocalProcessResult
    ) throws -> AppleContainerServiceInfo {
        do {
            let service = try parseService(result.standardOutput)
            guard result.terminationStatus == 0 || service.state != .unknown else {
                throw AppleContainerFailure.commandFailed(
                    .systemStatus,
                    exitStatus: result.terminationStatus
                )
            }
            return service
        } catch {
            guard result.terminationStatus == 0 else {
                throw AppleContainerFailure.commandFailed(
                    .systemStatus,
                    exitStatus: result.terminationStatus
                )
            }
            throw error
        }
    }

    private func arguments(for operation: AppleContainerReadOperation) -> [String] {
        switch operation {
        case .systemVersion:
            ["system", "version", "--format", "json"]
        case .systemStatus:
            ["system", "status", "--format", "json"]
        case .listRunningContainers:
            ["list", "--format", "json"]
        case .capability(.containerListJSON):
            ["list", "--help"]
        case .capability(.systemVersionJSON):
            ["system", "version", "--help"]
        case .capability(.systemStatusJSON):
            ["system", "status", "--help"]
        case .capability(.volumeListJSON):
            ["volume", "list", "--help"]
        case .capability(.volumeInspect):
            ["volume", "inspect", "--help"]
        case .capability(.networkListJSON):
            ["network", "list", "--help"]
        case .capability(.networkInspect):
            ["network", "inspect", "--help"]
        case .capability(.registryListJSON):
            ["registry", "list", "--help"]
        case .capability(.registryLoginPasswordStdin):
            ["registry", "login", "--help"]
        case .capability(.registryLogout):
            ["registry", "logout", "--help"]
        }
    }

    private func capabilityAvailable(
        _ capability: AppleContainerCapability,
        help: String
    ) -> Bool {
        switch capability {
        case .systemVersionJSON, .systemStatusJSON, .containerListJSON,
             .volumeListJSON, .networkListJSON, .registryListJSON:
            help.contains("--format") && help.contains("json")
        case .volumeInspect:
            help.contains("container volume inspect")
        case .networkInspect:
            help.contains("container network inspect")
        case .registryLoginPasswordStdin:
            help.contains("--password-stdin") && help.contains("--username")
        case .registryLogout:
            help.contains("container registry logout")
        }
    }

    private func parseVersion(_ output: String) throws -> AppleContainerVersionInfo {
        struct Component: Decodable {
            let appName: String
            let buildType: String
            let commit: String
            let version: String
        }
        do {
            let components = try JSONDecoder().decode(
                [Component].self,
                from: Data(output.utf8)
            )
            guard let cli = components.first(where: { $0.appName == "container" }) else {
                throw AppleContainerFailure.parserFailure(.systemVersion)
            }
            let version = try AppleContainerVersion.parse(cli.version)
            guard version >= AppleContainerVersion(major: 1, minor: 0, patch: 0) else {
                throw AppleContainerFailure.unsupportedVersion
            }
            return AppleContainerVersionInfo(
                version: version,
                buildType: cli.buildType,
                commit: cli.commit
            )
        } catch let failure as AppleContainerFailure {
            throw failure
        } catch {
            throw AppleContainerFailure.parserFailure(.systemVersion)
        }
    }

    private func parseService(_ output: String) throws -> AppleContainerServiceInfo {
        struct Status: Decodable {
            let apiServerBuild: String
            let apiServerCommit: String
            let apiServerVersion: String
            let appRoot: String
            let installRoot: String
            let logRoot: String?
            let status: String
        }
        do {
            let status = try JSONDecoder().decode(Status.self, from: Data(output.utf8))
            let state: AppleContainerServiceStateValue = switch status.status {
            case "running": .running
            case "unregistered": .unregistered
            case "stopped": .stopped
            default: .unknown
            }
            return AppleContainerServiceInfo(
                state: state,
                apiServerVersion: status.apiServerVersion.nilIfEmpty,
                buildType: status.apiServerBuild.nilIfEmpty,
                commit: status.apiServerCommit.nilIfEmpty,
                appRoot: status.appRoot.fileURL,
                installRoot: status.installRoot.fileURL,
                logRoot: status.logRoot?.fileURL
            )
        } catch {
            throw AppleContainerFailure.parserFailure(.systemStatus)
        }
    }

    private func parseArrayCount(_ output: String) throws -> Int {
        do {
            guard let values = try JSONSerialization.jsonObject(
                with: Data(output.utf8)
            ) as? [Any] else {
                throw AppleContainerFailure.parserFailure(.containerList)
            }
            return values.count
        } catch let failure as AppleContainerFailure {
            throw failure
        } catch {
            throw AppleContainerFailure.parserFailure(.containerList)
        }
    }
}

private extension String {
    var fileURL: URL? {
        guard !isEmpty, hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: self)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
