import Foundation

public struct AppleContainerResourceAdapter: Sendable {
    private let outputPolicy: LocalProcessOutputPolicy

    public init(outputPolicy: LocalProcessOutputPolicy = .standard) {
        self.outputPolicy = outputPolicy
    }

    public func render(
        _ request: AppleContainerResourceReadRequest
    ) throws -> LocalProcessRequest {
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
        for request: AppleContainerResourceReadRequest
    ) throws -> AppleContainerResourceReadPayload {
        let expectedArguments = arguments(for: request.operation)
        guard result.requestID == request.id,
              result.executableURL.standardizedFileURL == request.executableURL,
              result.arguments == expectedArguments else {
            throw AppleContainerFailure.invalidRequest
        }
        guard result.terminationReason == .exit, result.terminationStatus == 0 else {
            throw AppleContainerFailure.commandFailed(
                request.operation.parser,
                exitStatus: result.terminationStatus
            )
        }
        switch request.operation {
        case .listContainers:
            return .containers(try parseContainers(result.standardOutput, request: request))
        case .inspectContainer(let identity):
            let snapshot = try parseContainers(result.standardOutput, request: request)
            guard snapshot.issues.isEmpty,
                  let value = snapshot.values.first(where: { $0.id == identity.id }) else {
                throw AppleContainerFailure.parserFailure(.containerInspect)
            }
            return .containerDetail(parseContainerDetail(result.standardOutput, summary: value))
        case .listImages:
            return .images(try parseImages(result.standardOutput, request: request))
        case .inspectImage(let identity):
            let snapshot = try parseImages(result.standardOutput, request: request)
            guard snapshot.issues.isEmpty,
                  let value = snapshot.values.first(where: {
                      $0.reference == identity.reference && $0.digest == identity.digest
                  }) else {
                throw AppleContainerFailure.parserFailure(.imageInspect)
            }
            return .imageDetail(LocalImageDetail(summary: value))
        }
    }

    private func arguments(for operation: AppleContainerResourceReadOperation) -> [String] {
        switch operation {
        case .listContainers:
            ["list", "--all", "--format", "json"]
        case .inspectContainer(let identity):
            ["inspect", identity.id.rawValue]
        case .listImages:
            ["image", "list", "--format", "json", "--verbose"]
        case .inspectImage(let identity):
            ["image", "inspect", identity.reference.rawValue]
        }
    }

    private func parseContainers(
        _ output: String,
        request: AppleContainerResourceReadRequest
    ) throws -> LocalRuntimeResourceSnapshot<LocalContainerSummary> {
        let values = try jsonArray(output, parser: request.operation.parser)
        var parsed: [LocalContainerSummary] = []
        var issues: [LocalRuntimeResourceIssue] = []
        for (index, value) in values.enumerated() {
            guard let object = value as? [String: Any] else {
                issues.append(.item(index: index, reason: .invalidField))
                continue
            }
            do {
                parsed.append(try parseContainer(object))
            } catch let failure as ItemFailure {
                issues.append(.item(index: index, reason: failure.reason))
            } catch {
                issues.append(.item(index: index, reason: .invalidField))
            }
        }
        let provenance = LocalRuntimeResourceProvenance(
            binding: request.binding,
            sampledAt: request.sampledAt
        )
        return issues.isEmpty
            ? .available(parsed, provenance: provenance)
            : .partial(parsed, issues: issues, provenance: provenance)
    }

    private func parseContainer(_ object: [String: Any]) throws -> LocalContainerSummary {
        let configuration = object["configuration"] as? [String: Any]
        guard let rawID = (object["id"] as? String) ?? (configuration?["id"] as? String),
              !rawID.isEmpty else {
            throw ItemFailure(.missingIdentity)
        }
        let id: LocalContainerResourceID
        do {
            id = try LocalContainerResourceID(rawID)
        } catch {
            throw ItemFailure(.missingIdentity)
        }
        if let configuredID = configuration?["id"] as? String, configuredID != rawID {
            throw ItemFailure(.invalidField)
        }
        let image = configuration?["image"] as? [String: Any]
        let imageReference = image?["reference"] as? String ?? ""
        let status = object["status"] as? [String: Any]
        let state = LocalContainerState(rawValue: status?["state"] as? String ?? "unknown")
            ?? .unknown
        let labels = configuration?["labels"] as? [String: String] ?? [:]
        let mounts = configuration?["mounts"] as? [Any] ?? []
        let runtimeNetworks = status?["networks"] as? [Any]
        let configuredNetworks = configuration?["networks"] as? [Any] ?? []
        return LocalContainerSummary(
            id: id,
            imageReference: imageReference,
            state: state,
            createdAt: parseDate(configuration?["creationDate"]),
            labels: labels,
            mountCount: mounts.count,
            networkCount: runtimeNetworks?.count ?? configuredNetworks.count
        )
    }

    private func parseContainerDetail(
        _ output: String,
        summary: LocalContainerSummary
    ) -> LocalContainerDetail {
        let values = (try? JSONSerialization.jsonObject(with: Data(output.utf8))) as? [Any]
        let object = values?.compactMap { $0 as? [String: Any] }.first
        let configuration = object?["configuration"] as? [String: Any]
        let mounts = configuration?["mounts"] as? [[String: Any]] ?? []
        let networks = configuration?["networks"] as? [[String: Any]] ?? []
        return LocalContainerDetail(
            summary: summary,
            mountSources: mounts.compactMap { $0["source"] as? String },
            networkNames: networks.compactMap {
                ($0["network"] as? String) ?? ($0["name"] as? String)
            },
            readOnly: configuration?["readOnly"] as? Bool ?? false,
            runtimeHandler: configuration?["runtimeHandler"] as? String
        )
    }

    private func parseImages(
        _ output: String,
        request: AppleContainerResourceReadRequest
    ) throws -> LocalRuntimeResourceSnapshot<LocalImageSummary> {
        let values = try jsonArray(output, parser: request.operation.parser)
        var parsed: [LocalImageSummary] = []
        var issues: [LocalRuntimeResourceIssue] = []
        for (index, value) in values.enumerated() {
            guard let object = value as? [String: Any] else {
                issues.append(.item(index: index, reason: .invalidField))
                continue
            }
            do {
                parsed.append(try parseImage(object))
            } catch let failure as ItemFailure {
                issues.append(.item(index: index, reason: failure.reason))
            } catch {
                issues.append(.item(index: index, reason: .invalidField))
            }
        }
        let provenance = LocalRuntimeResourceProvenance(
            binding: request.binding,
            sampledAt: request.sampledAt
        )
        return issues.isEmpty
            ? .available(parsed, provenance: provenance)
            : .partial(parsed, issues: issues, provenance: provenance)
    }

    private func parseImage(_ object: [String: Any]) throws -> LocalImageSummary {
        guard let configuration = object["configuration"] as? [String: Any],
              let rawReference = configuration["name"] as? String,
              !rawReference.isEmpty else {
            throw ItemFailure(.missingIdentity)
        }
        let reference: LocalImageReference
        do {
            reference = try LocalImageReference(rawReference)
        } catch {
            throw ItemFailure(.missingIdentity)
        }
        guard let descriptor = configuration["descriptor"] as? [String: Any],
              let digest = descriptor["digest"] as? String,
              !digest.isEmpty else {
            throw ItemFailure(.missingDigest)
        }
        let variants = (object["variants"] as? [[String: Any]] ?? []).compactMap {
            parseVariant($0)
        }
        return LocalImageSummary(
            reference: reference,
            digest: digest,
            createdAt: parseDate(configuration["creationDate"]),
            variants: variants
        )
    }

    private func parseVariant(_ object: [String: Any]) -> LocalImageVariant? {
        guard let platform = object["platform"] as? [String: Any],
              let operatingSystem = platform["os"] as? String,
              let architecture = platform["architecture"] as? String,
              let digest = object["digest"] as? String,
              let size = number(object["size"]) else {
            return nil
        }
        return LocalImageVariant(
            operatingSystem: operatingSystem,
            architecture: architecture,
            variant: platform["variant"] as? String,
            digest: digest,
            sizeBytes: size
        )
    }

    private func jsonArray(
        _ output: String,
        parser: AppleContainerParser
    ) throws -> [Any] {
        do {
            guard let array = try JSONSerialization.jsonObject(
                with: Data(output.utf8)
            ) as? [Any] else {
                throw AppleContainerFailure.parserFailure(parser)
            }
            return array
        } catch let failure as AppleContainerFailure {
            throw failure
        } catch {
            throw AppleContainerFailure.parserFailure(parser)
        }
    }

    private func parseDate(_ value: Any?) -> Date? {
        if let seconds = number(value) {
            return Date(timeIntervalSince1970: Double(seconds))
        }
        guard let text = value as? String else { return nil }
        return ISO8601DateFormatter().date(from: text)
    }

    private func number(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let value = value as? Int64 { return value }
        if let value = value as? Int { return Int64(value) }
        return nil
    }
}

private struct ItemFailure: Error {
    let reason: LocalRuntimeResourceIssueReason

    init(_ reason: LocalRuntimeResourceIssueReason) {
        self.reason = reason
    }
}
