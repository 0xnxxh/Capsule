import Crypto
import Foundation

public protocol AppleOfficialReleaseProviding: Sendable {
    func latestStableRelease() async throws -> AppleOfficialRelease
}

extension AppleOfficialReleaseClient: AppleOfficialReleaseProviding {}

public struct RuntimeDownloadedArtifact: Equatable, Sendable {
    public let rootDirectoryURL: URL
    public let fileURL: URL
    public let sizeBytes: Int64

    public init(rootDirectoryURL: URL? = nil, fileURL: URL, sizeBytes: Int64) {
        self.rootDirectoryURL = rootDirectoryURL ?? fileURL.deletingLastPathComponent()
        self.fileURL = fileURL
        self.sizeBytes = sizeBytes
    }
}

public struct RuntimeInstallerHandoff: Equatable, Sendable {
    public let acceptedAt: Date

    public init(acceptedAt: Date) {
        self.acceptedAt = acceptedAt
    }
}

public struct RuntimePostUpdateObservation: Equatable, Sendable {
    public let environment: RuntimeUpdateEnvironmentEvidence
    public let cliSmokeSucceeded: Bool

    public init(
        environment: RuntimeUpdateEnvironmentEvidence,
        cliSmokeSucceeded: Bool
    ) {
        self.environment = environment
        self.cliSmokeSucceeded = cliSmokeSucceeded
    }
}

public enum RuntimeUpdateVerification: Equatable, Sendable {
    case notDispatched(RuntimeUpdateFailure)
    case verified(RuntimePostUpdateObservation)
    case executedUnconfirmed(RuntimePostUpdateObservation, RuntimeUpdateFailure)
    case partialUpdate(RuntimePostUpdateObservation)
    case outcomeUnknown(RuntimeUpdateFailure)
}

public struct RuntimeUpdateOutcome: Equatable, Sendable {
    public let planID: UUID
    public let handoff: RuntimeInstallerHandoff?
    public let verification: RuntimeUpdateVerification

    public init(
        planID: UUID,
        handoff: RuntimeInstallerHandoff?,
        verification: RuntimeUpdateVerification
    ) {
        self.planID = planID
        self.handoff = handoff
        self.verification = verification
    }
}

public protocol RuntimeUpdateEnvironmentProviding: Sendable {
    func captureEnvironment() async throws -> RuntimeUpdateEnvironmentEvidence
    func download(_ asset: AppleOfficialInstallerAsset) async throws -> RuntimeDownloadedArtifact
    func verifyPackageSignature(at fileURL: URL) async throws -> Bool
    func handoffToInstaller(
        artifactURL: URL,
        installerApplicationURL: URL
    ) async throws -> RuntimeInstallerHandoff
    func observePostUpdate(target: AppleContainerVersion) async throws -> RuntimePostUpdateObservation
    func cleanup(artifact: RuntimeDownloadedArtifact) async
}

public actor AppleContainerVersionManager {
    private let metadata: any AppleOfficialReleaseProviding
    private let environment: any RuntimeUpdateEnvironmentProviding

    public init(
        metadata: any AppleOfficialReleaseProviding,
        environment: any RuntimeUpdateEnvironmentProviding
    ) {
        self.metadata = metadata
        self.environment = environment
    }

    public func prepare(now: Date = Date()) async throws -> RuntimeUpdatePlan {
        let evidence = try await environment.captureEnvironment()
        let release = try await metadata.latestStableRelease()
        let operation = try operation(for: RuntimeVersionState.evaluate(
            discovery: evidence.discovery,
            release: release
        ))
        let request = try RuntimeUpdateRequest(
            operation: operation,
            environment: evidence,
            release: release,
            requestedAt: now
        )
        return try RuntimeUpdatePlan(
            request: request,
            preparedAt: now,
            expiresAt: now.addingTimeInterval(300)
        )
    }

    public func execute(
        plan: RuntimeUpdatePlan,
        confirmation: RuntimeUpdateConfirmation,
        now: Date = Date()
    ) async throws -> RuntimeUpdateOutcome {
        try plan.validateExecutionTime(now)
        try RuntimeUpdateConfirmation.validate(plan: plan, confirmation: confirmation)
        try await revalidate(plan.request)

        let artifact: RuntimeDownloadedArtifact
        do {
            artifact = try await environment.download(plan.request.release.asset)
        } catch let failure as RuntimeUpdateFailure where failure == .cancelled {
            return RuntimeUpdateOutcome(
                planID: plan.id,
                handoff: nil,
                verification: .notDispatched(.cancelled)
            )
        }

        do {
            try checkCancellation()
            try validateArtifact(artifact, expected: plan.request.release.asset)
            try checkCancellation()
            guard try await environment.verifyPackageSignature(at: artifact.fileURL) else {
                throw RuntimeUpdateFailure.packageSignatureInvalid
            }
            try checkCancellation()
            try await revalidate(plan.request)
            try checkCancellation()
            let handoff = try await environment.handoffToInstaller(
                artifactURL: artifact.fileURL,
                installerApplicationURL: plan.request.environment.tools.installerApplication.executableURL
            )
            let verification = await postUpdateVerification(for: plan.request)
            await environment.cleanup(artifact: artifact)
            return RuntimeUpdateOutcome(
                planID: plan.id,
                handoff: handoff,
                verification: verification
            )
        } catch let failure as RuntimeUpdateFailure where failure == .cancelled {
            await environment.cleanup(artifact: artifact)
            return RuntimeUpdateOutcome(
                planID: plan.id,
                handoff: nil,
                verification: .notDispatched(.cancelled)
            )
        } catch {
            await environment.cleanup(artifact: artifact)
            throw error
        }
    }

    private func checkCancellation() throws {
        guard !Task.isCancelled else { throw RuntimeUpdateFailure.cancelled }
    }

    private func operation(for state: RuntimeVersionState) throws -> RuntimeUpdateOperation {
        switch state {
        case .missing:
            .install
        case .outdated:
            .update
        case .unsupported, .current, .unknown:
            throw RuntimeUpdateFailure.updateNotAvailable
        }
    }

    private func revalidate(_ request: RuntimeUpdateRequest) async throws {
        let evidence = try await environment.captureEnvironment()
        let release = try await metadata.latestStableRelease()
        try request.validateForExecution(environment: evidence, release: release)
    }

    private func validateArtifact(
        _ artifact: RuntimeDownloadedArtifact,
        expected: AppleOfficialInstallerAsset
    ) throws {
        guard artifact.sizeBytes == expected.sizeBytes,
              actualFileSize(artifact.fileURL) == expected.sizeBytes else {
            throw RuntimeUpdateFailure.artifactSizeMismatch
        }
        let digest = try fileSHA256(artifact.fileURL)
        guard digest == expected.sha256 else {
            throw RuntimeUpdateFailure.digestMismatch
        }
    }

    private func postUpdateVerification(
        for request: RuntimeUpdateRequest
    ) async -> RuntimeUpdateVerification {
        do {
            let observation = try await environment.observePostUpdate(target: request.release.version)
            return classify(observation, target: request.release.version)
        } catch let failure as RuntimeUpdateFailure {
            return .outcomeUnknown(failure)
        } catch {
            return .outcomeUnknown(.verificationFailed)
        }
    }

    private func classify(
        _ observation: RuntimePostUpdateObservation,
        target: AppleContainerVersion
    ) -> RuntimeUpdateVerification {
        let cliMatches = observation.environment.discovery.installedVersion == target
        let receiptMatches = observation.environment.receipt?.version == target
        if cliMatches, receiptMatches, observation.cliSmokeSucceeded {
            return .verified(observation)
        }
        if cliMatches != receiptMatches {
            return .partialUpdate(observation)
        }
        return .executedUnconfirmed(observation, .verificationFailed)
    }

    private func actualFileSize(_ fileURL: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    private func fileSHA256(_ fileURL: URL) throws -> String {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: fileURL)
        } catch {
            throw RuntimeUpdateFailure.downloadFailed
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            while let data = try handle.read(upToCount: 1 * 1_024 * 1_024), !data.isEmpty {
                hasher.update(data: data)
            }
        } catch {
            throw RuntimeUpdateFailure.downloadFailed
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

private extension LocalRuntimeDiscoverySnapshot {
    var installedVersion: AppleContainerVersion? {
        guard case .installed(let info) = versionState else { return nil }
        return info.version
    }
}
