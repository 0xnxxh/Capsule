import Foundation
import XCTest
@testable import CapsuleCore

final class RemoteDockerMutationIntegrationTests: XCTestCase {
    func testContainerMutationParityAndPostRefreshTruth() async throws {
        let fixture = try await MutationIntegrationFixture.make()

        var snapshot = try await fixture.snapshot()
        var stopped = try fixture.container("stopped", in: snapshot)
        var outcome = try await fixture.run(.containerStart(stopped.identity))
        snapshot = try verified(outcome)
        XCTAssertEqual(try fixture.container("stopped", in: snapshot).state, "running")

        stopped = try fixture.container("stopped", in: snapshot)
        outcome = try await fixture.run(
            .containerRestart(stopped.identity, timeoutSeconds: 5)
        )
        snapshot = try verified(outcome)
        XCTAssertEqual(try fixture.container("stopped", in: snapshot).state, "running")

        stopped = try fixture.container("stopped", in: snapshot)
        outcome = try await fixture.run(
            .containerExec(
                stopped.identity,
                executable: "/bin/busybox",
                arguments: ["printf", "%s", "\(fixture.environment.prefix)-exec"]
            )
        )
        snapshot = try verified(outcome)
        XCTAssertEqual(
            outcome.remoteResult?.standardOutput,
            "\(fixture.environment.prefix)-exec"
        )

        stopped = try fixture.container("stopped", in: snapshot)
        outcome = try await fixture.run(
            .containerStop(stopped.identity, timeoutSeconds: 5)
        )
        snapshot = try verified(outcome)
        XCTAssertNotEqual(try fixture.container("stopped", in: snapshot).state, "running")

        let running = try fixture.container("running", in: snapshot)
        outcome = try await fixture.run(
            .containerKill(running.identity, signal: "SIGKILL")
        )
        snapshot = try verified(outcome)
        XCTAssertNotEqual(try fixture.container("running", in: snapshot).state, "running")

        let removable = try fixture.container("remove-container", in: snapshot)
        outcome = try await fixture.run(
            .containerRemove(
                removable.identity,
                force: false,
                removeVolumes: false
            )
        )
        snapshot = try verified(outcome)
        XCTAssertFalse(snapshot.containers.contains { $0.id == removable.id })
        await fixture.assertCleanup()
        print("PASS remote-docker-container-mutations-\(fixture.environment.lane)")
    }

    func testImageMutationParityAndPruneImpact() async throws {
        let fixture = try await MutationIntegrationFixture.make()
        var snapshot = try await fixture.snapshot()
        var outcome = try await fixture.run(.imagePull(reference: "busybox:1.36.1"))
        snapshot = try verified(outcome)
        let pulled = try XCTUnwrap(snapshot.images.first {
            $0.identity.reference == "busybox:1.36.1"
        })
        outcome = try await fixture.run(
            .imageRemove(pulled.identity, force: true, pruneChildren: true)
        )
        snapshot = try verified(outcome)
        XCTAssertFalse(snapshot.images.contains {
            $0.identity.reference == "busybox:1.36.1"
        })

        let removable = try XCTUnwrap(snapshot.images.first {
            $0.identity.reference == "\(fixture.environment.prefix)-remove:1"
        })
        outcome = try await fixture.run(
            .imageTag(
                removable.identity,
                target: "\(fixture.environment.prefix)-tagged:1"
            )
        )
        snapshot = try verified(outcome)
        XCTAssertTrue(snapshot.images.contains {
            $0.identity.reference == "\(fixture.environment.prefix)-tagged:1"
        })

        let tagged = try XCTUnwrap(snapshot.images.first {
            $0.identity.reference == "\(fixture.environment.prefix)-tagged:1"
        })
        outcome = try await fixture.run(
            .imageRemove(tagged.identity, force: true, pruneChildren: true)
        )
        snapshot = try verified(outcome)
        XCTAssertFalse(snapshot.images.contains {
            $0.identity.reference == "\(fixture.environment.prefix)-tagged:1"
        })

        let prunePlan = try await fixture.prepare(.imagePrune(allUnused: true))
        XCTAssertNil(prunePlan.impact.reclaimableBytes)
        XCTAssertTrue(prunePlan.impact.targets.contains {
            $0.name == "\(fixture.environment.prefix)-prune:1"
        })
        outcome = try await fixture.confirm(prunePlan)
        snapshot = try verified(outcome)
        XCTAssertFalse(snapshot.images.contains {
            $0.identity.reference == "\(fixture.environment.prefix)-prune:1"
        })
        await fixture.assertCleanup()
        print("PASS remote-docker-image-mutations-\(fixture.environment.lane)")
    }

    func testComposeMutationParityLogsAndVolumeLoss() async throws {
        let fixture = try await MutationIntegrationFixture.make()
        var snapshot = try await fixture.snapshot()
        var project = try fixture.project(in: snapshot)

        var outcome = try await fixture.run(
            .composeLogs(project.identity, services: ["web"], tail: 20)
        )
        XCTAssertEqual(outcome.remoteResult?.exitStatus, 0)
        XCTAssertTrue(outcome.remoteResult?.standardOutput.contains(
            "\(fixture.environment.prefix)-compose-web"
        ) == true)
        snapshot = try verified(outcome)

        project = try fixture.project(in: snapshot)
        outcome = try await fixture.run(
            .composeStop(project.identity, services: ["worker"], timeoutSeconds: 5)
        )
        snapshot = try verified(outcome)
        XCTAssertNotEqual(
            try fixture.service("worker", in: snapshot).state,
            "running"
        )

        project = try fixture.project(in: snapshot)
        outcome = try await fixture.run(
            .composeStart(project.identity, services: ["worker"])
        )
        snapshot = try verified(outcome)
        XCTAssertEqual(try fixture.service("worker", in: snapshot).state, "running")

        project = try fixture.project(in: snapshot)
        outcome = try await fixture.run(
            .composeRestart(project.identity, services: ["web"], timeoutSeconds: 5)
        )
        snapshot = try verified(outcome)
        XCTAssertEqual(try fixture.service("web", in: snapshot).state, "running")

        project = try fixture.project(in: snapshot)
        outcome = try await fixture.run(
            .composePull(project.identity, services: ["web"])
        )
        snapshot = try verified(outcome)

        project = try fixture.project(in: snapshot)
        outcome = try await fixture.run(
            .composeUp(
                project.identity,
                services: ["worker", "broken"],
                forceRecreate: true,
                removeOrphans: false
            )
        )
        XCTAssertNotEqual(outcome.remoteResult?.exitStatus, 0)
        XCTAssertEqual(
            outcome.verification,
            .executedUnconfirmed(.postActionVerificationFailed)
        )
        snapshot = try await fixture.currentSnapshot()
        XCTAssertEqual(try fixture.service("worker", in: snapshot).state, "running")
        XCTAssertFalse(snapshot.composeContainers.contains {
            $0.composeProject == fixture.environment.projectName
                && $0.composeService == "broken"
                && $0.state == "running"
        })

        project = try fixture.project(in: snapshot)
        outcome = try await fixture.run(
            .composeUp(
                project.identity,
                services: ["web"],
                forceRecreate: true,
                removeOrphans: false
            )
        )
        snapshot = try verified(outcome)
        XCTAssertEqual(try fixture.service("web", in: snapshot).state, "running")

        project = try fixture.project(in: snapshot)
        let down = try await fixture.prepare(
            .composeDown(
                project.identity,
                removeVolumes: true,
                removeOrphans: true
            )
        )
        XCTAssertTrue(down.impact.dataLossRisk)
        XCTAssertTrue(down.impact.volumes.contains("data"))
        outcome = try await fixture.confirm(down)
        snapshot = try verified(outcome)
        XCTAssertFalse(snapshot.composeProjects.contains {
            $0.name == fixture.environment.projectName
        })
        let volumeExists = try await fixture.cliExists(
            "docker volume inspect '\(fixture.environment.prefix)-data'"
        )
        XCTAssertFalse(volumeExists)
        await fixture.assertCleanup()
        print("PASS remote-docker-compose-mutations-\(fixture.environment.lane)")
    }

    func testCancellationReportsUnknownAndRefreshesTruth() async throws {
        let fixture = try await MutationIntegrationFixture.make(
            username: "resultloss"
        )
        let snapshot = try await fixture.snapshot()
        let target = try fixture.container("result-loss", in: snapshot)
        let plan = try await fixture.prepare(.containerStart(target.identity))
        let confirmation = fixture.confirmation(plan)
        let task = Task {
            try await fixture.coordinator.mutate(
                plan: plan,
                confirmation: confirmation,
                revalidationSampledAt: Date(),
                verificationSampledAt: Date()
            )
        }
        try await fixture.waitForCLI(
            "docker container inspect --format '{{.State.Status}}' '\(fixture.environment.prefix)-result-loss' | grep -Fx running"
        )
        await fixture.coordinator.cancel(requestID: plan.request.id)
        let outcome = try await task.value
        guard case .outcomeUnknown(let refreshed, let failure) =
                outcome.verification else {
            return XCTFail("Expected unknown mutation outcome")
        }
        XCTAssertEqual(failure, .ssh(.operationCancelled))
        XCTAssertEqual(
            refreshed?.containers.first { $0.id == target.id }?.state,
            "running"
        )
        let isRunning = try await fixture.cliExists(
            "docker container inspect --format '{{.State.Status}}' '\(fixture.environment.prefix)-result-loss' | grep -Fx running"
        )
        XCTAssertTrue(isRunning)
        await fixture.assertCleanup()
        print("PASS remote-docker-mutation-unknown-\(fixture.environment.lane)")
    }

    func testTimeoutAndLargeOutputAreUnknownWithSafeRefresh() async throws {
        let timeoutFixture = try await MutationIntegrationFixture.make(
            username: "resultloss"
        )
        let timeoutSnapshot = try await timeoutFixture.snapshot()
        let timeoutTarget = try timeoutFixture.container(
            "result-loss",
            in: timeoutSnapshot
        )
        let timeoutPlan = try await timeoutFixture.prepare(
            .containerStart(timeoutTarget.identity),
            timeoutSeconds: 10
        )
        let timeoutOutcome = try await timeoutFixture.confirm(timeoutPlan)
        guard case .outcomeUnknown(let refreshed, let timeoutFailure) =
                timeoutOutcome.verification else {
            return XCTFail("Expected timeout unknown outcome")
        }
        XCTAssertEqual(timeoutFailure, .ssh(.operationTimedOut))
        XCTAssertEqual(
            refreshed?.containers.first { $0.id == timeoutTarget.id }?.state,
            "running"
        )
        await timeoutFixture.assertCleanup()

        let outputFixture = try await MutationIntegrationFixture.make()
        let outputSnapshot = try await outputFixture.snapshot()
        let outputTarget = try outputFixture.container("running", in: outputSnapshot)
        let outputPlan = try await outputFixture.prepare(
            .containerExec(
                outputTarget.identity,
                executable: "/bin/busybox",
                arguments: [
                    "awk",
                    "BEGIN { for (j = 0; j < 1024; j++) line = line \"x\"; for (i = 0; i < 9000; i++) print line }"
                ]
            ),
            timeoutSeconds: 30
        )
        let outputOutcome = try await outputFixture.confirm(outputPlan)
        guard case .outcomeUnknown(let outputRefresh, let outputFailure) =
                outputOutcome.verification else {
            return XCTFail("Expected output-limit unknown outcome")
        }
        XCTAssertEqual(
            outputFailure,
            .ssh(.remoteCommandOutputLimitExceeded(.standardOutput))
        )
        XCTAssertEqual(
            outputRefresh?.containers.first { $0.id == outputTarget.id }?.state,
            "running"
        )
        await outputFixture.assertCleanup()
        print("PASS remote-docker-mutation-timeout-output-\(outputFixture.environment.lane)")
    }

    func testPostRefreshFailureAndMalformedOutputStayUnconfirmed() async throws {
        let refreshFixture = try await MutationIntegrationFixture.make(
            username: "refreshfail"
        )
        let refreshSnapshot = try await refreshFixture.snapshot()
        let refreshTarget = try refreshFixture.container(
            "refresh-fail",
            in: refreshSnapshot
        )
        let refreshOutcome = try await refreshFixture.run(
            .containerStart(refreshTarget.identity)
        )
        XCTAssertEqual(refreshOutcome.remoteResult?.exitStatus, 0)
        XCTAssertEqual(
            refreshOutcome.verification,
            .executedUnconfirmed(.daemonUnavailable)
        )
        let directRefresh = try await MutationIntegrationFixture.make()
        let refreshTruth = try await directRefresh.cliExists(
            "docker container inspect --format '{{.State.Status}}' '\(refreshFixture.environment.prefix)-refresh-fail' | grep -Fx running"
        )
        XCTAssertTrue(refreshTruth)
        await refreshFixture.assertCleanup()

        let malformedFixture = try await MutationIntegrationFixture.make(
            username: "postmalformed"
        )
        let malformedSnapshot = try await malformedFixture.snapshot()
        let malformedTarget = try malformedFixture.container(
            "post-malformed",
            in: malformedSnapshot
        )
        let malformedOutcome = try await malformedFixture.run(
            .containerStart(malformedTarget.identity)
        )
        XCTAssertEqual(malformedOutcome.remoteResult?.exitStatus, 0)
        XCTAssertEqual(
            malformedOutcome.verification,
            .executedUnconfirmed(.parserFailure(.images))
        )
        let directMalformed = try await MutationIntegrationFixture.make()
        let malformedTruth = try await directMalformed.cliExists(
            "docker container inspect --format '{{.State.Status}}' '\(malformedFixture.environment.prefix)-post-malformed' | grep -Fx running"
        )
        XCTAssertTrue(malformedTruth)
        await malformedFixture.assertCleanup()
        print("PASS remote-docker-mutation-unconfirmed-\(malformedFixture.environment.lane)")
    }
}

private func verified(
    _ outcome: RemoteDockerMutationOutcome
) throws -> RemoteDockerSnapshot {
    guard outcome.remoteResult?.exitStatus == 0,
          case .verified(let snapshot) = outcome.verification else {
        XCTFail("Expected exit zero with verified CLI truth: \(outcome)")
        throw RemoteDockerFailure.postActionVerificationFailed
    }
    return snapshot
}
