import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

final class LocalRuntimeWorkbenchPresentationTests: XCTestCase {
    func testWorkbenchLayoutUsesOverlayInspectorBelowDesktopSplitWidth() {
        XCTAssertEqual(LocalRuntimeWorkbenchLayout(width: 899), .overlayInspector)
        XCTAssertEqual(LocalRuntimeWorkbenchLayout(width: 900), .splitInspector)
    }

    func testCPUUsagePresentsAsCumulativeDuration() {
        XCTAssertEqual(
            LocalRuntimeMetrics.cpuSeconds(usageMicroseconds: 150_000),
            0.15,
            accuracy: 0.001
        )
        XCTAssertEqual(
            LocalRuntimeMetrics.cpuSeconds(usageMicroseconds: 3_000_000),
            3,
            accuracy: 0.001
        )
    }

    func testVisualFixtureConfigurationSelectsLocalRuntimeThemeAndLanguage() {
        let fixture = VisualUIFixtureConfiguration(environment: [
            "CAPSULE_LOCAL_RUNTIME_UI_FIXTURE": "1",
            "CAPSULE_LOCAL_RUNTIME_UI_THEME": "light",
            "CAPSULE_LOCAL_RUNTIME_UI_LANGUAGE": "simplifiedChinese"
        ])

        XCTAssertEqual(fixture.kind, .localRuntime)
        XCTAssertEqual(fixture.appearance, .light)
        XCTAssertEqual(fixture.language, .simplifiedChinese)
    }

    func testResourceSelectionKeepsTypedDomainIdentity() throws {
        XCTAssertEqual(
            LocalRuntimeResourceSelection.container(
                try LocalContainerResourceID("api-gateway")
            ).id,
            "container:api-gateway"
        )
        XCTAssertEqual(
            LocalRuntimeResourceSelection.image(
                try LocalImageReference("capsule/api:2.8.4")
            ).id,
            "image:capsule/api:2.8.4"
        )
        XCTAssertEqual(
            LocalRuntimeResourceSelection.volume(
                try LocalVolumeResourceID("api-data")
            ).id,
            "volume:api-data"
        )
        XCTAssertEqual(
            LocalRuntimeResourceSelection.network(
                try LocalNetworkResourceID("runtime-default")
            ).id,
            "network:runtime-default"
        )
        XCTAssertEqual(
            LocalRuntimeResourceSelection.registry(
                try LocalRegistryEndpoint("registry.example.com")
            ).id,
            "registry:registry.example.com"
        )
    }

    func testWorkbenchCopyResolvesInEnglishAndSimplifiedChinese() {
        for key in [
            "runtime.workbench.title",
            "runtime.status.lastKnown",
            "runtime.empty.filter.title",
            "runtime.action.review.title",
            "runtime.action.result.outcomeUnknown",
            "runtime.failure.process.cancelled"
        ] {
            let english = CapsuleCopy.localized(
                key,
                locale: Locale(identifier: "en")
            )
            let chinese = CapsuleCopy.localized(
                key,
                locale: Locale(identifier: "zh-Hans")
            )
            XCTAssertNotEqual(english, key)
            XCTAssertNotEqual(chinese, key)
            XCTAssertNotEqual(english, chinese)
        }
    }

    func testAllRuntimeViewCopyKeysResolveInEnglishAndSimplifiedChinese() throws {
        let sources = try FileManager.default.contentsOfDirectory(
            at: repositoryRoot.appendingPathComponent("Sources/CapsuleApp"),
            includingPropertiesForKeys: nil
        ).filter {
            $0.lastPathComponent.hasPrefix("LocalRuntime")
                && $0.pathExtension == "swift"
        }.map {
            try String(contentsOf: $0, encoding: .utf8)
        }.joined(separator: "\n")
        let expression = try NSRegularExpression(
            pattern: #"\"(runtime\.[A-Za-z0-9_.]+)\""#
        )
        let range = NSRange(sources.startIndex..., in: sources)
        let keys: Set<String> = Set(expression.matches(in: sources, range: range).compactMap {
            guard let range = Range($0.range(at: 1), in: sources) else {
                return nil
            }
            return String(sources[range])
        })
        for key in keys {
            XCTAssertNotEqual(
                CapsuleCopy.localized(key, locale: Locale(identifier: "en")),
                key,
                key
            )
            XCTAssertNotEqual(
                CapsuleCopy.localized(key, locale: Locale(identifier: "zh-Hans")),
                key,
                key
            )
        }
    }

    func testDynamicRuntimeCopyFamiliesResolveInBothLanguages() {
        var keys = LocalRuntimeHistoryAction.allCases.map {
            "runtime.history.action.\($0.rawValue)"
        }
        keys += LocalRuntimeHistoryOutcome.allCases.map {
            "runtime.history.outcome.\($0.rawValue)"
        }
        keys += LocalRuntimeDiagnosticSection.allCases.map {
            "runtime.diagnostics.section.\($0.rawValue)"
        }
        keys += LocalRuntimeDiagnosticExcludedCategory.allCases.map {
            "runtime.diagnostics.excluded.\($0.rawValue)"
        }
        keys += ["unknown", "stopped", "running", "stopping"].map {
            "runtime.container.state.\($0)"
        }
        keys += ["https", "auto", "http"].map {
            "runtime.registry.scheme.\($0)"
        }

        for key in keys {
            XCTAssertNotEqual(
                CapsuleCopy.localized(key, locale: Locale(identifier: "en")),
                key,
                key
            )
            XCTAssertNotEqual(
                CapsuleCopy.localized(key, locale: Locale(identifier: "zh-Hans")),
                key,
                key
            )
        }
    }

    func testEveryRuntimeFailureHasEnglishAndChineseCopy() throws {
        let failures: [LocalRuntimeActionFailure] = [
            .invalidRequest, .requestStale,
            .unsupportedCapability(.containerDelete), .serviceUnavailable,
            .truthUnavailable, .impactUnavailable, .resourceInUse,
            .protectedResource, .confirmationMismatch, .confirmationRequired,
            .planExpired, .stateDrift, .auditPersistenceFailed,
            .requestMismatch, .postActionVerificationFailed,
            .commandFailed(exitStatus: 17), .registryNotAuthorized,
            .unsafeBuildContext, .buildReadinessUnavailable,
            .fixtureNotAuthorized, .serviceStartReadinessUnavailable,
            .localProcess(.cancelled)
        ]
        let data = try Data(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/Resources/Localizable.xcstrings"
            )
        )
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let strings = try XCTUnwrap(object["strings"] as? [String: Any])

        for failure in failures {
            let entry = try XCTUnwrap(
                strings[failure.copyKey] as? [String: Any],
                failure.copyKey
            )
            let localizations = try XCTUnwrap(
                entry["localizations"] as? [String: Any]
            )
            XCTAssertNotNil(localizations["en"], failure.copyKey)
            XCTAssertNotNil(localizations["zh-Hans"], failure.copyKey)
        }
    }

    func testOwnedRuntimeViewsUseWorkbenchComponentsAndNoSystemFallbacks() throws {
        let names = [
            "LocalRuntimeView.swift",
            "LocalRuntimeResourcesView.swift",
            "LocalRuntimeManagedResourcesView.swift",
            "LocalRuntimeDashboardHistoryView.swift",
            "LocalRuntimeCoreView.swift",
            "LocalRuntimeActionView.swift"
        ]
        let source = try names.map {
            try String(
                contentsOf: repositoryRoot.appendingPathComponent(
                    "Sources/CapsuleApp/\($0)"
                ),
                encoding: .utf8
            )
        }.joined(separator: "\n")

        for marker in [
            "local-runtime-workbench",
            "local-runtime-resource-table",
            "local-runtime-resource-inspector",
            "local-runtime-action-review",
            "local-runtime-action-result"
        ] {
            XCTAssertTrue(source.contains(marker), marker)
        }
        for forbidden in [
            "ContentUnavailableView(",
            "Form {",
            ".formStyle(",
            ".borderedProminent",
            ".confirmationDialog(",
            ".alert(",
            ".runtimeCard("
        ] {
            XCTAssertFalse(source.contains(forbidden), forbidden)
        }
        XCTAssertTrue(source.contains("RuntimeFactList("))
        XCTAssertFalse(source.contains("private func facts("))
        XCTAssertFalse(source.contains("private func inspectorFacts("))
    }

    func testRuntimeReviewsDoNotRequireGenericAcknowledgementToggles() throws {
        let action = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/LocalRuntimeActionView.swift"
            ),
            encoding: .utf8
        )
        let update = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/LocalRuntimeUpdateOverlay.swift"
            ),
            encoding: .utf8
        )

        XCTAssertFalse(action.contains("runtime.action.review.confirmExact"))
        XCTAssertFalse(action.contains("runtime.action.review.confirmImpact"))
        XCTAssertFalse(update.contains("runtime.update.confirm.preview"))
        XCTAssertFalse(update.contains("runtime.update.confirm.interruption"))
        XCTAssertFalse(update.contains("runtime.update.confirm.admin"))
        XCTAssertTrue(update.contains("previewConfirmed: true"))
        XCTAssertTrue(update.contains("interruptionConfirmed: true"))
        XCTAssertTrue(update.contains("administratorAuthorizationAcknowledged: true"))
    }

    func testIrreversibleTargetProofFailsClosedWithoutExactIdentity() {
        XCTAssertTrue(
            ConfirmationPresentationPolicy.targetIdentityMatches(
                required: false,
                expected: nil,
                actual: ""
            )
        )
        XCTAssertFalse(
            ConfirmationPresentationPolicy.targetIdentityMatches(
                required: true,
                expected: nil,
                actual: ""
            )
        )
        XCTAssertFalse(
            ConfirmationPresentationPolicy.targetIdentityMatches(
                required: true,
                expected: "api-gateway",
                actual: "api"
            )
        )
        XCTAssertTrue(
            ConfirmationPresentationPolicy.targetIdentityMatches(
                required: true,
                expected: "api-gateway",
                actual: "api-gateway"
            )
        )
    }

    @MainActor
    func testUIFixtureSeedsCurrentLastKnownAndDestructiveReviewTruth() throws {
        let current = AppModel(autoReload: false)
        try LocalRuntimeUIFixture.applyIfEnabled(
            to: current,
            environment: ["CAPSULE_LOCAL_RUNTIME_UI_FIXTURE": "1"]
        )
        guard case .loaded(let currentInventory) = current.localRuntimeResources else {
            return XCTFail("Expected current Local Runtime fixture")
        }
        XCTAssertEqual(currentInventory.containers.values.count, 4)
        XCTAssertEqual(currentInventory.images.values.count, 3)
        XCTAssertEqual(currentInventory.volumes.values.count, 3)
        XCTAssertEqual(currentInventory.networks.values.count, 2)
        XCTAssertEqual(currentInventory.registries.values.count, 2)
        XCTAssertEqual(current.localRuntimeDashboard?.service, .running)

        let lastKnown = AppModel(autoReload: false)
        try LocalRuntimeUIFixture.applyIfEnabled(
            to: lastKnown,
            environment: [
                "CAPSULE_LOCAL_RUNTIME_UI_FIXTURE": "1",
                "CAPSULE_LOCAL_RUNTIME_UI_STATE": "last-known"
            ]
        )
        guard case .failed(let retained?, .localProcess(.timedOut)) =
                lastKnown.localRuntimeResources else {
            return XCTFail("Expected retained Last-Known Local Runtime fixture")
        }
        XCTAssertEqual(retained.containers.availability, .lastKnown(.commandFailed))

        let refreshing = AppModel(autoReload: false)
        try LocalRuntimeUIFixture.applyIfEnabled(
            to: refreshing,
            environment: [
                "CAPSULE_LOCAL_RUNTIME_UI_FIXTURE": "1",
                "CAPSULE_LOCAL_RUNTIME_UI_STATE": "refreshing-retained"
            ]
        )
        guard case .refreshing(let previous?) = refreshing.localRuntimeResources,
              case .loading(let discovery?) = refreshing.localRuntimeDiscovery else {
            return XCTFail("Expected retained refresh fixture")
        }
        XCTAssertEqual(previous.containers.values.count, 4)
        XCTAssertEqual(
            discovery.sampledAt,
            current.localRuntimeDiscovery.snapshot?.sampledAt
        )

        let review = AppModel(autoReload: false)
        try LocalRuntimeUIFixture.applyIfEnabled(
            to: review,
            environment: [
                "CAPSULE_LOCAL_RUNTIME_UI_FIXTURE": "1",
                "CAPSULE_LOCAL_RUNTIME_UI_STATE": "review"
            ]
        )
        guard case .reviewing(.container(let plan)) =
                review.localRuntimeResourceAction else {
            return XCTFail("Expected destructive Local Runtime review fixture")
        }
        XCTAssertEqual(plan.impact.risk, .elevated)
        XCTAssertTrue(plan.impact.irreversible)
        XCTAssertTrue(plan.impact.dataLossRisk)
        XCTAssertEqual(plan.request.binding, currentInventory.binding)
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }
}
