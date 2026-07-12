import CapsuleCore
import Foundation

enum LocalRuntimeMetrics {
    static func cpuSeconds(usageMicroseconds: UInt64) -> Double {
        Double(usageMicroseconds) / 1_000_000
    }
}

enum LocalRuntimeWorkbenchLayout: Equatable {
    case splitInspector
    case overlayInspector

    init(width: CGFloat) {
        self = width >= 900 ? .splitInspector : .overlayInspector
    }
}

enum LocalRuntimeResourceSelection: Hashable, Identifiable {
    case container(LocalContainerResourceID)
    case image(LocalImageReference)
    case volume(LocalVolumeResourceID)
    case network(LocalNetworkResourceID)
    case registry(LocalRegistryEndpoint)

    var id: String {
        switch self {
        case .container(let value): "container:\(value.rawValue)"
        case .image(let value): "image:\(value.rawValue)"
        case .volume(let value): "volume:\(value.rawValue)"
        case .network(let value): "network:\(value.rawValue)"
        case .registry(let value): "registry:\(value.rawValue)"
        }
    }
}

enum LocalRuntimeMutationDraft: Identifiable {
    case containerRun
    case imagePull
    case imageBuild
    case imageTag(LocalImageSummary)
    case volumeCreate
    case networkCreate
    case registryLogin

    var id: String {
        switch self {
        case .containerRun: "container-run"
        case .imagePull: "image-pull"
        case .imageBuild: "image-build"
        case .imageTag(let image): "image-tag:\(image.reference.rawValue)"
        case .volumeCreate: "volume-create"
        case .networkCreate: "network-create"
        case .registryLogin: "registry-login"
        }
    }
}

extension LocalRuntimeResourceAvailability {
    func localizedTitle(locale: Locale) -> String {
        CapsuleCopy.localized(copyKey, locale: locale)
    }

    func localizedMessage(locale: Locale) -> String {
        switch self {
        case .unavailable(let reason), .stale(let reason), .lastKnown(let reason):
            return CapsuleCopy.formatted(
                messageCopyKey,
                locale: locale,
                reason.localizedMessage(locale: locale)
            )
        case .available, .partial, .unknown:
            return CapsuleCopy.localized(messageCopyKey, locale: locale)
        }
    }

    var statusKind: CapsuleStatusKind {
        switch self {
        case .available: .healthy
        case .partial, .stale, .lastKnown: .warning
        case .unavailable: .danger
        case .unknown: .neutral
        }
    }

    private var copyKey: String {
        switch self {
        case .available: "runtime.status.current"
        case .partial: "runtime.status.partial"
        case .unavailable: "runtime.status.unavailable"
        case .stale: "runtime.status.stale"
        case .lastKnown: "runtime.status.lastKnown"
        case .unknown: "runtime.status.unknown"
        }
    }

    private var messageCopyKey: String {
        switch self {
        case .available: "runtime.status.current.detail"
        case .partial: "runtime.status.partial.detail"
        case .unavailable: "runtime.status.unavailable.detail"
        case .stale: "runtime.status.stale.detail"
        case .lastKnown: "runtime.status.lastKnown.detail"
        case .unknown: "runtime.status.unknown.detail"
        }
    }
}

extension LocalRuntimeResourceUnavailableReason {
    func localizedMessage(locale: Locale) -> String {
        CapsuleCopy.localized(copyKey, locale: locale)
    }

    private var copyKey: String {
        switch self {
        case .binaryMissing: "runtime.reason.binaryMissing"
        case .serviceNotRunning: "runtime.reason.serviceNotRunning"
        case .capabilityUnavailable: "runtime.reason.capabilityUnavailable"
        case .commandFailed: "runtime.reason.commandFailed"
        case .parserFailure: "runtime.reason.parserFailure"
        case .cancelled: "runtime.reason.cancelled"
        }
    }
}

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

extension LocalRuntimeResourceAvailability {
    var localRuntimeTitle: String {
        switch self {
        case .available: "Current"
        case .partial: "Partial parse"
        case .unavailable: "Unavailable"
        case .stale: "Stale"
        case .lastKnown: "Last known"
        case .unknown: "Unknown"
        }
    }

    var localRuntimeMessage: String {
        switch self {
        case .available: "CLI truth was read successfully."
        case .partial: "Valid resources are shown; malformed CLI items were excluded."
        case .unavailable(let reason): "No current resource truth: \(reason.localRuntimeMessage)"
        case .stale(let reason): "The displayed current values are stale: \(reason.localRuntimeMessage)"
        case .lastKnown(let reason): "Only retained last-known values are shown: \(reason.localRuntimeMessage)"
        case .unknown: "The CLI result could not be classified safely."
        }
    }
}

extension LocalRuntimeResourceUnavailableReason {
    var localRuntimeMessage: String {
        switch self {
        case .binaryMissing: "container CLI is missing."
        case .serviceNotRunning: "the Apple container service is not running."
        case .capabilityUnavailable: "the required CLI capability is unavailable."
        case .commandFailed: "the typed CLI read failed."
        case .parserFailure: "the CLI JSON did not match a proven schema."
        case .cancelled: "the read was cancelled."
        }
    }
}

extension LocalRuntimeActionFailure {
    var copyKey: String {
        switch self {
        case .invalidRequest: "runtime.failure.invalidRequest"
        case .requestStale: "runtime.failure.requestStale"
        case .unsupportedCapability: "runtime.failure.unsupportedCapability"
        case .serviceUnavailable: "runtime.failure.serviceUnavailable"
        case .truthUnavailable: "runtime.failure.truthUnavailable"
        case .impactUnavailable: "runtime.failure.impactUnavailable"
        case .resourceInUse: "runtime.failure.resourceInUse"
        case .protectedResource: "runtime.failure.protectedResource"
        case .confirmationMismatch: "runtime.failure.confirmationMismatch"
        case .confirmationRequired: "runtime.failure.confirmationRequired"
        case .planExpired: "runtime.failure.planExpired"
        case .stateDrift: "runtime.failure.stateDrift"
        case .auditPersistenceFailed: "runtime.failure.auditPersistence"
        case .requestMismatch: "runtime.failure.requestMismatch"
        case .postActionVerificationFailed: "runtime.failure.verification"
        case .commandFailed: "runtime.failure.command"
        case .registryNotAuthorized: "runtime.failure.registryUnauthorized"
        case .unsafeBuildContext: "runtime.failure.unsafeBuildContext"
        case .buildReadinessUnavailable: "runtime.failure.buildReadiness"
        case .fixtureNotAuthorized: "runtime.failure.fixtureUnauthorized"
        case .serviceStartReadinessUnavailable: "runtime.failure.serviceReadiness"
        case .localProcess(let failure): failure.copyKey
        }
    }

    func localizedMessage(locale: Locale) -> String {
        switch self {
        case .unsupportedCapability(let capability):
            CapsuleCopy.formatted(copyKey, locale: locale, capability.rawValue)
        case .commandFailed(let status):
            CapsuleCopy.formatted(copyKey, locale: locale, status)
        default:
            CapsuleCopy.localized(copyKey, locale: locale)
        }
    }

    var localRuntimeMessage: String {
        switch self {
        case .invalidRequest: "The typed request is invalid. No command was dispatched."
        case .requestStale: "The request is stale. Refresh CLI truth and prepare a new plan."
        case .unsupportedCapability(let capability):
            "The bound CLI does not prove \(capability.rawValue)."
        case .serviceUnavailable: "The required service state is unavailable."
        case .truthUnavailable: "Current CLI truth could not be established."
        case .impactUnavailable: "Exact affected resources could not be established."
        case .resourceInUse: "The resource is attached to a container. No command was dispatched."
        case .protectedResource: "The runtime protects this resource from deletion."
        case .confirmationMismatch: "Confirmation no longer matches the immutable plan."
        case .confirmationRequired: "Review and acknowledge the exact plan and elevated impact."
        case .planExpired: "The plan expired. Refresh and prepare it again."
        case .stateDrift: "CLI, service, capability, dependency, or resource identity drifted."
        case .auditPersistenceFailed: "Required Audit evidence could not be persisted."
        case .requestMismatch: "The process result did not match the typed request."
        case .postActionVerificationFailed: "The command ran, but fresh CLI truth did not verify it."
        case .commandFailed(let status): "The CLI exited with status \(status)."
        case .registryNotAuthorized:
            "Authenticated image transfer is allowed only for a bound loopback fixture. Production or unclassified registry targets remain blocked."
        case .unsafeBuildContext: "The build context failed path, size, symlink, or secret-file checks."
        case .buildReadinessUnavailable: "Builder, base-image, kernel, or content readiness is incomplete."
        case .fixtureNotAuthorized: "The requested fixture roots are not run-ID scoped."
        case .serviceStartReadinessUnavailable:
            "Local vminit snapshot and kernel readiness was not proven; network install is blocked."
        case .localProcess(let failure): failure.localRuntimeMessage
        }
    }
}

extension LocalProcessFailure {
    var copyKey: String {
        switch self {
        case .invalidRequest: "runtime.failure.process.invalidRequest"
        case .forbiddenExecutable: "runtime.failure.process.forbiddenExecutable"
        case .invalidEnvironment: "runtime.failure.process.invalidEnvironment"
        case .invalidOutputPolicy: "runtime.failure.process.invalidOutputPolicy"
        case .launchFailed: "runtime.failure.process.launchFailed"
        case .timedOut: "runtime.failure.process.timedOut"
        case .cancelled: "runtime.failure.process.cancelled"
        case .outputLimitExceeded: "runtime.failure.process.outputLimit"
        case .invalidEncoding: "runtime.failure.process.invalidEncoding"
        case .ioFailure: "runtime.failure.process.ioFailure"
        }
    }

    var localRuntimeMessage: String {
        switch self {
        case .invalidRequest: "The local process request is invalid."
        case .forbiddenExecutable: "The executable identity is not allowed."
        case .invalidEnvironment: "The allowlisted process environment is invalid."
        case .invalidOutputPolicy: "The bounded output policy is invalid."
        case .launchFailed: "The typed executable could not be launched."
        case .timedOut: "The operation timed out; its outcome requires fresh truth."
        case .cancelled: "The operation was cancelled. Cancellation does not imply rollback."
        case .outputLimitExceeded: "The bounded output limit was exceeded."
        case .invalidEncoding: "CLI output was not valid UTF-8."
        case .ioFailure: "Local process I/O failed."
        }
    }
}

extension LocalRuntimeActionVerification {
    var localRuntimeTitle: String {
        switch self {
        case .notDispatched: "Not dispatched"
        case .verified: "Verified"
        case .executedUnconfirmed: "Executed, unconfirmed"
        case .partialApplication: "Partial application"
        case .outcomeUnknown: "Outcome unknown"
        }
    }

    var localRuntimeMessage: String {
        switch self {
        case .notDispatched(let failure): failure.localRuntimeMessage
        case .verified: "Fresh CLI truth matches the requested operation."
        case .executedUnconfirmed(_, let failure):
            "Execution returned, but independent truth is incomplete. \(failure.localRuntimeMessage)"
        case .partialApplication(_, let failure):
            "Some requested effects are present. No rollback is claimed. \(failure.localRuntimeMessage)"
        case .outcomeUnknown(_, let failure):
            "Dispatch may have occurred and truth is insufficient. No rollback is claimed. \(failure.localRuntimeMessage)"
        }
    }
}
