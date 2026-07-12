import CapsuleCore
import Foundation

extension AppleContainerHostSupport {
    var displayValue: String {
        switch self {
        case .supported: "Supported"
        case .unsupportedOperatingSystem(let version):
            "Unsupported macOS \(version.majorVersion).\(version.minorVersion)"
        case .unsupportedArchitecture(let value): "Unsupported architecture: \(value)"
        }
    }
}

extension AppleContainerBinaryState {
    var displayValue: String {
        switch self {
        case .missing: "Not installed"
        case .installed: "Installed"
        case .unknown: "Unknown"
        }
    }
}

extension AppleContainerInstalledVersionState {
    var displayValue: String {
        switch self {
        case .notInstalled: "Not installed"
        case .notProbed: "Not probed"
        case .installed(let info): "\(info.version) · \(info.buildType) · \(info.commit.prefix(12))"
        case .unsupported: "Unsupported CLI version"
        case .unknown: "Unknown"
        }
    }
}

extension AppleContainerRunningResourceState {
    var displayValue: String {
        switch self {
        case .count(let value): "\(value) running"
        case .notAvailable(let reason):
            switch reason {
            case .binaryMissing: "Unavailable — binary missing"
            case .unsupportedHost: "Unavailable — unsupported host"
            case .serviceNotRunning: "Unavailable — service not running"
            case .discoveryFailed: "Unknown — discovery failed"
            }
        }
    }
}

extension RuntimeUpdateFailure {
    var localRuntimeMessage: String {
        switch self {
        case .invalidMetadataSource, .invalidAssetSource:
            "The Apple release source did not match the official apple/container path."
        case .metadataTooLarge, .invalidMetadata, .invalidRelease,
             .signedAssetMissing, .invalidDigest:
            "Apple release metadata could not form a safe signed update plan."
        case .invalidRequest: "Current runtime, receipt, host, or tool evidence is inconsistent."
        case .updateNotAvailable: "No supported install or update is available for the current state."
        case .confirmationRequired: "Confirm the plan, interruption, and Installer authorization."
        case .confirmationMismatch: "The confirmation no longer matches this update plan."
        case .planExpired: "The update plan expired. Refresh and review it again."
        case .stateDrift: "Runtime, metadata, host, receipt, or tool state changed after review."
        case .serviceMustBeStopped: "Stop the Apple container service explicitly, then retry this plan."
        case .receiptInvalid: "The Apple container package receipt is missing or invalid."
        case .downloadFailed: "The signed package download failed."
        case .artifactSizeMismatch, .digestMismatch:
            "The downloaded package did not match Apple metadata."
        case .packageSignatureInvalid: "The package signature did not verify as Apple Containerization."
        case .installerHandoffFailed: "System Installer did not accept the signed package handoff."
        case .verificationFailed: "CLI, receipt, service, or smoke truth could not be confirmed."
        case .cancelled: "The operation was cancelled. Cancellation does not imply rollback."
        }
    }
}
