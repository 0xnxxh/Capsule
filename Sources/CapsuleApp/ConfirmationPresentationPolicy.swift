import CapsuleCore

enum ConfirmationPresentationPolicy {
    static func requiresTargetIdentity(
        irreversible: Bool,
        dataLossRisk: Bool
    ) -> Bool {
        irreversible || dataLossRisk
    }

    static func targetIdentity(
        for impact: RemoteDockerMutationImpact
    ) -> String? {
        guard requiresTargetIdentity(
            irreversible: impact.irreversible,
            dataLossRisk: impact.dataLossRisk
        ) else { return nil }
        return impact.targets.first?.name
    }

    static func targetIdentity(
        for impact: LocalRuntimeActionImpact
    ) -> String? {
        guard requiresTargetIdentity(
            irreversible: impact.irreversible,
            dataLossRisk: impact.dataLossRisk
        ) else { return nil }
        return impact.targets.first?.id
    }

    static func targetIdentityMatches(
        required: Bool,
        expected: String?,
        actual: String
    ) -> Bool {
        guard required else { return true }
        guard let expected, !expected.isEmpty else { return false }
        return actual == expected
    }
}
