import Foundation

extension RemoteDockerCoordinator {
    func mutate(
        request: RemoteDockerMutationRequest,
        verificationSampledAt: Date = Date(),
        unsavedPassphrase: Data? = nil
    ) async throws -> RemoteDockerMutationOutcome {
        guard activeRequestIDs.insert(request.id).inserted else {
            throw RemoteDockerFailure.invalidRequest
        }
        activeCapabilities[request.id] = request.capabilityVersion
        defer { finish(request.id) }
        return try await performMutation(
            request: request,
            expectedImpact: nil,
            verificationSampledAt: verificationSampledAt,
            unsavedPassphrase: unsavedPassphrase
        )
    }

    func performMutation(
        request: RemoteDockerMutationRequest,
        expectedImpact: RemoteDockerMutationImpact?,
        verificationSampledAt: Date,
        unsavedPassphrase: Data?
    ) async throws -> RemoteDockerMutationOutcome {
        let snapshot = try currentSnapshot(for: request)
        try validateIdentity(request.action, snapshot: snapshot)
        let context = try await loadContext(
            host: request.host,
            unsavedPassphrase: unsavedPassphrase
        )
        try await store.appendAudit(RemoteDockerAudit.start(request))

        let remoteResult: RemoteDockerMutationRemoteResult?
        let verification: RemoteDockerMutationVerification
        do {
            remoteResult = try await executor.execute(
                request: request,
                credential: context.0,
                unsavedPassphrase: unsavedPassphrase,
                knownHost: context.1
            )
            verification = await verifyAfterMutation(
                request: request,
                remoteExitStatus: remoteResult?.exitStatus,
                context: context,
                sampledAt: verificationSampledAt,
                unsavedPassphrase: unsavedPassphrase,
                expectedImpact: expectedImpact,
                unknownFailure: nil
            )
        } catch let executionFailure as RemoteDockerMutationExecutionFailure {
            remoteResult = nil
            switch executionFailure.dispatchState {
            case .notDispatched:
                verification = .notDispatched(executionFailure.failure)
            case .outcomeUnknown:
                verification = await verifyAfterMutation(
                    request: request,
                    remoteExitStatus: nil,
                    context: context,
                    sampledAt: verificationSampledAt,
                    unsavedPassphrase: unsavedPassphrase,
                    expectedImpact: expectedImpact,
                    unknownFailure: executionFailure.failure
                )
            }
        } catch let failure as RemoteDockerFailure {
            remoteResult = nil
            verification = .notDispatched(failure)
        } catch is CancellationError {
            remoteResult = nil
            verification = await verifyAfterMutation(
                request: request,
                remoteExitStatus: nil,
                context: context,
                sampledAt: verificationSampledAt,
                unsavedPassphrase: unsavedPassphrase,
                expectedImpact: expectedImpact,
                unknownFailure: .ssh(.operationCancelled)
            )
        } catch let error as CapsuleError {
            remoteResult = nil
            verification = .notDispatched(.ssh(error))
        } catch {
            remoteResult = nil
            verification = await verifyAfterMutation(
                request: request,
                remoteExitStatus: nil,
                context: context,
                sampledAt: verificationSampledAt,
                unsavedPassphrase: unsavedPassphrase,
                expectedImpact: expectedImpact,
                unknownFailure: .ssh(.connectionFailed(.transport))
            )
        }

        let auditFailed: Bool
        do {
            try await store.appendAudit(
                RemoteDockerAudit.terminal(
                    request,
                    result: remoteResult,
                    verification: verification
                )
            )
            auditFailed = false
        } catch {
            auditFailed = true
        }
        return RemoteDockerMutationOutcome(
            requestID: request.id,
            hostID: request.hostID,
            remoteResult: remoteResult,
            verification: verification,
            auditPersistenceFailed: auditFailed
        )
    }

    private func verifyAfterMutation(
        request: RemoteDockerMutationRequest,
        remoteExitStatus: Int?,
        context: (CredentialSecret, KnownHostRecord?),
        sampledAt: Date,
        unsavedPassphrase: Data?,
        expectedImpact: RemoteDockerMutationImpact?,
        unknownFailure: RemoteDockerFailure?
    ) async -> RemoteDockerMutationVerification {
        do {
            let refresh = try RemoteDockerRefreshRequest(
                id: request.id,
                host: request.host,
                sampledAt: sampledAt,
                timeoutSeconds: request.timeoutSeconds
            )
            let snapshot = try await sample(
                request: refresh,
                context: context,
                unsavedPassphrase: unsavedPassphrase
            )
            states[request.hostID] = .success(
                snapshot,
                lastAttemptedAt: sampledAt
            )
            if let unknownFailure {
                return .outcomeUnknown(
                    refresh: snapshot,
                    failure: unknownFailure
                )
            }
            guard request.action.isVerified(
                by: snapshot,
                remoteExitStatus: remoteExitStatus,
                expectedImpact: expectedImpact
            ) else {
                return .executedUnconfirmed(.postActionVerificationFailed)
            }
            return .verified(snapshot)
        } catch let failure as RemoteDockerFailure {
            states[request.hostID] = .failure(
                lastSuccess: states[request.hostID]?.lastSuccess,
                attemptedAt: sampledAt,
                capabilityVersion: activeCapabilities[request.id]
                    ?? request.capabilityVersion,
                failure: failure
            )
            return verificationFailure(failure, unknownFailure: unknownFailure)
        } catch is CancellationError {
            return verificationFailure(
                .ssh(.operationCancelled),
                unknownFailure: unknownFailure
            )
        } catch let error as CapsuleError {
            return verificationFailure(
                .ssh(error),
                unknownFailure: unknownFailure
            )
        } catch {
            return verificationFailure(
                .ssh(.connectionFailed(.transport)),
                unknownFailure: unknownFailure
            )
        }
    }

    private func verificationFailure(
        _ failure: RemoteDockerFailure,
        unknownFailure: RemoteDockerFailure?
    ) -> RemoteDockerMutationVerification {
        guard let unknownFailure else {
            return .executedUnconfirmed(failure)
        }
        return .outcomeUnknown(refresh: nil, failure: unknownFailure)
    }

    private func currentSnapshot(
        for request: RemoteDockerMutationRequest
    ) throws -> RemoteDockerSnapshot {
        guard let snapshot = states[request.hostID]?.lastSuccess,
              snapshot.sampledAt == request.baselineSampledAt,
              snapshot.capabilityVersion == request.capabilityVersion else {
            throw RemoteDockerFailure.requestStale
        }
        return snapshot
    }

    private func validateIdentity(
        _ action: RemoteDockerMutationAction,
        snapshot: RemoteDockerSnapshot
    ) throws {
        switch action {
        case .containerStart(let identity),
             .containerStop(let identity, _),
             .containerRestart(let identity, _),
             .containerKill(let identity, _),
             .containerRemove(let identity, _, _),
             .containerExec(let identity, _, _):
            guard snapshot.containers.contains(where: { $0.id == identity.id })
            else { throw RemoteDockerFailure.requestStale }
        case .imageTag(let identity, _),
             .imageRemove(let identity, _, _):
            guard snapshot.images.contains(where: {
                $0.id == identity.id
                    && $0.identity.reference == identity.reference
            })
            else { throw RemoteDockerFailure.requestStale }
        case .composePull(let project, _),
             .composeUp(let project, _, _, _),
             .composeDown(let project, _, _),
             .composeStart(let project, _),
             .composeStop(let project, _, _),
             .composeRestart(let project, _, _),
             .composeLogs(let project, _, _):
            guard snapshot.composeProjects.contains(where: {
                $0.name == project.name && $0.configFiles == project.configFiles
            }) else { throw RemoteDockerFailure.requestStale }
        case .imagePull, .imagePrune:
            break
        }
    }
}

extension RemoteDockerMutationAction {
    func isVerified(
        by snapshot: RemoteDockerSnapshot,
        remoteExitStatus: Int?,
        expectedImpact: RemoteDockerMutationImpact?
    ) -> Bool {
        switch self {
        case .containerStart(let identity),
             .containerRestart(let identity, _):
            return snapshot.containers.contains {
                $0.id == identity.id && $0.state == "running"
            }
        case .containerStop(let identity, _),
             .containerKill(let identity, _):
            return snapshot.containers.contains {
                $0.id == identity.id && $0.state != "running"
            }
        case .containerRemove(let identity, _, _):
            return !snapshot.containers.contains { $0.id == identity.id }
        case .containerExec(let identity, _, _):
            return remoteExitStatus == 0
                && snapshot.containers.contains { $0.id == identity.id }
        case .imagePull(let reference):
            return verifiesPull(reference, snapshot.images)
        case .imageTag(_, let target):
            return snapshot.images.contains { $0.identity.reference == target }
        case .imageRemove(let identity, _, _):
            return !snapshot.images.contains {
                $0.identity.reference == identity.reference
            }
        case .imagePrune:
            guard let candidates = expectedImpact?.targets,
                  expectedImpact?.hostID == snapshot.hostID else {
                return false
            }
            let remaining = Set(snapshot.images.map(\.id))
            return candidates.allSatisfy { !remaining.contains($0.id) }
        case .composePull(let project, _),
             .composeLogs(let project, _, _):
            return remoteExitStatus == 0
                && snapshot.composeProjects.contains { $0.name == project.name }
        case .composeUp(let project, let services, _, _),
             .composeStart(let project, let services),
             .composeRestart(let project, let services, _):
            let containers = composeContainers(
                snapshot,
                project: project.name,
                services: services
            )
            return covers(services, containers)
                && containers.allSatisfy { $0.state == "running" }
        case .composeStop(let project, let services, _):
            let containers = composeContainers(
                snapshot,
                project: project.name,
                services: services
            )
            return covers(services, containers)
                && containers.allSatisfy { $0.state != "running" }
        case .composeDown(let project, _, _):
            return !snapshot.composeProjects.contains { $0.name == project.name }
                && !snapshot.composeContainers.contains {
                    $0.composeProject == project.name
                }
        }
    }

    private func composeContainers(
        _ snapshot: RemoteDockerSnapshot,
        project: String,
        services: [String]
    ) -> [RemoteDockerContainer] {
        snapshot.composeContainers.filter { container in
            guard container.composeProject == project else { return false }
            return services.isEmpty
                || services.contains(container.composeService ?? "")
        }
    }

    private func covers(
        _ services: [String],
        _ containers: [RemoteDockerContainer]
    ) -> Bool {
        guard !containers.isEmpty else { return false }
        guard !services.isEmpty else { return true }
        let actual = Set(containers.compactMap(\.composeService))
        return Set(services).isSubset(of: actual)
    }

    private func verifiesPull(
        _ reference: String,
        _ images: [RemoteDockerImage]
    ) -> Bool {
        if let separator = reference.lastIndex(of: "@") {
            let repository = String(reference[..<separator])
            let digest = String(reference[reference.index(after: separator)...])
            return images.contains {
                $0.repository == repository && $0.digest == digest
            }
        }
        let finalComponent = reference.split(separator: "/").last ?? ""
        let expected = finalComponent.contains(":")
            ? reference : "\(reference):latest"
        return images.contains { $0.identity.reference == expected }
    }
}
