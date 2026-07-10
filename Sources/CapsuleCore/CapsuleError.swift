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
