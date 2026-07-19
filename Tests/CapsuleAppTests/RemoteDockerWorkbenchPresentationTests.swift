import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

final class RemoteDockerWorkbenchPresentationTests: XCTestCase {
    func testMutationReviewUsesFinalActionAndPreflightsCredentialsBeforeActivity() throws {
        let review = try source(named: "RemoteDockerMutationStatusView.swift")
        let model = try source(named: "AppModel+RemoteDockerMutation.swift")
        let workbench = try source(named: "RemoteDockerView.swift")

        XCTAssertFalse(review.contains("ReviewToggle("))
        XCTAssertTrue(review.contains("elevatedConfirmed: plan.impact.risk == .elevated"))
        XCTAssertTrue(review.contains(".remoteDockerExecution"))
        XCTAssertTrue(workbench.contains(".remoteDockerPlanPreparation"))
        XCTAssertTrue(workbench.contains("feedback(.remoteDockerRefresh)"))
        let credential = try XCTUnwrap(model.range(of: "guard await prepareRemoteDockerCredential("))
        let preparing = try XCTUnwrap(model.range(of: "mutation: .preparing(intent)"))
        XCTAssertLessThan(credential.lowerBound, preparing.lowerBound)
    }
    func testWorkbenchLayoutUsesOverlayInspectorBelowDesktopSplitWidth() {
        XCTAssertEqual(RemoteDockerWorkbenchLayout(width: 899), .overlayInspector)
        XCTAssertEqual(RemoteDockerWorkbenchLayout(width: 900), .splitInspector)
    }

    func testWorkbenchCopyResolvesInEnglishAndSimplifiedChinese() {
        for key in [
            "docker.scope.containers",
            "docker.status.lastKnown",
            "docker.empty.filter.title",
            "docker.mutation.review.title",
            "docker.mutation.result.outcomeUnknown",
            "docker.failure.ssh.timeout"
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

    func testResourceRowsKeepTypedHostBoundIdentity() throws {
        let hostID = UUID()
        let selection = RemoteDockerResourceSelection.container(
            hostID: hostID,
            id: "sha256:container"
        )

        XCTAssertEqual(selection.hostID, hostID)
        XCTAssertEqual(selection.resourceID, "sha256:container")
        XCTAssertEqual(selection.id, "container:\(hostID):sha256:container")
    }

    func testSharedResourceFormattingKeepsListAndInspectorStatusConsistent() {
        let locale = Locale(identifier: "en")

        XCTAssertEqual(RemoteDockerResourcePresentation.percent(nil), "—")
        XCTAssertEqual(RemoteDockerResourcePresentation.percent(12.34), "12.3%")
        XCTAssertEqual(
            RemoteDockerResourcePresentation.stateLabel("running", locale: locale),
            CapsuleCopy.localized("docker.resource.running", locale: locale)
        )
        XCTAssertEqual(
            RemoteDockerResourcePresentation.stateLabel("custom", locale: locale),
            "custom"
        )
        XCTAssertEqual(
            RemoteDockerResourcePresentation.composeStatusKind("running(3)"),
            .healthy
        )
        XCTAssertEqual(
            RemoteDockerResourcePresentation.composeStatusKind("partial"),
            .warning
        )
        XCTAssertEqual(
            RemoteDockerResourcePresentation.composeStatusKind("degraded"),
            .warning
        )
    }

    func testEveryDockerFailureHasEnglishAndChineseCopy() throws {
        let failures: [RemoteDockerFailure] = [
            .invalidRequest, .hostMismatch, .requestMismatch, .requestStale,
            .binaryMissing, .daemonUnavailable, .permissionDenied,
            .composeUnavailable, .unsupportedVersion,
            .unsupportedCapability(.containerJSON), .unsupportedOutput,
            .postActionVerificationFailed, .impactUnavailable,
            .confirmationRequired, .confirmationMismatch, .stateDrift,
            .parserFailure(.containers), .ssh(.operationCancelled)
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

        for key in [
            "docker.failure.ssh.timeout",
            "docker.failure.ssh.cancelled",
            "docker.failure.ssh.authentication",
            "docker.failure.ssh.vaultLocked",
            "docker.failure.ssh.passphraseRequired",
            "docker.failure.ssh.trustRequired",
            "docker.failure.ssh.hostKeyChanged",
            "docker.failure.ssh.other"
        ] {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], key)
            let localizations = try XCTUnwrap(
                entry["localizations"] as? [String: Any]
            )
            XCTAssertNotNil(localizations["en"], key)
            XCTAssertNotNil(localizations["zh-Hans"], key)
        }
    }

    func testOwnedDockerViewsUseWorkbenchComponentsAndNoSystemFallbacks() throws {
        let names = [
            "RemoteDockerView.swift",
            "RemoteDockerDetailViews.swift",
            "RemoteDockerMutationViews.swift",
            "RemoteDockerMutationStatusView.swift"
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
            "docker.workbench",
            "docker.resource.table",
            "docker.resource.inspector",
            "docker.mutation.form",
            "docker.mutation.review",
            "docker.mutation.result"
        ] {
            XCTAssertTrue(source.contains(marker), marker)
        }
        for forbidden in [
            "ContentUnavailableView(",
            "Form {",
            ".formStyle(",
            ".borderedProminent",
            ".confirmationDialog(",
            ".alert("
        ] {
            XCTAssertFalse(source.contains(forbidden), forbidden)
        }

        let surfaces = try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/DesignSystem/CapsuleSurfaces.swift"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(surfaces.contains(".onMoveCommand"))
    }

    @MainActor
    func testUIFixtureIsExplicitAndSeedsHostBoundCurrentTruth() async throws {
        let fixture = try await AppModelRemoteDockerFixture()
        RemoteDockerUIFixture.applyIfEnabled(
            to: fixture.model,
            environment: ["CAPSULE_REMOTE_DOCKER_UI_FIXTURE": "1"]
        )

        let host = try XCTUnwrap(fixture.model.selectedHost)
        let presentation = fixture.model.remoteDockerPresentation(for: host)
        let snapshot = try XCTUnwrap(presentation.state.lastSuccess)
        XCTAssertEqual(snapshot.hostID, host.id)
        XCTAssertEqual(snapshot.containers.count, 4)
        XCTAssertEqual(snapshot.images.count, 3)
        XCTAssertEqual(snapshot.composeProjects.count, 2)
        XCTAssertEqual(snapshot.composeServices.count, 4)
        XCTAssertEqual(
            presentation.freshness(now: fixture.model.freshnessNow).state,
            .fresh
        )
    }

    @MainActor
    func testUIFixtureProjectsLastKnownAndDestructiveReviewStates() async throws {
        let lastKnownFixture = try await AppModelRemoteDockerFixture()
        RemoteDockerUIFixture.applyIfEnabled(
            to: lastKnownFixture.model,
            environment: [
                "CAPSULE_REMOTE_DOCKER_UI_FIXTURE": "1",
                "CAPSULE_REMOTE_DOCKER_UI_STATE": "last-known"
            ]
        )
        let lastKnownHost = try XCTUnwrap(lastKnownFixture.model.selectedHost)
        XCTAssertEqual(
            lastKnownFixture.model.remoteDockerPresentation(for: lastKnownHost)
                .freshness(now: lastKnownFixture.model.freshnessNow).state,
            .lastKnown
        )

        let reviewFixture = try await AppModelRemoteDockerFixture()
        RemoteDockerUIFixture.applyIfEnabled(
            to: reviewFixture.model,
            environment: [
                "CAPSULE_REMOTE_DOCKER_UI_FIXTURE": "1",
                "CAPSULE_REMOTE_DOCKER_UI_STATE": "review"
            ]
        )
        let reviewHost = try XCTUnwrap(reviewFixture.model.selectedHost)
        guard case .reviewing(let plan) = reviewFixture.model
            .remoteDockerPresentation(for: reviewHost).mutation else {
            return XCTFail("Expected destructive review fixture")
        }
        XCTAssertEqual(plan.impact.risk, .elevated)
        XCTAssertTrue(plan.impact.irreversible)
        XCTAssertTrue(plan.impact.dataLossRisk)
        XCTAssertEqual(plan.request.hostID, reviewHost.id)
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(named name: String) throws -> String {
        try String(
            contentsOf: repositoryRoot.appendingPathComponent(
                "Sources/CapsuleApp/\(name)"
            ),
            encoding: .utf8
        )
    }
}
