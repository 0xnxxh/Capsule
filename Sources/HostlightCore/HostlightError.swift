import Foundation

public enum HostlightError: Error, Equatable, LocalizedError, Sendable {
    case invalidHostName
    case invalidHostname
    case invalidPort
    case invalidUsername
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
    case credentialMissing
    case unsupportedPrivateKey
    case trustRequired(HostKeyPresentation)
    case hostKeyChanged(previous: HostKeyPresentation, presented: HostKeyPresentation)
    case authenticationFailed
    case connectionFailed(RemoteFailureStage)
    case operationTimedOut
    case operationCancelled
    case probeOutputTooLarge
    case probeParseFailed

    public var errorDescription: String? {
        switch self {
        case .invalidHostName: "Host name is required."
        case .invalidHostname: "A valid hostname or IP address is required."
        case .invalidPort: "Port must be between 1 and 65535."
        case .invalidUsername: "SSH username is required."
        case .duplicateHost: "A Host with the same address, port, and username already exists."
        case .missingCredentialReference: "The selected credential no longer exists."
        case .unsupportedMetadataVersion: "The local data format is newer than this Hostlight build."
        case .storageReadFailed: "Hostlight could not read its local data."
        case .storageWriteFailed: "Hostlight could not safely save its local data."
        case .vaultMissing: "The encrypted credential Vault has not been created."
        case .vaultAlreadyExists: "The encrypted credential Vault already exists."
        case .vaultLocked: "Unlock the encrypted credential Vault before connecting."
        case .vaultAuthenticationFailed: "The master password is incorrect."
        case .vaultDamaged: "The encrypted credential Vault is damaged or was modified."
        case .credentialMissing: "The credential entry no longer exists in the Vault."
        case .unsupportedPrivateKey: "MVP-0 supports OpenSSH Ed25519 private keys only."
        case .trustRequired: "Verify the SSH host key before connecting."
        case .hostKeyChanged: "The SSH host key changed. Connection was blocked."
        case .authenticationFailed: "SSH authentication failed."
        case .connectionFailed(let stage): "SSH connection failed during \(stage.rawValue)."
        case .operationTimedOut: "The remote operation timed out."
        case .operationCancelled: "The remote operation was cancelled."
        case .probeOutputTooLarge: "The remote probe returned more data than allowed."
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
