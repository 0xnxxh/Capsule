import Foundation
import XCTest
@testable import CapsuleCore

final class CommandSnippetPersistenceTests: XCTestCase {
    func testSnippetCRUDRoundTripsAndRecordsGenericAudit() async throws {
        let fixture = try SnippetFixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        var snippet = try makeSnippet(name: "Deploy")

        try await store.createCommandSnippet(snippet)
        var document = await store.currentDocument()
        XCTAssertEqual(document.commandSnippets, [snippet])
        XCTAssertEqual(document.auditRecords.last?.kind, .commandSnippetCreated)
        XCTAssertEqual(document.auditRecords.last?.details["snippetID"], snippet.id.uuidString)

        snippet = try CommandSnippet(
            id: snippet.id,
            name: "Deploy safely",
            summary: snippet.summary,
            commandTemplate: snippet.commandTemplate,
            variables: snippet.variables,
            riskLevel: .high,
            allowedEnvironments: [.staging],
            createdAt: snippet.createdAt,
            updatedAt: Date(timeIntervalSince1970: 2_000)
        )
        try await store.updateCommandSnippet(snippet)
        document = await store.currentDocument()
        XCTAssertEqual(document.commandSnippets, [snippet])
        XCTAssertEqual(document.auditRecords.last?.kind, .commandSnippetUpdated)

        let reopened = try MetadataStore(fileURL: fixture.metadataURL)
        document = await reopened.currentDocument()
        XCTAssertEqual(document.commandSnippets, [snippet])

        try await reopened.deleteCommandSnippet(id: snippet.id)
        document = await reopened.currentDocument()
        XCTAssertTrue(document.commandSnippets.isEmpty)
        XCTAssertEqual(document.auditRecords.last?.kind, .commandSnippetDeleted)
    }

    func testLegacyMetadataWithoutSnippetFieldDecodesAsEmpty() async throws {
        let fixture = try SnippetFixture()
        let encoded = try JSONEncoder.capsule.encode(MetadataDocument())
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        object.removeValue(forKey: "commandSnippets")
        try JSONSerialization.data(withJSONObject: object).write(to: fixture.metadataURL)

        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let document = await store.currentDocument()

        XCTAssertTrue(document.commandSnippets.isEmpty)
    }

    func testDuplicateNameAndMissingUpdateDeleteAreExplicit() async throws {
        let fixture = try SnippetFixture()
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        let snippet = try makeSnippet(name: "Deploy")
        try await store.createCommandSnippet(snippet)

        await assertSnippetError(.duplicateCommandSnippet) {
            try await store.createCommandSnippet(try self.makeSnippet(name: " deploy "))
        }
        await assertSnippetError(.commandSnippetMissing) {
            var missing = try self.makeSnippet(name: "Missing")
            missing = try CommandSnippet(
                id: UUID(),
                name: missing.name,
                summary: missing.summary,
                commandTemplate: missing.commandTemplate,
                variables: missing.variables,
                riskLevel: missing.riskLevel,
                allowedEnvironments: missing.allowedEnvironments
            )
            try await store.updateCommandSnippet(missing)
        }
        await assertSnippetError(.commandSnippetMissing) {
            try await store.deleteCommandSnippet(id: UUID())
        }
    }

    func testFailedWritePreservesInMemorySnippetState() async throws {
        let fixture = try SnippetFixture()
        let blockedParent = fixture.directory.appendingPathComponent("blocked")
        try Data("occupied".utf8).write(to: blockedParent)
        let store = try MetadataStore(
            fileURL: blockedParent.appendingPathComponent("metadata.json")
        )

        await assertSnippetError(.storageWriteFailed) {
            try await store.createCommandSnippet(try self.makeSnippet(name: "Deploy"))
        }
        let document = await store.currentDocument()
        XCTAssertTrue(document.commandSnippets.isEmpty)
    }

    func testMetadataBackupContainsDefinitionButNotExecutionSecret() async throws {
        let fixture = try SnippetFixture()
        let vault = EncryptedCredentialVault(fileURL: fixture.vaultURL)
        try await vault.create(
            masterPassword: Data("master-password".utf8),
            parameters: VaultKDFParameters(operationsLimit: 2, memoryLimit: 67_108_864)
        )
        let store = try MetadataStore(fileURL: fixture.metadataURL)
        try await store.createCommandSnippet(try makeSnippet(name: "Secret command"))

        let backup = try await LocalBackupService(store: store, vault: vault)
            .exportMetadata()
        let text = String(decoding: backup, as: UTF8.self)

        XCTAssertTrue(text.contains("Secret command"))
        XCTAssertTrue(text.contains("token"))
        XCTAssertFalse(text.contains("EXECUTION-SECRET-CANARY"))
    }

    private func makeSnippet(name: String) throws -> CommandSnippet {
        try CommandSnippet(
            name: name,
            summary: "Run a controlled deploy",
            commandTemplate: "deploy {{target}} {{token}}",
            variables: [
                CommandSnippetVariable(
                    key: "target",
                    label: "Target",
                    kind: .choice,
                    required: true,
                    options: ["api", "worker"]
                ),
                CommandSnippetVariable(
                    key: "token",
                    label: "Token",
                    kind: .secret,
                    required: true
                )
            ],
            riskLevel: .medium,
            allowedEnvironments: [.development, .staging],
            createdAt: Date(timeIntervalSince1970: 1_000),
            updatedAt: Date(timeIntervalSince1970: 1_000)
        )
    }
}

private func assertSnippetError(
    _ expected: CapsuleError,
    operation: () async throws -> Void,
    file: StaticString = #filePath,
    line: UInt = #line
) async {
    do {
        try await operation()
        XCTFail("Expected \(expected)", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? CapsuleError, expected, file: file, line: line)
    }
}

private struct SnippetFixture {
    let directory: URL
    let metadataURL: URL
    let vaultURL: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        metadataURL = directory.appendingPathComponent("metadata.json")
        vaultURL = directory.appendingPathComponent("credentials.vault")
    }
}
