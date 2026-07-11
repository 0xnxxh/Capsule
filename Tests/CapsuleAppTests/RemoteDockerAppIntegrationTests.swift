import CapsuleCore
import Foundation
import XCTest
@testable import CapsuleApp

@MainActor
final class RemoteDockerAppIntegrationTests: XCTestCase {
    func testComposeCLIStateParserSupportsVersionedJSONShapes() throws {
        XCTAssertEqual(
            try RemoteDockerCLIParityParser.firstState(
                #"[{"State":"running"}]"#
            ),
            "running"
        )
        XCTAssertEqual(
            try RemoteDockerCLIParityParser.firstState(
                #"{"State":"exited"}"#
            ),
            "exited"
        )
        XCTAssertEqual(
            try RemoteDockerCLIParityParser.firstState(
                "{\"State\":\"running\"}\n{\"State\":\"exited\"}"
            ),
            "running"
        )
    }

    func testAppPresentationMatchesSameHostCLI() async throws {
        let environment = try RemoteDockerAppIntegrationEnvironment.load()
        let context = try await RemoteDockerAppIntegrationContext.make(
            environment: environment
        )
        let model = context.model

        await model.refreshRemoteDocker(hostID: context.host.id)
        let presentation = model.remoteDockerPresentation(for: context.host)
        let snapshot = try XCTUnwrap(presentation.state.lastSuccess)
        XCTAssertEqual(presentation.host, context.host)
        XCTAssertEqual(snapshot.hostID, context.host.id)
        XCTAssertEqual(
            snapshot.capabilityVersion.dockerCLI,
            environment.expectedDockerVersion
        )
        XCTAssertEqual(
            snapshot.capabilityVersion.compose,
            environment.expectedComposeVersion
        )

        let cli = RemoteCommandService()
        let imageIDs = try await cliLines(
            "docker image ls --all --no-trunc --format '{{.ID}}'",
            context: context,
            service: cli
        )
        let containerIDs = try await cliLines(
            "docker container ls --all --no-trunc --format '{{.ID}}'",
            context: context,
            service: cli
        )
        let projectNames = try await cliProjectNames(
            context: context,
            service: cli
        )
        XCTAssertEqual(Set(snapshot.images.map(\.id)), Set(imageIDs))
        XCTAssertEqual(Set(snapshot.containers.map(\.id)), Set(containerIDs))
        XCTAssertEqual(Set(snapshot.composeProjects.map(\.name)), projectNames)

        let running = try XCTUnwrap(
            snapshot.containers.first {
                $0.name == "\(environment.prefix)-running"
            }
        )
        await model.readRemoteDocker(
            .containerInspect(running.identity),
            hostID: context.host.id
        )
        guard case .succeeded(let result) = model
            .remoteDockerPresentation(for: context.host).detail,
              case .inspect(let inspect) = result.payload else {
            XCTFail("Expected UI inspect presentation")
            return
        }
        XCTAssertEqual(result.hostID, context.host.id)
        XCTAssertEqual(inspect.hostID, context.host.id)
        XCTAssertEqual(inspect.id, running.id)

        let activity = await model.remoteDockerCoordinator.activity()
        XCTAssertEqual(activity.activeOperations, 0)
        XCTAssertEqual(activity.transportChannels, 0)
        XCTAssertEqual(activity.sessionChannels, 0)
        let cliActivity = await cli.activity()
        XCTAssertEqual(cliActivity.activeOperations, 0)
        XCTAssertEqual(cliActivity.transportChannels, 0)
        XCTAssertEqual(cliActivity.sessionChannels, 0)
        print("PASS remote-docker-app-cli-parity-\(environment.lane)")
    }

    func testAppMutationResultMatchesSameHostCLITruth() async throws {
        let environment = try RemoteDockerAppIntegrationEnvironment.load()
        let context = try await RemoteDockerAppIntegrationContext.make(
            environment: environment
        )
        let model = context.model
        let cli = RemoteCommandService()

        await model.refreshRemoteDocker(hostID: context.host.id)
        let stopped = try XCTUnwrap(
            model.remoteDockerPresentation(for: context.host)
                .state.lastSuccess?.containers.first {
                    $0.name == "\(environment.prefix)-stopped"
                }
        )
        await model.prepareRemoteDockerMutation(
            .containerStart(stopped.identity),
            hostID: context.host.id
        )
        let startPlan = try reviewPlan(model, host: context.host)
        await model.executeRemoteDockerMutation(
            plan: startPlan,
            elevatedConfirmed: false
        )
        let startOutcome = try finishedOutcome(model, host: context.host)
        guard case .verified(let startedTruth) = startOutcome.verification else {
            XCTFail("Expected verified App mutation result")
            return
        }
        XCTAssertEqual(
            startedTruth.containers.first(where: { $0.id == stopped.id })?.state,
            "running"
        )
        let runningCLIState = try await cliState(
            stopped.id,
            context: context,
            service: cli
        )
        XCTAssertEqual(runningCLIState, "running")

        let refreshed = try XCTUnwrap(
            model.remoteDockerPresentation(for: context.host)
                .state.lastSuccess?.containers.first { $0.id == stopped.id }
        )
        model.dismissRemoteDockerMutation(hostID: context.host.id)
        await model.prepareRemoteDockerMutation(
            .containerStop(refreshed.identity, timeoutSeconds: 10),
            hostID: context.host.id
        )
        let stopPlan = try reviewPlan(model, host: context.host)
        await model.executeRemoteDockerMutation(
            plan: stopPlan,
            elevatedConfirmed: false
        )
        let stopOutcome = try finishedOutcome(model, host: context.host)
        guard case .verified(let stoppedTruth) = stopOutcome.verification else {
            XCTFail("Expected verified stop result")
            return
        }
        XCTAssertEqual(
            stoppedTruth.containers.first(where: { $0.id == stopped.id })?.state,
            "exited"
        )
        let stoppedCLIState = try await cliState(
            stopped.id,
            context: context,
            service: cli
        )
        XCTAssertEqual(stoppedCLIState, "exited")

        var current = try XCTUnwrap(
            model.remoteDockerPresentation(for: context.host)
                .state.lastSuccess
        )
        let sourceImage = try XCTUnwrap(current.images.first {
            $0.identity.reference == "\(environment.prefix)-remove:1"
        })
        let targetReference = "\(environment.prefix)-ui-tagged:1"
        model.dismissRemoteDockerMutation(hostID: context.host.id)
        await model.prepareRemoteDockerMutation(
            .imageTag(sourceImage.identity, target: targetReference),
            hostID: context.host.id
        )
        let tagPlan = try reviewPlan(model, host: context.host)
        await model.executeRemoteDockerMutation(
            plan: tagPlan,
            elevatedConfirmed: false
        )
        let tagOutcome = try finishedOutcome(model, host: context.host)
        guard case .verified(let taggedTruth) = tagOutcome.verification else {
            XCTFail("Expected verified image tag result")
            return
        }
        XCTAssertTrue(taggedTruth.images.contains {
            $0.identity.reference == targetReference
        })
        let tagExists = try await cliExists(
            "docker image inspect '\(targetReference)'",
            context: context,
            service: cli
        )
        XCTAssertTrue(tagExists)
        let tagged = try XCTUnwrap(taggedTruth.images.first {
            $0.identity.reference == targetReference
        })
        model.dismissRemoteDockerMutation(hostID: context.host.id)
        await model.prepareRemoteDockerMutation(
            .imageRemove(tagged.identity, force: true, pruneChildren: true),
            hostID: context.host.id
        )
        let removePlan = try reviewPlan(model, host: context.host)
        XCTAssertEqual(removePlan.impact.risk, .elevated)
        XCTAssertTrue(removePlan.impact.targets.contains {
            $0.name == targetReference
        })
        await model.executeRemoteDockerMutation(
            plan: removePlan,
            elevatedConfirmed: true
        )
        let removeOutcome = try finishedOutcome(model, host: context.host)
        guard case .verified(let removedTruth) = removeOutcome.verification else {
            XCTFail("Expected verified image remove result")
            return
        }
        XCTAssertFalse(removedTruth.images.contains {
            $0.identity.reference == targetReference
        })

        current = removedTruth
        var project = try XCTUnwrap(current.composeProjects.first {
            $0.name == environment.projectName
        })
        model.dismissRemoteDockerMutation(hostID: context.host.id)
        await model.prepareRemoteDockerMutation(
            .composeStop(
                project.identity,
                services: ["worker"],
                timeoutSeconds: 10
            ),
            hostID: context.host.id
        )
        let composeStopPlan = try reviewPlan(model, host: context.host)
        XCTAssertEqual(composeStopPlan.impact.projects, [environment.projectName])
        XCTAssertEqual(composeStopPlan.impact.services, ["worker"])
        await model.executeRemoteDockerMutation(
            plan: composeStopPlan,
            elevatedConfirmed: false
        )
        let composeStopOutcome = try finishedOutcome(model, host: context.host)
        guard case .verified(let composeStopped) =
                composeStopOutcome.verification else {
            XCTFail("Expected verified Compose stop result")
            return
        }
        XCTAssertNotEqual(
            composeStopped.composeContainers.first {
                $0.composeProject == environment.projectName
                    && $0.composeService == "worker"
            }?.state,
            "running"
        )
        let stoppedWorkerState = try await composeServiceState(
            "worker",
            context: context,
            service: cli
        )
        XCTAssertEqual(stoppedWorkerState, "exited")

        project = try XCTUnwrap(composeStopped.composeProjects.first {
            $0.name == environment.projectName
        })
        model.dismissRemoteDockerMutation(hostID: context.host.id)
        await model.prepareRemoteDockerMutation(
            .composeStart(project.identity, services: ["worker"]),
            hostID: context.host.id
        )
        let composeStartPlan = try reviewPlan(model, host: context.host)
        await model.executeRemoteDockerMutation(
            plan: composeStartPlan,
            elevatedConfirmed: false
        )
        let composeStartOutcome = try finishedOutcome(model, host: context.host)
        guard case .verified(let composeStarted) =
                composeStartOutcome.verification else {
            XCTFail("Expected verified Compose start result")
            return
        }
        XCTAssertEqual(
            composeStarted.composeContainers.first {
                $0.composeProject == environment.projectName
                    && $0.composeService == "worker"
            }?.state,
            "running"
        )
        let runningWorkerState = try await composeServiceState(
            "worker",
            context: context,
            service: cli
        )
        XCTAssertEqual(runningWorkerState, "running")
        XCTAssertEqual(
            model.remoteDockerPresentation(for: context.host).host,
            context.host
        )
        let activity = await model.remoteDockerCoordinator.activity()
        XCTAssertEqual(activity.activeOperations, 0)
        XCTAssertEqual(activity.transportChannels, 0)
        XCTAssertEqual(activity.sessionChannels, 0)
        print("PASS remote-docker-app-mutation-cli-parity-\(environment.lane)")
    }

    private func reviewPlan(
        _ model: AppModel,
        host: CapsuleCore.Host
    ) throws -> RemoteDockerMutationPlan {
        guard case .reviewing(let plan) = model
            .remoteDockerPresentation(for: host).mutation else {
            throw RemoteDockerFailure.confirmationRequired
        }
        return plan
    }

    private func finishedOutcome(
        _ model: AppModel,
        host: CapsuleCore.Host
    ) throws -> RemoteDockerMutationOutcome {
        guard case .finished(_, let outcome) = model
            .remoteDockerPresentation(for: host).mutation else {
            throw RemoteDockerFailure.postActionVerificationFailed
        }
        return outcome
    }

    private func cliState(
        _ containerID: String,
        context: RemoteDockerAppIntegrationContext,
        service: RemoteCommandService
    ) async throws -> String {
        let result = try await executeCLI(
            "docker container inspect --format '{{.State.Status}}' '\(containerID)'",
            context: context,
            service: service
        )
        return result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cliExists(
        _ command: String,
        context: RemoteDockerAppIntegrationContext,
        service: RemoteCommandService
    ) async throws -> Bool {
        do {
            _ = try await executeCLI(
                command,
                context: context,
                service: service
            )
            return true
        } catch CapsuleError.remoteCommandRemoteExit {
            return false
        }
    }

    private func composeServiceState(
        _ serviceName: String,
        context: RemoteDockerAppIntegrationContext,
        service: RemoteCommandService
    ) async throws -> String {
        let result = try await executeCLI(
            "docker compose --project-name '\(context.environment.projectName)' --file '/opt/capsule-compose/\(context.environment.runID)/compose.yaml' ps --all --format json '\(serviceName)'",
            context: context,
            service: service
        )
        return try RemoteDockerCLIParityParser.firstState(
            result.standardOutput
        )
    }

    private func cliLines(
        _ command: String,
        context: RemoteDockerAppIntegrationContext,
        service: RemoteCommandService
    ) async throws -> [String] {
        let result = try await executeCLI(
            command,
            context: context,
            service: service
        )
        return result.standardOutput.split(whereSeparator: \.isNewline).map(String.init)
    }

    private func cliProjectNames(
        context: RemoteDockerAppIntegrationContext,
        service: RemoteCommandService
    ) async throws -> Set<String> {
        let result = try await executeCLI(
            "docker compose ls --all --format json",
            context: context,
            service: service
        )
        guard let values = try JSONSerialization.jsonObject(
            with: Data(result.standardOutput.utf8)
        ) as? [[String: Any]] else {
            throw RemoteDockerFailure.parserFailure(.composeProjects)
        }
        return Set(values.compactMap { $0["Name"] as? String })
    }

    private func executeCLI(
        _ command: String,
        context: RemoteDockerAppIntegrationContext,
        service: RemoteCommandService
    ) async throws -> RemoteCommandResult {
        let request = try RemoteCommandExecutionRequest(
            host: context.host,
            command: command,
            displayCommand: command,
            timeoutSeconds: 30,
            outputPolicy: .standard,
            riskLevel: .low,
            allowedEnvironments: [context.host.environment],
            source: .manual,
            operationSummary: "Controlled UI parity capture",
            requiresElevatedConfirmation: false
        )
        return try await service.execute(
            request: request,
            credential: .password(context.environment.password),
            knownHost: context.knownHost
        )
    }
}
