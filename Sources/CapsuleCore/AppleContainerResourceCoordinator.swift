import Foundation

public actor AppleContainerResourceCoordinator {
    private let reader: any AppleContainerResourceReading
    private let environment: LocalProcessEnvironment
    private var current: LocalRuntimeResourceInventory?

    public init(
        reader: any AppleContainerResourceReading = AppleContainerService(),
        environment: LocalProcessEnvironment? = nil
    ) {
        self.reader = reader
        self.environment = environment ?? .empty
    }

    public func refresh(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date = Date(),
        timeoutSeconds: Double
    ) async -> LocalRuntimeResourceInventory {
        guard binding.service.state == .running else {
            var inventory = unavailableInventory(
                binding: binding,
                attemptedAt: sampledAt,
                reason: .serviceNotRunning
            )
            if let current {
                inventory = LocalRuntimeResourceInventory(
                    binding: binding,
                    attemptedAt: sampledAt,
                    containers: inventory.containers.retainingLastKnown(
                        from: current.containers
                    ),
                    images: inventory.images.retainingLastKnown(from: current.images)
                )
            }
            current = inventory
            return inventory
        }
        do {
            let containers = try await readContainers(
                binding: binding,
                sampledAt: sampledAt,
                timeoutSeconds: timeoutSeconds
            )
            let images = try await readImages(
                binding: binding,
                sampledAt: sampledAt,
                timeoutSeconds: timeoutSeconds
            )
            let inventory = LocalRuntimeResourceInventory(
                binding: binding,
                attemptedAt: sampledAt,
                containers: containers,
                images: images
            )
            current = inventory
            return inventory
        } catch let failure as AppleContainerFailure where failure.isCancellation {
            return current ?? unavailableInventory(
                binding: binding,
                attemptedAt: sampledAt,
                reason: .cancelled
            )
        } catch {
            let inventory = unavailableInventory(
                binding: binding,
                attemptedAt: sampledAt,
                reason: Self.reason(for: error)
            )
            current = inventory
            return inventory
        }
    }

    public func inventory() -> LocalRuntimeResourceInventory? { current }

    public func inspectContainer(
        _ identity: LocalContainerIdentity,
        sampledAt: Date = Date(),
        timeoutSeconds: Double
    ) async throws -> LocalContainerDetail {
        guard let current,
              current.binding == identity.binding,
              current.containers.provenance?.sampledAt == identity.sampledAt,
              current.containers.values.contains(where: { $0.id == identity.id }) else {
            throw AppleContainerFailure.invalidRequest
        }
        let request = try resourceRequest(
            binding: identity.binding,
            operation: .inspectContainer(identity),
            sampledAt: sampledAt,
            timeoutSeconds: timeoutSeconds
        )
        guard case .containerDetail(let detail) = try await reader.execute(request) else {
            throw AppleContainerFailure.parserFailure(.containerInspect)
        }
        return detail
    }

    public func inspectImage(
        _ identity: LocalImageIdentity,
        sampledAt: Date = Date(),
        timeoutSeconds: Double
    ) async throws -> LocalImageDetail {
        guard let current,
              current.binding == identity.binding,
              current.images.provenance?.sampledAt == identity.sampledAt,
              current.images.values.contains(where: {
                  $0.reference == identity.reference && $0.digest == identity.digest
              }) else {
            throw AppleContainerFailure.invalidRequest
        }
        let request = try resourceRequest(
            binding: identity.binding,
            operation: .inspectImage(identity),
            sampledAt: sampledAt,
            timeoutSeconds: timeoutSeconds
        )
        guard case .imageDetail(let detail) = try await reader.execute(request) else {
            throw AppleContainerFailure.parserFailure(.imageInspect)
        }
        return detail
    }

    public func cancelAll() async { await reader.cancelAll() }

    private func readContainers(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeResourceSnapshot<LocalContainerSummary> {
        do {
            let request = try resourceRequest(
                binding: binding,
                operation: .listContainers,
                sampledAt: sampledAt,
                timeoutSeconds: timeoutSeconds
            )
            guard case .containers(let snapshot) = try await reader.execute(request) else {
                throw AppleContainerFailure.parserFailure(.containerList)
            }
            return snapshot
        } catch let failure as AppleContainerFailure where failure.isCancellation {
            throw failure
        } catch {
            let snapshot = LocalRuntimeResourceSnapshot<LocalContainerSummary>.unavailable(
                Self.reason(for: error),
                attemptedAt: sampledAt,
                binding: binding
            )
            return current.map { snapshot.retainingLastKnown(from: $0.containers) } ?? snapshot
        }
    }

    private func readImages(
        binding: AppleContainerRuntimeBinding,
        sampledAt: Date,
        timeoutSeconds: Double
    ) async throws -> LocalRuntimeResourceSnapshot<LocalImageSummary> {
        do {
            let request = try resourceRequest(
                binding: binding,
                operation: .listImages,
                sampledAt: sampledAt,
                timeoutSeconds: timeoutSeconds
            )
            guard case .images(let snapshot) = try await reader.execute(request) else {
                throw AppleContainerFailure.parserFailure(.imageList)
            }
            return snapshot
        } catch let failure as AppleContainerFailure where failure.isCancellation {
            throw failure
        } catch {
            let snapshot = LocalRuntimeResourceSnapshot<LocalImageSummary>.unavailable(
                Self.reason(for: error),
                attemptedAt: sampledAt,
                binding: binding
            )
            return current.map { snapshot.retainingLastKnown(from: $0.images) } ?? snapshot
        }
    }

    private func resourceRequest(
        binding: AppleContainerRuntimeBinding,
        operation: AppleContainerResourceReadOperation,
        sampledAt: Date,
        timeoutSeconds: Double
    ) throws -> AppleContainerResourceReadRequest {
        try AppleContainerResourceReadRequest(
            executableURL: binding.binary.executableURL,
            binding: binding,
            operation: operation,
            environment: environment,
            sampledAt: sampledAt,
            timeoutSeconds: timeoutSeconds
        )
    }

    private func unavailableInventory(
        binding: AppleContainerRuntimeBinding,
        attemptedAt: Date,
        reason: LocalRuntimeResourceUnavailableReason
    ) -> LocalRuntimeResourceInventory {
        LocalRuntimeResourceInventory(
            binding: binding,
            attemptedAt: attemptedAt,
            containers: .unavailable(reason, attemptedAt: attemptedAt, binding: binding),
            images: .unavailable(reason, attemptedAt: attemptedAt, binding: binding)
        )
    }

    private static func reason(
        for error: Error
    ) -> LocalRuntimeResourceUnavailableReason {
        guard let failure = error as? AppleContainerFailure else {
            return .commandFailed
        }
        return switch failure {
        case .parserFailure: .parserFailure
        case .unsupportedCapability: .capabilityUnavailable
        case .serviceUnavailable: .serviceNotRunning
        case .localProcess(.cancelled): .cancelled
        default: .commandFailed
        }
    }
}

private extension AppleContainerFailure {
    var isCancellation: Bool { self == .localProcess(.cancelled) }
}
