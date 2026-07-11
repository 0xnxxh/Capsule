import Foundation

public enum CapsuleError: Error, Equatable, LocalizedError, Sendable {
    case invalidHostName
    case invalidHostname
    case invalidPort
    case invalidUsername
    case invalidProbeTimeout
    case knownHostMismatch
    case duplicateHost
    case missingCredentialReference
    case unsupportedMetadataVersion(Int)
    case storageReadFailed
    case storageWriteFailed
    case vaultMissing
    case vaultAlreadyExists
    case vaultLocked
    case vaultAuthenticationFailed
    case vaultDamaged
    case vaultCredentialMismatch
    case invalidBackup
    case unsupportedBackupVersion(Int)
    case credentialMissing
    case credentialPassphraseRequired
    case unsupportedPrivateKey
    case trustRequired(HostKeyPresentation)
    case hostKeyChanged(previous: HostKeyPresentation, presented: HostKeyPresentation)
    case authenticationFailed
    case connectionFailed(RemoteFailureStage)
    case operationTimedOut
    case operationCancelled
    case probeOutputTooLarge
    case probeStandardError
    case probeRemoteExit(Int)
    case probeMissingExitStatus
    case probeParseFailed
    case invalidRemoteCommand
    case invalidRemoteCommandTimeout
    case invalidRemoteCommandOutputPolicy
    case remoteCommandEnvironmentBlocked
    case remoteCommandOutputLimitExceeded(RemoteCommandOutputStream)
    case remoteCommandInvalidEncoding(RemoteCommandOutputStream)
    case remoteCommandMissingExitStatus
    case remoteCommandRemoteExit(RemoteCommandResult)
    case invalidCommandSnippet
    case invalidCommandSnippetTemplate
    case commandSnippetVariableMissing(String)
    case invalidCommandSnippetVariable(String)
    case duplicateCommandSnippet
    case commandSnippetMissing
    case remoteCommandConfirmationRequired
    case remoteCommandRequestStale
    case invalidTerminalSize
    case invalidTerminalKeepalivePolicy
    case invalidTerminalStreamPolicy
    case invalidTerminalType
    case invalidTerminalConnectionTimeout
    case invalidTerminalStateTransition
    case invalidTerminalOutputAcknowledgement
    case terminalStreamBackpressure
    case terminalDuplicateExitStatus
    case terminalRequestReplyInProgress
    case terminalPTYAllocationFailed
    case terminalShellStartupFailed
    case terminalSessionAlreadyActive
    case terminalDuplicateSessionRequest
    case terminalSessionRequestStale
    case terminalSessionNotFound
    case terminalSessionNotActive
    case terminalInputTooLarge
    case terminalInputQueueExceeded
    case terminalResizeFailed
    case terminalKeepaliveTimedOut
    case terminalEventStreamOverflow
    case terminalCleanupFailed
    case invalidTerminalPasteEncoding
    case terminalPasteTooLarge
    case invalidTerminalBridgeMessage
    case terminalEmulatorBusy
    case terminalEmulatorChunkTooLarge
    case terminalEmulatorFailed
    case terminalResourceMissing
    case terminalResourceIntegrityFailed

    public var errorDescription: String? {
        switch self {
        case .invalidHostName: "Host name is required."
        case .invalidHostname: "A valid hostname or IP address is required."
        case .invalidPort: "Port must be between 1 and 65535."
        case .invalidUsername: "SSH username is required."
        case .invalidProbeTimeout: "Probe timeout must be between 1 and 60 seconds."
        case .knownHostMismatch: "The saved SSH host key does not belong to this Host."
        case .duplicateHost: "A Host with the same address, port, and username already exists."
        case .missingCredentialReference: "The selected credential no longer exists."
        case .unsupportedMetadataVersion: "The local data format is newer than this Capsule build."
        case .storageReadFailed: "Capsule could not read its local data."
        case .storageWriteFailed: "Capsule could not safely save its local data."
        case .vaultMissing: "The encrypted credential Vault has not been created."
        case .vaultAlreadyExists: "The encrypted credential Vault already exists."
        case .vaultLocked: "Unlock the encrypted credential Vault before connecting."
        case .vaultAuthenticationFailed: "The master password is incorrect."
        case .vaultDamaged: "The encrypted credential Vault is damaged or was modified."
        case .vaultCredentialMismatch: "The Vault does not contain every credential required by this metadata."
        case .invalidBackup: "The selected backup is invalid or incomplete."
        case .unsupportedBackupVersion: "The selected backup format is not supported by this Capsule build."
        case .credentialMissing: "The credential entry no longer exists in the Vault."
        case .credentialPassphraseRequired: "Enter the private-key passphrase to refresh this Host."
        case .unsupportedPrivateKey: "MVP-0 supports OpenSSH Ed25519 private keys only."
        case .trustRequired: "Verify the SSH host key before connecting."
        case .hostKeyChanged: "The SSH host key changed. Connection was blocked."
        case .authenticationFailed: "SSH authentication failed."
        case .connectionFailed(let stage): "SSH connection failed during \(stage.rawValue)."
        case .operationTimedOut: "The remote operation timed out."
        case .operationCancelled: "The remote operation was cancelled."
        case .probeOutputTooLarge: "The remote probe returned more data than allowed."
        case .probeStandardError: "The remote probe wrote to standard error."
        case .probeRemoteExit(let status): "The remote probe exited with status \(status)."
        case .probeMissingExitStatus: "The remote probe closed without an exit status."
        case .probeParseFailed: "The remote probe output could not be parsed safely."
        case .invalidRemoteCommand: "The remote command is empty, too large, or contains unsupported control characters."
        case .invalidRemoteCommandTimeout: "Remote command timeout must be between 1 and 900 seconds."
        case .invalidRemoteCommandOutputPolicy: "Remote command output limits are invalid."
        case .remoteCommandEnvironmentBlocked: "This command is not allowed for the selected Host environment."
        case .remoteCommandOutputLimitExceeded(let stream): "Remote command \(stream.label) exceeded its output limit."
        case .remoteCommandInvalidEncoding(let stream): "Remote command \(stream.label) was not valid UTF-8."
        case .remoteCommandMissingExitStatus: "The remote command closed without an exit status."
        case .remoteCommandRemoteExit(let result): "The remote command exited with status \(result.exitStatus)."
        case .invalidCommandSnippet: "The Command Snippet definition is invalid."
        case .invalidCommandSnippetTemplate: "The Command Snippet template is malformed or ambiguous."
        case .commandSnippetVariableMissing(let key): "A required Command Snippet variable is missing: \(key)."
        case .invalidCommandSnippetVariable(let key): "A Command Snippet variable value is invalid: \(key)."
        case .duplicateCommandSnippet: "A Command Snippet with the same name already exists."
        case .commandSnippetMissing: "The Command Snippet no longer exists."
        case .remoteCommandConfirmationRequired: "Confirm the exact Remote Command request before execution."
        case .remoteCommandRequestStale: "The selected Host changed after Command Preview. Review the command again."
        case .invalidTerminalSize: "Terminal size must use 2...500 columns and 1...300 rows."
        case .invalidTerminalKeepalivePolicy: "Terminal keepalive settings are invalid."
        case .invalidTerminalStreamPolicy: "Terminal stream limits are invalid."
        case .invalidTerminalType: "Terminal type must be 1...64 printable ASCII bytes."
        case .invalidTerminalConnectionTimeout: "Terminal connection timeout must be between 1 and 60 seconds."
        case .invalidTerminalStateTransition: "The requested Terminal state transition is not allowed."
        case .invalidTerminalOutputAcknowledgement: "Terminal output acknowledgement does not match the pending chunk."
        case .terminalStreamBackpressure: "Terminal output exceeded the configured pending-byte limit."
        case .terminalDuplicateExitStatus: "The SSH Terminal received more than one remote exit status."
        case .terminalRequestReplyInProgress: "Another SSH Terminal channel request is awaiting a reply."
        case .terminalPTYAllocationFailed: "The SSH server rejected Terminal PTY allocation."
        case .terminalShellStartupFailed: "The SSH server rejected Terminal shell startup."
        case .terminalSessionAlreadyActive: "Close the active SSH Terminal before starting another session."
        case .terminalDuplicateSessionRequest: "This SSH Terminal request is already active."
        case .terminalSessionRequestStale: "The selected Host changed after the SSH Terminal request was created. Open a new Terminal session."
        case .terminalSessionNotFound: "The SSH Terminal session no longer exists."
        case .terminalSessionNotActive: "The SSH Terminal session is not ready for input or resize."
        case .terminalInputTooLarge: "Terminal input exceeds the per-request byte limit."
        case .terminalInputQueueExceeded: "Terminal input exceeded the queued-byte limit."
        case .terminalResizeFailed: "The SSH Terminal resize request failed."
        case .terminalKeepaliveTimedOut: "The SSH Terminal inactivity watchdog expired."
        case .terminalEventStreamOverflow: "The SSH Terminal event consumer could not keep up."
        case .terminalCleanupFailed: "The SSH Terminal could not release every SSH resource cleanly."
        case .invalidTerminalPasteEncoding: "Terminal paste must be valid UTF-8."
        case .terminalPasteTooLarge: "Terminal paste exceeds the 64 KiB byte limit."
        case .invalidTerminalBridgeMessage: "Terminal bridge message failed schema validation."
        case .terminalEmulatorBusy: "Terminal emulator has not acknowledged the pending output chunk."
        case .terminalEmulatorChunkTooLarge: "Terminal emulator output chunk exceeds its configured byte limit."
        case .terminalEmulatorFailed: "Terminal emulator failed to process the terminal stream."
        case .terminalResourceMissing: "The offline terminal runtime resource is missing."
        case .terminalResourceIntegrityFailed: "The offline terminal runtime resource failed integrity verification."
        }
    }
}

public extension CapsuleError {
    var remoteCommandFailureCategory: RemoteCommandFailureCategory {
        switch self {
        case .remoteCommandRemoteExit:
            .nonZeroExit
        case .operationTimedOut:
            .timeout
        case .operationCancelled:
            .cancellation
        case .authenticationFailed:
            .authentication
        case .trustRequired, .hostKeyChanged, .knownHostMismatch:
            .trust
        case .remoteCommandOutputLimitExceeded:
            .outputLimit
        case .remoteCommandInvalidEncoding:
            .encoding
        case .remoteCommandMissingExitStatus:
            .missingExitStatus
        case .vaultMissing, .vaultLocked, .vaultAuthenticationFailed,
             .vaultDamaged, .vaultCredentialMismatch, .credentialMissing,
             .credentialPassphraseRequired, .unsupportedPrivateKey,
             .missingCredentialReference:
            .credential
        case .storageReadFailed, .storageWriteFailed:
            .persistence
        case .connectionFailed:
            .transport
        default:
            .validation
        }
    }
}

public struct HostKeyPresentation: Codable, Equatable, Sendable {
    public var algorithm: String
    public var openSSHKey: String
    public var fingerprint: String

    public init(algorithm: String, openSSHKey: String, fingerprint: String) {
        self.algorithm = algorithm
        self.openSSHKey = openSSHKey
        self.fingerprint = fingerprint
    }
}
