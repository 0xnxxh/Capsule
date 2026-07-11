import Foundation

public protocol RemoteDockerMetadataStoring: Sendable {
    func currentDocument() async -> MetadataDocument
    func knownHost(for hostID: UUID) async -> KnownHostRecord?
    func appendAudit(_ record: AuditRecord) async throws
}

extension MetadataStore: RemoteDockerMetadataStoring {}

public actor RemoteDockerCoordinator {
    let store: any RemoteDockerMetadataStoring
    let vault: EncryptedCredentialVault
    let executor: any RemoteDockerExecuting
    var states: [UUID: RemoteDockerRuntimeState] = [:]
    var activeRequestIDs: Set<UUID> = []
    var activeCapabilities: [UUID: RemoteDockerCapabilityVersion] = [:]
    private var completionWaiters: [UUID: [CheckedContinuation<Void, Never>]] = [:]

    public init(
        store: any RemoteDockerMetadataStoring,
        vault: EncryptedCredentialVault,
        executor: any RemoteDockerExecuting
    ) {
        self.store = store
        self.vault = vault
        self.executor = executor
    }

    public func refresh(
        request: RemoteDockerRefreshRequest,
        unsavedPassphrase: Data? = nil
    ) async throws -> RemoteDockerRefreshOutcome {
        guard activeRequestIDs.insert(request.id).inserted else {
            throw RemoteDockerFailure.invalidRequest
        }
        activeCapabilities[request.id] = .undetected
        defer { finish(request.id) }

        let context = try await loadContext(
            request: request,
            unsavedPassphrase: unsavedPassphrase
        )
        try await store.appendAudit(
            RemoteDockerAudit.start(request)
        )

        let newState: RemoteDockerRuntimeState
        let terminalFailure: RemoteDockerFailure?
        do {
            let snapshot = try await sample(
                request: request,
                context: context,
                unsavedPassphrase: unsavedPassphrase
            )
            newState = .success(
                snapshot,
                lastAttemptedAt: request.sampledAt
            )
            states[request.host.id] = newState
            terminalFailure = nil
        } catch let failure as RemoteDockerFailure {
            terminalFailure = failure
            if failure == .ssh(.operationCancelled) {
                newState = states[request.host.id] ?? .neverRefreshed
            } else {
                newState = .failure(
                    lastSuccess: states[request.host.id]?.lastSuccess,
                    attemptedAt: request.sampledAt,
                    capabilityVersion: activeCapabilities[request.id]
                        ?? .undetected,
                    failure: failure
                )
                states[request.host.id] = newState
            }
        } catch is CancellationError {
            terminalFailure = .ssh(.operationCancelled)
            newState = states[request.host.id] ?? .neverRefreshed
        } catch let error as CapsuleError {
            let failure = RemoteDockerFailure.ssh(error)
            terminalFailure = failure
            newState = .failure(
                lastSuccess: states[request.host.id]?.lastSuccess,
                attemptedAt: request.sampledAt,
                capabilityVersion: activeCapabilities[request.id] ?? .undetected,
                failure: failure
            )
            states[request.host.id] = newState
        }

        let auditFailed: Bool
        do {
            try await store.appendAudit(
                RemoteDockerAudit.terminal(
                    request,
                    state: newState,
                    terminalFailure: terminalFailure
                )
            )
            auditFailed = false
        } catch {
            auditFailed = true
        }
        return RemoteDockerRefreshOutcome(
            requestID: request.id,
            hostID: request.host.id,
            sampledAt: request.sampledAt,
            capabilityVersion: activeCapabilities[request.id]
                ?? newState.capabilityVersion,
            state: newState,
            terminalFailure: terminalFailure,
            auditPersistenceFailed: auditFailed
        )
    }

    public func state(for hostID: UUID) -> RemoteDockerRuntimeState {
        states[hostID] ?? .neverRefreshed
    }

    public func read(
        request: RemoteDockerReadRequest,
        unsavedPassphrase: Data? = nil
    ) async throws -> RemoteDockerReadOutcome {
        guard request.operation.isOnDemand else {
            throw RemoteDockerFailure.invalidRequest
        }
        guard activeRequestIDs.insert(request.id).inserted else {
            throw RemoteDockerFailure.invalidRequest
        }
        defer { finish(request.id) }
        let snapshot = try currentSnapshot(for: request)
        try validateIdentity(request.operation, snapshot: snapshot)
        let context = try await loadContext(
            host: request.host,
            unsavedPassphrase: unsavedPassphrase
        )
        try await store.appendAudit(RemoteDockerAudit.start(request))
        let terminal: RemoteDockerReadTerminalOutcome
        do {
            terminal = .succeeded(
                try await executor.execute(
                    request: request,
                    credential: context.0,
                    unsavedPassphrase: unsavedPassphrase,
                    knownHost: context.1
                )
            )
        } catch let failure as RemoteDockerFailure {
            terminal = .failed(failure)
        } catch is CancellationError {
            terminal = .failed(.ssh(.operationCancelled))
        } catch let error as CapsuleError {
            terminal = .failed(.ssh(error))
        }
        let auditFailed: Bool
        do {
            try await store.appendAudit(RemoteDockerAudit.terminal(request, terminal))
            auditFailed = false
        } catch {
            auditFailed = true
        }
        return RemoteDockerReadOutcome(
            requestID: request.id,
            hostID: request.hostID,
            sampledAt: request.sampledAt,
            capabilityVersion: request.capabilityVersion,
            terminal: terminal,
            auditPersistenceFailed: auditFailed
        )
    }

    public func cancel(requestID: UUID) async {
        guard activeRequestIDs.contains(requestID) else { return }
        await executor.cancel(requestID: requestID)
        await waitForCompletion(requestID)
    }

    public func cancelAll() async {
        let requestIDs = activeRequestIDs
        await executor.cancelAll()
        for requestID in requestIDs {
            await waitForCompletion(requestID)
        }
    }

    public func activity() async -> RemoteDockerActivity {
        await executor.activity()
    }

    func sample(
        request: RemoteDockerRefreshRequest,
        context: (CredentialSecret, KnownHostRecord?),
        unsavedPassphrase: Data?
    ) async throws -> RemoteDockerSnapshot {
        var capability = RemoteDockerCapabilityVersion.undetected
        capability = try await execute(
            .dockerClientVersion,
            request,
            capability,
            context,
            unsavedPassphrase
        ).capabilityVersion
        capability = try await execute(
            .dockerServerVersion,
            request,
            capability,
            context,
            unsavedPassphrase
        ).capabilityVersion

        for value in RemoteDockerCapability.allCases
            where !value.isCompose && !value.isMutation {
            capability = try await execute(
                .capabilityProbe(value),
                request,
                capability,
                context,
                unsavedPassphrase
            ).capabilityVersion
        }
        for value in RemoteDockerCapability.allCases
            where !value.isCompose && value.isMutation {
            capability = try await probeOptionalCapability(
                value,
                request,
                capability,
                context,
                unsavedPassphrase
            )
        }

        let composeAvailability: RemoteDockerSnapshot.ComposeAvailability
        do {
            capability = try await execute(
                .composeVersion,
                request,
                capability,
                context,
                unsavedPassphrase
            ).capabilityVersion
            for value in RemoteDockerCapability.allCases
                where value.isCompose && !value.isMutation {
                capability = try await execute(
                    .capabilityProbe(value),
                    request,
                    capability,
                    context,
                    unsavedPassphrase
                ).capabilityVersion
            }
            for value in RemoteDockerCapability.allCases
                where value.isCompose && value.isMutation {
                capability = try await probeOptionalCapability(
                    value,
                    request,
                    capability,
                    context,
                    unsavedPassphrase
                )
            }
            guard let version = capability.compose else {
                throw RemoteDockerFailure.parserFailure(.discovery)
            }
            composeAvailability = .available(version)
        } catch let failure as RemoteDockerFailure where failure == .composeUnavailable
                || failure == .unsupportedVersion
                || failure == .unsupportedOutput {
            composeAvailability = .unavailable(failure)
        }

        let imagesResult = try await execute(
            .listImages,
            request,
            capability,
            context,
            unsavedPassphrase
        )
        guard case .images(let images) = imagesResult.payload else {
            throw RemoteDockerFailure.requestMismatch
        }
        let containersResult = try await execute(
            .listContainers,
            request,
            capability,
            context,
            unsavedPassphrase
        )
        guard case .containers(let containers) = containersResult.payload else {
            throw RemoteDockerFailure.requestMismatch
        }
        let statsResult = try await execute(
            .listStats,
            request,
            capability,
            context,
            unsavedPassphrase
        )
        guard case .stats(let stats) = statsResult.payload else {
            throw RemoteDockerFailure.requestMismatch
        }
        let projects: [RemoteDockerComposeProject]
        var composeContainers: [RemoteDockerContainer] = []
        switch composeAvailability {
        case .available:
            let result = try await execute(
                .listComposeProjects,
                request,
                capability,
                context,
                unsavedPassphrase
            )
            guard case .composeProjects(let values) = result.payload else {
                throw RemoteDockerFailure.requestMismatch
            }
            projects = values
            for project in projects {
                let result = try await execute(
                    .composeContainers(project.identity),
                    request,
                    capability,
                    context,
                    unsavedPassphrase
                )
                guard case .composeContainers(let containers) = result.payload else {
                    throw RemoteDockerFailure.requestMismatch
                }
                composeContainers.append(contentsOf: containers)
            }
        case .unavailable:
            projects = []
        }
        let composeServices = Self.composeServices(
            containers: composeContainers,
            capability: capability,
            sampledAt: request.sampledAt,
            hostID: request.host.id
        )
        return RemoteDockerSnapshot(
            hostID: request.host.id,
            sampledAt: request.sampledAt,
            capabilityVersion: capability,
            images: images,
            containers: containers,
            stats: stats,
            composeProjects: projects,
            composeServices: composeServices,
            composeContainers: composeContainers,
            composeAvailability: composeAvailability
        )
    }

    func execute(
        _ operation: RemoteDockerReadOperation,
        _ root: RemoteDockerRefreshRequest,
        _ capability: RemoteDockerCapabilityVersion,
        _ context: (CredentialSecret, KnownHostRecord?),
        _ passphrase: Data?
    ) async throws -> RemoteDockerReadResult {
        try Task.checkCancellation()
        let request = try RemoteDockerReadRequest(
            id: root.id,
            host: root.host,
            operation: operation,
            capabilityVersion: capability,
            sampledAt: root.sampledAt,
            timeoutSeconds: root.timeoutSeconds
        )
        let result = try await executor.execute(
            request: request,
            credential: context.0,
            unsavedPassphrase: passphrase,
            knownHost: context.1
        )
        guard result.requestID == root.id,
              result.hostID == root.host.id,
              result.sampledAt == root.sampledAt else {
            throw RemoteDockerFailure.requestMismatch
        }
        activeCapabilities[root.id] = result.capabilityVersion
        return result
        }
    func loadContext(
        request: RemoteDockerRefreshRequest,
        unsavedPassphrase: Data?
    ) async throws -> (CredentialSecret, KnownHostRecord?) {
        try await loadContext(
            host: request.host,
            unsavedPassphrase: unsavedPassphrase
        )
        }
    func loadContext(
        host requestedHost: Host,
        unsavedPassphrase: Data?
    ) async throws -> (CredentialSecret, KnownHostRecord?) {
        let document = await store.currentDocument()
        guard let host = document.hosts.first(where: { $0.id == requestedHost.id }),
              host == requestedHost else {
            throw RemoteDockerFailure.requestStale
        }
        guard let reference = document.credentialReferences.first(where: {
            $0.id == host.credentialReferenceID
        }) else {
            throw RemoteDockerFailure.ssh(.missingCredentialReference)
        }
        let credential = try await vault.credential(id: reference.vaultEntryID)
        if case .privateKey(_, let savedPassphrase) = credential,
           reference.kind == .privateKeyWithPassphrase,
           savedPassphrase == nil,
           unsavedPassphrase == nil {
            throw RemoteDockerFailure.ssh(.credentialPassphraseRequired)
        }
        return (credential, await store.knownHost(for: host.id))
    }

    private func waitForCompletion(_ requestID: UUID) async {
        guard activeRequestIDs.contains(requestID) else { return }
        await withCheckedContinuation {
            completionWaiters[requestID, default: []].append($0)
        }
    }

    func finish(_ requestID: UUID) {
        activeRequestIDs.remove(requestID)
        activeCapabilities.removeValue(forKey: requestID)
        let waiters = completionWaiters.removeValue(forKey: requestID) ?? []
        waiters.forEach { $0.resume() }
    }

    private static func composeServices(
        containers: [RemoteDockerContainer],
        capability: RemoteDockerCapabilityVersion,
        sampledAt: Date,
        hostID: UUID
    ) -> [RemoteDockerComposeService] {
        let grouped = Dictionary(grouping: containers) { container in
            [container.composeProject ?? "", container.composeService ?? ""]
        }
        return grouped.compactMap { key, values in
            guard key.count == 2, !key[0].isEmpty, !key[1].isEmpty else {
                return nil
            }
            return RemoteDockerComposeService(
                hostID: hostID,
                sampledAt: sampledAt,
                capabilityVersion: capability,
                projectName: key[0],
                name: key[1],
                containerIDs: values.map(\.id).sorted()
            )
        }.sorted {
            ($0.projectName, $0.name) < ($1.projectName, $1.name)
        }
    }

    private func currentSnapshot(
        for request: RemoteDockerReadRequest
    ) throws -> RemoteDockerSnapshot {
        guard let snapshot = states[request.hostID]?.lastSuccess,
              snapshot.capabilityVersion == request.capabilityVersion else {
            throw RemoteDockerFailure.requestStale
        }
        return snapshot
    }

    private func validateIdentity(
        _ operation: RemoteDockerReadOperation,
        snapshot: RemoteDockerSnapshot
    ) throws {
        switch operation {
        case .containerLogs(let identity, _),
             .containerInspect(let identity),
             .containerPorts(let identity):
            guard identity.hostID == snapshot.hostID,
                  identity.sampledAt == snapshot.sampledAt,
                  identity.capabilityVersion == snapshot.capabilityVersion else {
                throw RemoteDockerFailure.requestStale
            }
        case .composeContainers(let identity), .composeConfig(let identity):
            guard identity.hostID == snapshot.hostID,
                  identity.sampledAt == snapshot.sampledAt,
                  identity.capabilityVersion == snapshot.capabilityVersion else {
                throw RemoteDockerFailure.requestStale
            }
        default:
            throw RemoteDockerFailure.invalidRequest
        }
    }
}

private extension RemoteDockerReadOperation {
    var isOnDemand: Bool {
        switch self {
        case .containerLogs, .containerInspect, .containerPorts,
             .composeContainers, .composeConfig:
            true
        default:
            false
        }
    }
}
