import Foundation
import XCTest
@testable import CapsuleCore

final class CommandSnippetRendererTests: XCTestCase {
    func testTypedRenderingIsDeterministicAndRedactsSecret() throws {
        let snippet = try makeSnippet(
            template: "run {{text}} {{count}} {{enabled}} {{mode}} {{token}}",
            variables: [
                variable("text", kind: .text),
                variable("count", kind: .integer),
                variable("enabled", kind: .boolean),
                variable("mode", kind: .choice, options: ["fast", "safe"]),
                variable("token", kind: .secret)
            ]
        )

        let rendered = try CommandSnippetRenderer.render(
            snippet: snippet,
            values: [
                "text": "a'b",
                "count": "0042",
                "enabled": "TRUE",
                "mode": "fast",
                "token": "SECRET-CANARY"
            ]
        )

        XCTAssertEqual(
            rendered.command,
            "run 'a'\\''b' '42' 'true' 'fast' 'SECRET-CANARY'"
        )
        XCTAssertEqual(
            rendered.displayCommand,
            "run 'a'\\''b' '42' 'true' 'fast' '[REDACTED]'"
        )
        XCTAssertFalse(rendered.displayCommand.contains("SECRET-CANARY"))
    }

    func testDefaultsAndOptionalValuesRenderAsSingleShellTokens() throws {
        let snippet = try makeSnippet(
            template: "printf %s {{name}} {{optional}}",
            variables: [
                variable("name", kind: .text, defaultValue: "default value"),
                variable("optional", kind: .text, required: false)
            ]
        )

        let rendered = try CommandSnippetRenderer.render(
            snippet: snippet,
            values: [:]
        )

        XCTAssertEqual(rendered.command, "printf %s 'default value' ''")
        XCTAssertEqual(rendered.displayCommand, rendered.command)
    }

    func testEveryOptionalTypeCanRenderAnAbsentValue() throws {
        let snippet = try makeSnippet(
            template: "run {{count}} {{enabled}} {{mode}} {{token}}",
            variables: [
                variable("count", kind: .integer, required: false),
                variable("enabled", kind: .boolean, required: false),
                variable(
                    "mode",
                    kind: .choice,
                    required: false,
                    options: ["fast", "safe"]
                ),
                variable("token", kind: .secret, required: false)
            ]
        )

        let rendered = try CommandSnippetRenderer.render(
            snippet: snippet,
            values: [:]
        )

        XCTAssertEqual(rendered.command, "run '' '' '' ''")
        XCTAssertEqual(rendered.displayCommand, rendered.command)
    }

    func testRendererRejectsMissingUnknownAndInvalidTypedValues() throws {
        let snippet = try makeSnippet(
            template: "run {{count}} {{enabled}} {{mode}}",
            variables: [
                variable("count", kind: .integer),
                variable("enabled", kind: .boolean),
                variable("mode", kind: .choice, options: ["fast", "safe"])
            ]
        )

        assertRenderError(.commandSnippetVariableMissing("count"), snippet: snippet, values: [:])
        assertRenderError(
            .invalidCommandSnippetVariable("extra"),
            snippet: snippet,
            values: ["count": "1", "enabled": "true", "mode": "fast", "extra": "x"]
        )
        assertRenderError(
            .invalidCommandSnippetVariable("count"),
            snippet: snippet,
            values: ["count": "one", "enabled": "true", "mode": "fast"]
        )
        assertRenderError(
            .invalidCommandSnippetVariable("enabled"),
            snippet: snippet,
            values: ["count": "1", "enabled": "yes", "mode": "fast"]
        )
        assertRenderError(
            .invalidCommandSnippetVariable("mode"),
            snippet: snippet,
            values: ["count": "1", "enabled": "true", "mode": "turbo"]
        )
    }

    func testSnippetValidationRejectsAmbiguousOrMalformedTemplates() throws {
        for template in [
            "echo '{{value}}'",
            "echo \"{{value}}\"",
            "echo {{value",
            "echo value}}",
            "echo {{unknown}}"
        ] {
            XCTAssertThrowsError(
                try makeSnippet(
                    template: template,
                    variables: [variable("value", kind: .text)]
                )
            ) { error in
                XCTAssertEqual(error as? CapsuleError, .invalidCommandSnippetTemplate)
            }
        }
    }

    func testSnippetValidationRejectsSecretDefaultsAndUnusedDeclarations() {
        XCTAssertThrowsError(
            try makeSnippet(
                template: "echo {{token}}",
                variables: [
                    variable("token", kind: .secret, defaultValue: "forbidden")
                ]
            )
        ) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidCommandSnippet)
        }
        XCTAssertThrowsError(
            try makeSnippet(
                template: "true",
                variables: [variable("unused", kind: .text)]
            )
        ) { error in
            XCTAssertEqual(error as? CapsuleError, .invalidCommandSnippetTemplate)
        }
    }

    private func makeSnippet(
        template: String,
        variables: [CommandSnippetVariable]
    ) throws -> CommandSnippet {
        try CommandSnippet(
            name: "Renderer Test",
            summary: "Test deterministic rendering",
            commandTemplate: template,
            variables: variables,
            riskLevel: .medium,
            allowedEnvironments: [.development]
        )
    }

    private func variable(
        _ key: String,
        kind: CommandSnippetVariableKind,
        required: Bool = true,
        defaultValue: String? = nil,
        options: [String] = []
    ) -> CommandSnippetVariable {
        CommandSnippetVariable(
            key: key,
            label: key.capitalized,
            kind: kind,
            required: required,
            defaultValue: defaultValue,
            options: options
        )
    }

    private func assertRenderError(
        _ expected: CapsuleError,
        snippet: CommandSnippet,
        values: [String: String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertThrowsError(
            try CommandSnippetRenderer.render(snippet: snippet, values: values),
            file: file,
            line: line
        ) { error in
            XCTAssertEqual(error as? CapsuleError, expected, file: file, line: line)
        }
    }
}
