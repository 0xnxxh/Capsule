import Foundation

func localRuntimeImagePreview(
    _ request: LocalRuntimeImageActionRequest,
    adapter: AppleContainerImageActionAdapter
) throws -> LocalRuntimeActionCommandPreview {
    let process = request.action.requiresStreaming
        ? try adapter.renderStreaming(request).base
        : try adapter.renderOneShot(request)
    return LocalRuntimeActionCommandPreview(
        executableURL: process.executableURL,
        arguments: process.arguments
    )
}

func localRuntimeImagePostTruthSatisfied(
    plan: LocalRuntimeImageActionPlan,
    inventory: LocalRuntimeResourceInventory,
    pruneTruth: any LocalRuntimeImagePruneTruthProviding
) throws -> Bool {
    if case .prune = plan.request.action {
        return try !pruneTruth.contains(
            binding: inventory.binding,
            targets: plan.impact.targets
        )
    }
    return plan.request.action.isVerified(
        inventory: inventory,
        impact: plan.impact
    )
}

func localRuntimeInfrastructureImage(_ reference: String) -> Bool {
    reference.hasPrefix("ghcr.io/apple/container-builder-shim/")
        || reference.hasPrefix("ghcr.io/apple/containerization/vminit:")
        || reference.hasPrefix("vminit:")
}

extension LocalRuntimeResourceSnapshot {
    func requireAvailable() throws -> [Value] {
        guard availability == .available else {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
        return values
    }
}

extension LocalRuntimeImageAction {
    var risk: LocalRuntimeActionImpactRisk {
        switch self {
        case .delete, .prune: .elevated
        default: .standard
        }
    }

    var force: Bool {
        if case .delete(_, let value) = self { return value }
        return false
    }

    var irreversible: Bool {
        switch self {
        case .delete, .prune: true
        default: false
        }
    }

    var guidance: String {
        switch self {
        case .pull: "Delete the pulled image if it is no longer needed."
        case .build: "Delete the built image or rebuild from the same context."
        case .tag: "Delete the new tag to remove the additional reference."
        case .push: "A pushed remote reference cannot be rolled back by Capsule."
        case .delete: "Pull or rebuild the image to restore local content."
        case .prune: "Pruned local image content must be pulled or rebuilt."
        }
    }

    var auditLabel: String {
        switch self {
        case .pull: "imagePull"
        case .build: "imageBuild"
        case .tag: "imageTag"
        case .push: "imagePush"
        case .delete: "imageDelete"
        case .prune: "imagePrune"
        }
    }

    func target(images: [LocalImageSummary]) -> LocalImageSummary? {
        switch self {
        case .tag(let identity, _), .push(let identity, _), .delete(let identity, _):
            images.first {
                $0.reference == identity.reference && $0.digest == identity.digest
            }
        default: nil
        }
    }

    func prospectiveTargets(
        images: [LocalImageSummary],
        containers: [LocalContainerSummary],
        pruneTargets: [LocalRuntimeActionImpactObject]
    ) -> [LocalRuntimeActionImpactObject] {
        _ = images
        _ = containers
        switch self {
        case .pull(let reference, _, _):
            return [.init(kind: .image, id: reference.rawValue, state: "absent")]
        case .build(_, let tag, _, _), .tag(_, let tag):
            return [.init(kind: .image, id: tag.rawValue, state: "absent")]
        case .prune:
            return pruneTargets
        case .push(let identity, _), .delete(let identity, _):
            return [.init(
                kind: .image,
                id: identity.reference.rawValue,
                state: identity.digest
            )]
        }
    }

    func isVerified(
        inventory: LocalRuntimeResourceInventory,
        impact: LocalRuntimeActionImpact
    ) -> Bool {
        guard inventory.images.availability == .available else { return false }
        switch self {
        case .pull(let reference, _, _), .build(_, let reference, _, _):
            return inventory.images.values.contains { $0.reference == reference }
        case .tag(let identity, let target):
            return inventory.images.values.contains {
                $0.reference == target && $0.digest == identity.digest
            }
        case .push:
            return false
        case .delete(let identity, _):
            return !inventory.images.values.contains {
                $0.reference == identity.reference && $0.digest == identity.digest
            }
        case .prune:
            return pruneVerified(inventory: inventory, impact: impact)
        }
    }

    private func pruneVerified(
        inventory: LocalRuntimeResourceInventory,
        impact: LocalRuntimeActionImpact
    ) -> Bool {
        let current = Set(inventory.images.values.map {
            "\($0.reference.rawValue)|\($0.digest)"
        })
        return impact.targets.allSatisfy {
            !current.contains("\($0.id)|\($0.state)")
        }
    }
}

extension LocalRuntimeActionImpact {
    func matchesCurrent(_ other: Self) -> Bool {
        binding == other.binding
            && risk == other.risk
            && targets == other.targets
            && dependencies == other.dependencies
            && running == other.running
            && inUse == other.inUse
            && force == other.force
            && irreversible == other.irreversible
            && dataLossRisk == other.dataLossRisk
    }
}

enum ImageAuditPhase { case prepared, confirmed, blocked, started }

func imageAudit(
    _ phase: ImageAuditPhase,
    plan: LocalRuntimeImageActionPlan,
    failure: LocalRuntimeActionFailure? = nil
) -> AuditRecord {
    let kind: AuditKind = switch phase {
    case .prepared: .localRuntimeMutationPrepared
    case .confirmed: .localRuntimeMutationConfirmed
    case .blocked: .localRuntimeMutationBlocked
    case .started: .localRuntimeMutationStarted
    }
    var details = [
        "planID": plan.id.uuidString,
        "requestID": plan.request.id.uuidString,
        "action": plan.request.action.auditLabel,
        "affectedCount": String(plan.impact.affectedCount)
    ]
    if let failure { details["failureCode"] = failure.auditCode }
    return AuditRecord(
        kind: kind,
        outcome: phase == .blocked ? .blocked : .success,
        summary: "Local image mutation",
        details: details
    )
}

func imageTerminalAudit(
    _ outcome: LocalRuntimeImageActionOutcome,
    plan: LocalRuntimeImageActionPlan
) -> AuditRecord {
    let verified: Bool
    if case .verified = outcome.verification { verified = true } else { verified = false }
    var details = [
        "planID": plan.id.uuidString,
        "requestID": outcome.requestID.uuidString,
        "action": plan.request.action.auditLabel,
        "verification": outcome.verification.auditLabel
    ]
    if let result = outcome.processResult {
        details["exitStatus"] = String(result.terminationStatus)
        details["truncatedStreams"] = result.truncatedStreams
            .map(\.rawValue).sorted().joined(separator: ",")
    }
    return AuditRecord(
        kind: verified
            ? .localRuntimeMutationSucceeded
            : .localRuntimeMutationFailed,
        outcome: verified ? .success : .failure,
        summary: "Local image mutation",
        details: details
    )
}
