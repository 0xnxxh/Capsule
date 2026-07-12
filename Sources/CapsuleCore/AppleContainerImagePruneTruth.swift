import Foundation

public protocol LocalRuntimeImagePruneTruthProviding: Sendable {
    func targets(
        binding: AppleContainerRuntimeBinding,
        allUnused: Bool,
        containers: [LocalContainerSummary]
    ) throws -> [LocalRuntimeActionImpactObject]
    func contains(
        binding: AppleContainerRuntimeBinding,
        targets: [LocalRuntimeActionImpactObject]
    ) throws -> Bool
}

public struct SystemLocalRuntimeImagePruneTruthProvider:
    LocalRuntimeImagePruneTruthProviding
{
    public init() {}

    public func targets(
        binding: AppleContainerRuntimeBinding,
        allUnused: Bool,
        containers: [LocalContainerSummary]
    ) throws -> [LocalRuntimeActionImpactObject] {
        do {
            guard binding.service.state == .running,
                  let appRoot = binding.service.appRoot else {
                throw LocalRuntimeActionFailure.impactUnavailable
            }
            let state = try JSONDecoder().decode(
                [String: StateEntry].self,
                from: Data(contentsOf: appRoot.appendingPathComponent("state.json"))
            )
            let inUse = Set(containers.map(\.imageReference))
            return state.filter { reference, _ in
                allUnused
                    ? !inUse.contains(reference)
                    : !Self.hasTag(reference)
            }.map { reference, entry in
                LocalRuntimeActionImpactObject(
                    kind: .image,
                    id: reference,
                    state: entry.digest
                )
            }.sorted { ($0.id, $0.state) < ($1.id, $1.state) }
        } catch let failure as LocalRuntimeActionFailure {
            throw failure
        } catch {
            throw LocalRuntimeActionFailure.impactUnavailable
        }
    }

    public func contains(
        binding: AppleContainerRuntimeBinding,
        targets: [LocalRuntimeActionImpactObject]
    ) throws -> Bool {
        do {
            guard let appRoot = binding.service.appRoot else {
                throw LocalRuntimeActionFailure.truthUnavailable
            }
            let state = try JSONDecoder().decode(
                [String: StateEntry].self,
                from: Data(contentsOf: appRoot.appendingPathComponent("state.json"))
            )
            return targets.contains { target in
                state[target.id]?.digest == target.state
            }
        } catch let failure as LocalRuntimeActionFailure {
            throw failure
        } catch {
            throw LocalRuntimeActionFailure.truthUnavailable
        }
    }

    private static func hasTag(_ reference: String) -> Bool {
        let tail = reference.split(separator: "/").last.map(String.init) ?? reference
        return tail.lastIndex(of: ":") != nil
    }

    private struct StateEntry: Decodable {
        let digest: String
    }
}
