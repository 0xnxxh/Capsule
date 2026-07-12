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
        case .listVolumes:
            return .volumes(try parseVolumes(result.standardOutput, request: request))
        case .inspectVolume(let identity):
            let snapshot = try parseVolumes(result.standardOutput, request: request)
            guard snapshot.issues.isEmpty,
                  let value = snapshot.values.first(where: { $0.id == identity.id }) else {
                throw AppleContainerFailure.parserFailure(.volumeInspect)
            }
            return .volumeDetail(parseVolumeDetail(result.standardOutput, summary: value))
        case .listNetworks:
            return .networks(try parseNetworks(result.standardOutput, request: request))
        case .inspectNetwork(let identity):
            let snapshot = try parseNetworks(result.standardOutput, request: request)
            guard snapshot.issues.isEmpty,
                  let value = snapshot.values.first(where: { $0.id == identity.id }) else {
                throw AppleContainerFailure.parserFailure(.networkInspect)
            }
            return .networkDetail(parseNetworkDetail(result.standardOutput, summary: value))
        case .listRegistries:
            return .registries(try parseRegistries(result.standardOutput, request: request))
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
        case .listVolumes:
            ["volume", "list", "--format", "json"]
        case .inspectVolume(let identity):
            ["volume", "inspect", identity.id.rawValue]
        case .listNetworks:
            ["network", "list", "--format", "json"]
        case .inspectNetwork(let identity):
            ["network", "inspect", identity.id.rawValue]
        case .listRegistries:
            ["registry", "list", "--format", "json"]
        }
    }

    private func parseRegistries(
        _ output: String,
        request: AppleContainerResourceReadRequest
    ) throws -> LocalRuntimeResourceSnapshot<LocalRegistrySummary> {
        try parseList(output, request: request) { object in
            guard let endpointValue = (object["name"] ?? object["id"]) as? String,
                  let accountValue = object["username"] as? String,
                  let createdAt = parseDate(object["creationDate"]),
                  let modifiedAt = parseDate(object["modificationDate"]) else {
                throw ItemFailure(.missingIdentity)
            }
            return LocalRegistrySummary(
                endpoint: try LocalRegistryEndpoint(endpointValue),
                account: try LocalRegistryAccount(accountValue),
                createdAt: createdAt,
                modifiedAt: modifiedAt
            )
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
            volumeNames: mounts.compactMap(parseVolumeName),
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

    private func parseVolumes(
        _ output: String,
        request: AppleContainerResourceReadRequest
    ) throws -> LocalRuntimeResourceSnapshot<LocalVolumeSummary> {
        try parseList(output, request: request, parseItem: parseVolume)
    }

    private func parseVolume(_ object: [String: Any]) throws -> LocalVolumeSummary {
        guard let configuration = object["configuration"] as? [String: Any],
              let rawID = (object["id"] as? String) ?? (configuration["name"] as? String),
              !rawID.isEmpty else {
            throw ItemFailure(.missingIdentity)
        }
        let id: LocalVolumeResourceID
        do {
            id = try LocalVolumeResourceID(rawID)
        } catch {
            throw ItemFailure(.missingIdentity)
        }
        if let name = configuration["name"] as? String, name != rawID {
            throw ItemFailure(.invalidField)
        }
        let labels = configuration["labels"] as? [String: String] ?? [:]
        return LocalVolumeSummary(
            id: id,
            driver: configuration["driver"] as? String ?? "",
            format: configuration["format"] as? String ?? "",
            createdAt: parseDate(configuration["creationDate"] ?? configuration["createdAt"]),
            labels: labels,
            options: configuration["options"] as? [String: String] ?? [:],
            sizeBytes: unsignedNumber(configuration["sizeInBytes"]),
            isAnonymous: labels["com.apple.container.resource.anonymous"] != nil
        )
    }

    private func parseVolumeDetail(
        _ output: String,
        summary: LocalVolumeSummary
    ) -> LocalVolumeDetail {
        let configuration = firstObject(output)?["configuration"] as? [String: Any]
        return LocalVolumeDetail(
            summary: summary,
            source: configuration?["source"] as? String ?? ""
        )
    }

    private func parseNetworks(
        _ output: String,
        request: AppleContainerResourceReadRequest
    ) throws -> LocalRuntimeResourceSnapshot<LocalNetworkSummary> {
        try parseList(output, request: request, parseItem: parseNetwork)
    }

    private func parseNetwork(_ object: [String: Any]) throws -> LocalNetworkSummary {
        guard let configuration = object["configuration"] as? [String: Any],
              let rawID = (object["id"] as? String) ?? (configuration["name"] as? String),
              !rawID.isEmpty else {
            throw ItemFailure(.missingIdentity)
        }
        let id: LocalNetworkResourceID
        do {
            id = try LocalNetworkResourceID(rawID)
        } catch {
            throw ItemFailure(.missingIdentity)
        }
        if let name = configuration["name"] as? String, name != rawID {
            throw ItemFailure(.invalidField)
        }
        let labels = configuration["labels"] as? [String: String] ?? [:]
        return LocalNetworkSummary(
            id: id,
            mode: configuration["mode"] as? String ?? "unknown",
            createdAt: parseDate(configuration["creationDate"]),
            labels: labels,
            plugin: configuration["plugin"] as? String ?? "",
            ipv4Subnet: configuration["ipv4Subnet"] as? String,
            ipv6Subnet: configuration["ipv6Subnet"] as? String,
            isBuiltin: labels["com.apple.container.resource.role"] == "builtin"
        )
    }

    private func parseNetworkDetail(
        _ output: String,
        summary: LocalNetworkSummary
    ) -> LocalNetworkDetail {
        let object = firstObject(output)
        let configuration = object?["configuration"] as? [String: Any]
        let status = object?["status"] as? [String: Any]
        return LocalNetworkDetail(
            summary: summary,
            ipv4Gateway: status?["ipv4Gateway"] as? String,
            options: configuration?["options"] as? [String: String] ?? [:]
        )
    }

    private func parseList<Value: Equatable & Sendable>(
        _ output: String,
        request: AppleContainerResourceReadRequest,
        parseItem: ([String: Any]) throws -> Value
    ) throws -> LocalRuntimeResourceSnapshot<Value> {
        let values = try jsonArray(output, parser: request.operation.parser)
        var parsed: [Value] = []
        var issues: [LocalRuntimeResourceIssue] = []
        for (index, value) in values.enumerated() {
            guard let object = value as? [String: Any] else {
                issues.append(.item(index: index, reason: .invalidField))
                continue
            }
            do {
                parsed.append(try parseItem(object))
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

    private func parseVolumeName(_ mount: [String: Any]) -> LocalVolumeResourceID? {
        guard let type = mount["type"] as? [String: Any],
              let volume = type["volume"] as? [String: Any],
              let name = volume["name"] as? String else {
            return nil
        }
        return try? LocalVolumeResourceID(name)
    }

    private func firstObject(_ output: String) -> [String: Any]? {
        let values = (try? JSONSerialization.jsonObject(with: Data(output.utf8))) as? [Any]
        return values?.compactMap { $0 as? [String: Any] }.first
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

    private func unsignedNumber(_ value: Any?) -> UInt64? {
        guard let number = value as? NSNumber else { return nil }
        let text = number.stringValue
        return UInt64(text)
    }
}

private struct ItemFailure: Error {
    let reason: LocalRuntimeResourceIssueReason

    init(_ reason: LocalRuntimeResourceIssueReason) {
        self.reason = reason
    }
}
