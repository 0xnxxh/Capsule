import Foundation

extension RemoteDockerAdapter {
    func versionValue(
        _ object: [String: Any],
        parser: RemoteDockerParser
    ) throws -> RemoteDockerSemanticVersion {
        guard let raw = string(object, keys: ["Version"]) else {
            throw RemoteDockerFailure.parserFailure(parser)
        }
        return try RemoteDockerSemanticVersion.parse(raw)
    }

    func jsonObject(
        _ output: String,
        parser: RemoteDockerParser
    ) throws -> [String: Any] {
        guard let data = output.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            throw RemoteDockerFailure.parserFailure(parser)
        }
        return dictionary
    }

    func jsonLines(
        _ output: String,
        parser: RemoteDockerParser
    ) throws -> [[String: Any]] {
        let lines = output.split(whereSeparator: \Character.isNewline)
        return try lines.map { line in
            guard let data = String(line).data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let dictionary = object as? [String: Any] else {
                throw RemoteDockerFailure.parserFailure(parser)
            }
            return dictionary
        }
    }

    func jsonRecords(
        _ output: String,
        parser: RemoteDockerParser
    ) throws -> [[String: Any]] {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.hasPrefix("[") {
            guard let data = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let values = object as? [[String: Any]] else {
                throw RemoteDockerFailure.parserFailure(parser)
            }
            return values
        }
        return try jsonLines(trimmed, parser: parser)
    }

    func singleArrayObject(
        _ output: String,
        parser: RemoteDockerParser
    ) throws -> [String: Any] {
        guard let data = output.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let values = object as? [[String: Any]],
              values.count == 1 else {
            throw RemoteDockerFailure.parserFailure(parser)
        }
        return values[0]
    }

    func string(_ object: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = object[key] as? String { return value }
            if let value = object[key] as? NSNumber { return value.stringValue }
        }
        return nil
    }

    func dictionary(_ value: Any?) -> [String: Any] {
        value as? [String: Any] ?? [:]
    }

    func array(_ value: Any?) -> [Any] {
        value as? [Any] ?? []
    }

    func stringDictionary(_ value: Any?) -> [String: String] {
        guard let values = value as? [String: Any] else { return [:] }
        return values.reduce(into: [:]) { result, entry in
            if let string = entry.value as? String { result[entry.key] = string }
        }
    }

    func labelMap(_ value: Any?) -> [String: String] {
        if let dictionary = value as? [String: Any] {
            return stringDictionary(dictionary)
        }
        guard let value = value as? String else { return [:] }
        return value.split(separator: ",").reduce(into: [:]) { result, pair in
            let components = pair.split(separator: "=", maxSplits: 1)
            guard components.count == 2 else { return }
            result[String(components[0])] = String(components[1])
        }
    }

    func splitCSV(_ value: String?) -> [String] {
        value?.split(separator: ",").map { String($0) } ?? []
    }

    func percent(_ value: String?) -> Double? {
        guard let value else { return nil }
        return Double(
            value.trimmingCharacters(in: CharacterSet(charactersIn: "%"))
        )
    }
}
