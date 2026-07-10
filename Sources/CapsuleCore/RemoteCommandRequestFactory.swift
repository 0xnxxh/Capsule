import Foundation

public enum RemoteCommandRequestFactory {
    public static func makeSnippetRequest(
        host: Host,
        snippet: CommandSnippet,
        values: [String: String],
        timeoutSeconds: Int,
        outputPolicy: RemoteCommandOutputPolicy
    ) throws -> RemoteCommandExecutionRequest {
        let rendered = try CommandSnippetRenderer.render(
            snippet: snippet,
            values: values
        )
        return try RemoteCommandExecutionRequest(
            host: host,
            command: rendered.command,
            displayCommand: rendered.displayCommand,
            timeoutSeconds: timeoutSeconds,
            outputPolicy: outputPolicy,
            riskLevel: snippet.riskLevel,
            allowedEnvironments: Set(snippet.allowedEnvironments),
            source: .snippet(snippet.id),
            operationSummary: snippet.summary,
            requiresElevatedConfirmation: snippet.riskLevel == .high
                || host.environment == .production
        )
    }

    public static func makeManualRequest(
        host: Host,
        command: String,
        timeoutSeconds: Int,
        outputPolicy: RemoteCommandOutputPolicy
    ) throws -> RemoteCommandExecutionRequest {
        try RemoteCommandExecutionRequest(
            host: host,
            command: command,
            displayCommand: command,
            timeoutSeconds: timeoutSeconds,
            outputPolicy: outputPolicy,
            riskLevel: .high,
            allowedEnvironments: [host.environment],
            source: .manual,
            operationSummary: "Manual remote command",
            requiresElevatedConfirmation: true
        )
    }
}
