import Foundation
import XCTest
@testable import CapsuleCore

struct MutationIntegrationFixture {
    let environment: RemoteDockerIntegrationEnvironment
    let context: RemoteDockerIntegrationContext
    let service: RemoteDockerService
    let coordinator: RemoteDockerCoordinator

    static func make(
        username: String = "capsule"
    ) async throws -> Self {
        let environment = try RemoteDockerIntegrationEnvironment.load()
        let context = try await RemoteDockerIntegrationContext.make(
            environment: environment,
            username: username
        )
        let service = RemoteDockerService()
        return Self(
            environment: environment,
            context: context,
            service: service,
            coordinator: RemoteDockerCoordinator(
                store: context.store,
                vault: context.vault,
                executor: service
            )
        )
    }

    func snapshot() async throws -> RemoteDockerSnapshot {
        let outcome = try await coordinator.refresh(
            request: RemoteDockerRefreshRequest(
                host: context.host,
                sampledAt: Date(),
                timeoutSeconds: 30
            )
        )
        return try XCTUnwrap(outcome.state.lastSuccess)
    }

    func currentSnapshot() async throws -> RemoteDockerSnapshot {
        let state = await coordinator.state(for: context.host.id)
        return try XCTUnwrap(state.lastSuccess)
    }

    func prepare(
        _ action: RemoteDockerMutationAction,
        timeoutSeconds: Int = 30
    ) async throws -> RemoteDockerMutationPlan {
        try await coordinator.prepare(
            intent: RemoteDockerMutationIntent(
                host: context.host,
                action: action,
                timeoutSeconds: timeoutSeconds
            ),
            sampledAt: Date()
        )
    }

    func run(
        _ action: RemoteDockerMutationAction,
        timeoutSeconds: Int = 30
    ) async throws -> RemoteDockerMutationOutcome {
        let plan = try await prepare(action, timeoutSeconds: timeoutSeconds)
        return try await confirm(plan)
    }

    func confirm(
        _ pending: RemoteDockerMutationPlan
    ) async throws -> RemoteDockerMutationOutcome {
        return try await coordinator.mutate(
            plan: pending,
            confirmation: confirmation(pending),
            revalidationSampledAt: Date(),
            verificationSampledAt: Date()
        )
    }

    func confirmation(
        _ plan: RemoteDockerMutationPlan
    ) -> RemoteDockerMutationConfirmation {
        RemoteDockerMutationConfirmation(
            plan: plan,
            previewConfirmed: true,
            elevatedConfirmed: plan.impact.risk == .elevated
        )
    }

    func container(
        _ role: String,
        in snapshot: RemoteDockerSnapshot
    ) throws -> RemoteDockerContainer {
        try XCTUnwrap(snapshot.containers.first {
            $0.name == "\(environment.prefix)-\(role)"
        })
    }

    func project(
        in snapshot: RemoteDockerSnapshot
    ) throws -> RemoteDockerComposeProject {
        try XCTUnwrap(snapshot.composeProjects.first {
            $0.name == environment.projectName
        })
    }

    func service(
        _ name: String,
        in snapshot: RemoteDockerSnapshot
    ) throws -> RemoteDockerContainer {
        try XCTUnwrap(snapshot.composeContainers.first {
            $0.composeProject == environment.projectName
                && $0.composeService == name
        })
    }

    func cliExists(_ command: String) async throws -> Bool {
        let cli = RemoteCommandService()
        let request = try RemoteCommandExecutionRequest(
            host: context.host,
            command: command,
            displayCommand: command,
            timeoutSeconds: 30,
            outputPolicy: .standard,
            riskLevel: .low,
            allowedEnvironments: [context.host.environment],
            source: .manual,
            operationSummary: "Controlled mutation CLI parity",
            requiresElevatedConfirmation: false
        )
        do {
            _ = try await cli.execute(
                request: request,
                credential: .password(environment.password),
                knownHost: context.knownHost
            )
            let activity = await cli.activity()
            XCTAssertEqual(activity.activeOperations, 0)
            return true
        } catch let error as CapsuleError {
            if case .remoteCommandRemoteExit = error {
                return false
            }
            throw error
        }
    }

    func waitForSession() async throws {
        for _ in 0..<150 {
            if await service.activity().sessionChannels == 1 { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Docker mutation SSH session did not become active")
    }

    func waitForCLI(_ command: String) async throws {
        for _ in 0..<150 {
            if try await cliExists(command) { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Docker mutation did not reach the controlled dispatch point")
    }

    func assertCleanup(
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let activity = await service.activity()
        XCTAssertEqual(activity.activeOperations, 0, file: file, line: line)
        XCTAssertEqual(activity.transportChannels, 0, file: file, line: line)
        XCTAssertEqual(activity.sessionChannels, 0, file: file, line: line)
        let coordinatorActivity = await coordinator.activity()
        XCTAssertEqual(coordinatorActivity.activeOperations, 0, file: file, line: line)
        XCTAssertEqual(coordinatorActivity.transportChannels, 0, file: file, line: line)
        XCTAssertEqual(coordinatorActivity.sessionChannels, 0, file: file, line: line)
    }
}
