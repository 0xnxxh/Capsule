import Foundation

public enum CommandSnippetVariableKind: String, Codable, CaseIterable, Sendable {
    case text
    case integer
    case boolean
    case choice
    case secret
}

public struct CommandSnippetVariable: Codable, Equatable, Sendable {
    public let key: String
    public let label: String
    public let kind: CommandSnippetVariableKind
    public let required: Bool
    public let defaultValue: String?
    public let options: [String]

    public init(
        key: String,
        label: String,
        kind: CommandSnippetVariableKind,
        required: Bool,
        defaultValue: String? = nil,
        options: [String] = []
    ) {
        self.key = key
        self.label = label
        self.kind = kind
        self.required = required
        self.defaultValue = defaultValue
        self.options = options
    }
}

public struct CommandSnippet: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let summary: String
    public let commandTemplate: String
    public let variables: [CommandSnippetVariable]
    public let riskLevel: CommandRiskLevel
    public let allowedEnvironments: [HostEnvironment]
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        summary: String,
        commandTemplate: String,
        variables: [CommandSnippetVariable],
        riskLevel: CommandRiskLevel,
        allowedEnvironments: [HostEnvironment],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) throws {
        let candidate = CommandSnippet(
            id: id,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
            commandTemplate: commandTemplate,
            variables: variables,
            riskLevel: riskLevel,
            allowedEnvironments: allowedEnvironments,
            createdAt: createdAt,
            updatedAt: updatedAt,
            unchecked: ()
        )
        try Self.validate(candidate)
        self = candidate
    }

    static func validate(_ snippet: CommandSnippet) throws {
        guard (1...128).contains(snippet.name.utf8.count),
              (1...512).contains(snippet.summary.utf8.count),
              snippet.createdAt <= snippet.updatedAt,
              !snippet.allowedEnvironments.isEmpty,
              Set(snippet.allowedEnvironments).count
                == snippet.allowedEnvironments.count else {
            throw CapsuleError.invalidCommandSnippet
        }
        let keys = snippet.variables.map(\.key)
        guard Set(keys).count == keys.count else {
            throw CapsuleError.invalidCommandSnippet
        }
        for variable in snippet.variables {
            try validate(variable)
        }
        _ = try CommandSnippetTemplate.parse(
            snippet.commandTemplate,
            declaredKeys: Set(keys)
        )
    }

    static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static func validate(_ variable: CommandSnippetVariable) throws {
        guard CommandSnippetTemplate.isValidKey(variable.key),
              (1...128).contains(variable.label.utf8.count) else {
            throw CapsuleError.invalidCommandSnippet
        }
        switch variable.kind {
        case .choice:
            guard !variable.options.isEmpty,
                  Set(variable.options).count == variable.options.count,
                  variable.options.allSatisfy({ !$0.isEmpty }),
                  variable.defaultValue.map(variable.options.contains) ?? true else {
                throw CapsuleError.invalidCommandSnippet
            }
        case .secret:
            guard variable.defaultValue == nil, variable.options.isEmpty else {
                throw CapsuleError.invalidCommandSnippet
            }
        case .text, .integer, .boolean:
            guard variable.options.isEmpty else {
                throw CapsuleError.invalidCommandSnippet
            }
        }
        if let defaultValue = variable.defaultValue {
            _ = try CommandSnippetRenderer.normalize(
                defaultValue,
                variable: variable
            )
        }
    }

    private init(
        id: UUID,
        name: String,
        summary: String,
        commandTemplate: String,
        variables: [CommandSnippetVariable],
        riskLevel: CommandRiskLevel,
        allowedEnvironments: [HostEnvironment],
        createdAt: Date,
        updatedAt: Date,
        unchecked: Void
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.commandTemplate = commandTemplate
        self.variables = variables
        self.riskLevel = riskLevel
        self.allowedEnvironments = allowedEnvironments
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct RenderedCommandSnippet: Equatable, Sendable {
    public let command: String
    public let displayCommand: String
}

public enum CommandSnippetRenderer {
    public static func render(
        snippet: CommandSnippet,
        values: [String: String]
    ) throws -> RenderedCommandSnippet {
        try CommandSnippet.validate(snippet)
        let variables = Dictionary(
            uniqueKeysWithValues: snippet.variables.map { ($0.key, $0) }
        )
        guard Set(values.keys).isSubset(of: Set(variables.keys)) else {
            let invalid = values.keys.first { variables[$0] == nil } ?? "unknown"
            throw CapsuleError.invalidCommandSnippetVariable(invalid)
        }
        let parts = try CommandSnippetTemplate.parse(
            snippet.commandTemplate,
            declaredKeys: Set(variables.keys)
        )
        var command = ""
        var displayCommand = ""
        for part in parts {
            switch part {
            case .literal(let literal):
                command += literal
                displayCommand += literal
            case .variable(let key):
                guard let variable = variables[key] else {
                    throw CapsuleError.invalidCommandSnippetTemplate
                }
                let rawValue = try value(for: variable, values: values)
                let normalized = try normalize(rawValue, variable: variable)
                command += shellQuote(normalized)
                displayCommand += shellQuote(
                    variable.kind == .secret && !normalized.isEmpty
                        ? "[REDACTED]"
                        : normalized
                )
            }
        }
        return RenderedCommandSnippet(
            command: command,
            displayCommand: displayCommand
        )
    }

    static func normalize(
        _ value: String,
        variable: CommandSnippetVariable
    ) throws -> String {
        if !variable.required && value.isEmpty { return "" }
        switch variable.kind {
        case .text, .secret:
            guard !variable.required || !value.isEmpty else {
                throw CapsuleError.invalidCommandSnippetVariable(variable.key)
            }
            return value
        case .integer:
            guard let integer = Int(value) else {
                throw CapsuleError.invalidCommandSnippetVariable(variable.key)
            }
            return String(integer)
        case .boolean:
            switch value.lowercased() {
            case "true": return "true"
            case "false": return "false"
            default:
                throw CapsuleError.invalidCommandSnippetVariable(variable.key)
            }
        case .choice:
            guard variable.options.contains(value) else {
                throw CapsuleError.invalidCommandSnippetVariable(variable.key)
            }
            return value
        }
    }

    private static func value(
        for variable: CommandSnippetVariable,
        values: [String: String]
    ) throws -> String {
        if let value = values[variable.key] { return value }
        if let defaultValue = variable.defaultValue { return defaultValue }
        guard !variable.required else {
            throw CapsuleError.commandSnippetVariableMissing(variable.key)
        }
        return ""
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

private enum CommandSnippetTemplate {
    enum Part {
        case literal(String)
        case variable(String)
    }

    static func parse(
        _ template: String,
        declaredKeys: Set<String>
    ) throws -> [Part] {
        guard !template.isEmpty,
              template.utf8.count <= RemoteCommandPolicy.maximumCommandBytes else {
            throw CapsuleError.invalidCommandSnippetTemplate
        }
        var parts: [Part] = []
        var literal = ""
        var index = template.startIndex
        var quote: Character?
        var usedKeys: Set<String> = []
        while index < template.endIndex {
            let character = template[index]
            if character == "'" || character == "\"" {
                if quote == nil {
                    quote = character
                } else if quote == character {
                    quote = nil
                }
                literal.append(character)
                index = template.index(after: index)
                continue
            }
            if template[index...].hasPrefix("{{") {
                guard quote == nil else {
                    throw CapsuleError.invalidCommandSnippetTemplate
                }
                if !literal.isEmpty {
                    parts.append(.literal(literal))
                    literal = ""
                }
                let keyStart = template.index(index, offsetBy: 2)
                guard let closeRange = template.range(
                    of: "}}",
                    range: keyStart..<template.endIndex
                ) else {
                    throw CapsuleError.invalidCommandSnippetTemplate
                }
                let key = String(template[keyStart..<closeRange.lowerBound])
                guard isValidKey(key), declaredKeys.contains(key) else {
                    throw CapsuleError.invalidCommandSnippetTemplate
                }
                parts.append(.variable(key))
                usedKeys.insert(key)
                index = closeRange.upperBound
                continue
            }
            guard !template[index...].hasPrefix("}}"),
                  isAllowedLiteral(character) else {
                throw CapsuleError.invalidCommandSnippetTemplate
            }
            literal.append(character)
            index = template.index(after: index)
        }
        guard quote == nil, usedKeys == declaredKeys else {
            throw CapsuleError.invalidCommandSnippetTemplate
        }
        if !literal.isEmpty { parts.append(.literal(literal)) }
        return parts
    }

    static func isValidKey(_ key: String) -> Bool {
        guard (1...64).contains(key.utf8.count),
              let first = key.unicodeScalars.first,
              isLetter(first) || first == "_" else {
            return false
        }
        return key.unicodeScalars.dropFirst().allSatisfy {
            isLetter($0) || CharacterSet.decimalDigits.contains($0) || $0 == "_"
        }
    }

    private static func isAllowedLiteral(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            let value = scalar.value
            return value > 0x1F && value != 0x7F && !(0x80...0x9F).contains(value)
        }
    }

    private static func isLetter(_ scalar: UnicodeScalar) -> Bool {
        (65...90).contains(scalar.value) || (97...122).contains(scalar.value)
    }
}
