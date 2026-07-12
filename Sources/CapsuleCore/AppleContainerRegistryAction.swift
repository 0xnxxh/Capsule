import Foundation

public enum LocalRegistryScheme: String, Codable, Equatable, Sendable {
    case auto
    case http
    case https
}

public struct LocalRegistryLoginOptions: Equatable, Sendable {
    public let endpoint: LocalRegistryEndpoint
    public let account: LocalRegistryAccount
    public let scheme: LocalRegistryScheme

    public init(
        endpoint: LocalRegistryEndpoint,
        account: LocalRegistryAccount,
        scheme: LocalRegistryScheme
    ) throws {
        if scheme == .http {
            let endpoint = endpoint.rawValue
            guard endpoint == "localhost"
                    || endpoint.hasPrefix("localhost:")
                    || endpoint == "[::1]"
                    || endpoint.hasPrefix("[::1]:")
                    || endpoint.hasSuffix(".localhost")
                    || endpoint.contains(".localhost:") else {
                throw LocalRuntimeActionFailure.registryNotAuthorized
            }
        }
        self.endpoint = endpoint
        self.account = account
        self.scheme = scheme
    }
}

public enum LocalRegistryAction: Equatable, Sendable {
    case login(LocalRegistryLoginOptions)
    case logout(LocalRegistryIdentity)

    public var capability: AppleContainerOperationCapability {
        switch self {
        case .login: .registryLogin
        case .logout: .registryLogout
        }
    }

    var auditLabel: String {
        switch self {
        case .login: "registryLogin"
        case .logout: "registryLogout"
        }
    }

    var endpoint: LocalRegistryEndpoint {
        switch self {
        case .login(let options): options.endpoint
        case .logout(let identity): identity.endpoint
        }
    }

    var account: LocalRegistryAccount {
        switch self {
        case .login(let options): options.account
        case .logout(let identity): identity.account
        }
    }
}

public struct LocalRegistryActionIntent: Equatable, Sendable {
    public let id: UUID
    public let expectedBinding: AppleContainerRuntimeBinding
    public let action: LocalRegistryAction
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        expectedBinding: AppleContainerRuntimeBinding,
        action: LocalRegistryAction,
        timeoutSeconds: Double
    ) throws {
        guard expectedBinding.service.state == .running,
              expectedBinding.surface.supports(action.capability),
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        if case .logout(let identity) = action, identity.binding != expectedBinding {
            throw LocalRuntimeActionFailure.requestStale
        }
        self.id = id
        self.expectedBinding = expectedBinding
        self.action = action
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct LocalRegistryActionRequest: Equatable, Sendable {
    public let id: UUID
    public let executableURL: URL
    public let binding: AppleContainerRuntimeBinding
    public let action: LocalRegistryAction
    public let baselineSampledAt: Date
    public let baselineRegistry: LocalRegistryIdentity?
    public let timeoutSeconds: Double

    public init(
        id: UUID = UUID(),
        executableURL: URL,
        binding: AppleContainerRuntimeBinding,
        action: LocalRegistryAction,
        baselineSampledAt: Date,
        baselineRegistry: LocalRegistryIdentity? = nil,
        timeoutSeconds: Double
    ) throws {
        let normalized = executableURL.standardizedFileURL
        guard normalized == binding.binary.executableURL.standardizedFileURL,
              binding.service.state == .running,
              binding.surface.supports(action.capability),
              baselineSampledAt.timeIntervalSince1970 >= 0,
              LocalProcessPolicy.timeoutRange.contains(timeoutSeconds) else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        if case .logout(let identity) = action {
            guard identity.binding == binding,
                  identity.sampledAt == baselineSampledAt else {
                throw LocalRuntimeActionFailure.requestStale
            }
        }
        if let baselineRegistry {
            guard baselineRegistry.binding == binding,
                  baselineRegistry.sampledAt == baselineSampledAt,
                  baselineRegistry.endpoint == action.endpoint,
                  baselineRegistry.account == action.account else {
                throw LocalRuntimeActionFailure.requestStale
            }
        }
        self.id = id
        self.executableURL = normalized
        self.binding = binding
        self.action = action
        self.baselineSampledAt = baselineSampledAt
        self.baselineRegistry = baselineRegistry
        self.timeoutSeconds = timeoutSeconds
    }
}

public struct LocalRegistryActionPlan: Equatable, Sendable {
    public let id: UUID
    public let request: LocalRegistryActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview
    public let preparedAt: Date
    public let expiresAt: Date

    public init(
        id: UUID = UUID(),
        request: LocalRegistryActionRequest,
        impact: LocalRuntimeActionImpact,
        preview: LocalRuntimeActionCommandPreview,
        preparedAt: Date,
        expiresAt: Date
    ) {
        self.id = id
        self.request = request
        self.impact = impact
        self.preview = preview
        self.preparedAt = preparedAt
        self.expiresAt = expiresAt
    }
}

public struct LocalRegistryActionConfirmation: Equatable, Sendable {
    public let planID: UUID
    public let request: LocalRegistryActionRequest
    public let impact: LocalRuntimeActionImpact
    public let preview: LocalRuntimeActionCommandPreview
    public let previewConfirmed: Bool
    public let elevatedConfirmed: Bool

    public init(
        plan: LocalRegistryActionPlan,
        previewConfirmed: Bool,
        elevatedConfirmed: Bool
    ) {
        planID = plan.id
        request = plan.request
        impact = plan.impact
        preview = plan.preview
        self.previewConfirmed = previewConfirmed
        self.elevatedConfirmed = elevatedConfirmed
    }

    static func validate(
        plan: LocalRegistryActionPlan,
        confirmation: Self,
        now: Date
    ) throws {
        guard now <= plan.expiresAt else {
            throw LocalRuntimeActionFailure.planExpired
        }
        guard confirmation.planID == plan.id,
              confirmation.request == plan.request,
              confirmation.impact == plan.impact,
              confirmation.preview == plan.preview else {
            throw LocalRuntimeActionFailure.confirmationMismatch
        }
        guard confirmation.previewConfirmed,
              plan.impact.risk != .elevated || confirmation.elevatedConfirmed else {
            throw LocalRuntimeActionFailure.confirmationRequired
        }
    }
}

public struct LocalRegistryHistoryProjection: Equatable, Sendable {
    public let action: String
    public let endpoint: String
    public let account: String
    public let outcome: String

    public init(action: String, endpoint: String, account: String, outcome: String) {
        self.action = action
        self.endpoint = endpoint
        self.account = account
        self.outcome = outcome
    }
}

public struct LocalRegistryActionOutcome: Equatable, Sendable {
    public let planID: UUID
    public let requestID: UUID
    public let processResult: LocalProcessResult?
    public let verification: LocalRuntimeActionVerification
    public let auditPersistenceFailed: Bool
    public let history: LocalRegistryHistoryProjection

    public init(
        planID: UUID,
        requestID: UUID,
        processResult: LocalProcessResult?,
        verification: LocalRuntimeActionVerification,
        auditPersistenceFailed: Bool,
        history: LocalRegistryHistoryProjection
    ) {
        self.planID = planID
        self.requestID = requestID
        self.processResult = processResult
        self.verification = verification
        self.auditPersistenceFailed = auditPersistenceFailed
        self.history = history
    }
}

public protocol LocalRegistryActionExecuting: Sendable {
    func executeLogin(
        _ request: LocalRegistryActionRequest,
        secret: OneShotRegistrySecret
    ) async throws -> LocalProcessResult
    func executeLogout(_ request: LocalRegistryActionRequest) async throws -> LocalProcessResult
    func cancelAll() async
}

public extension LocalRegistryActionExecuting {
    func cancelAll() async {}
}

public struct AppleContainerRegistryActionAdapter: Sendable {
    private let outputPolicy: LocalProcessOutputPolicy

    public init(outputPolicy: LocalProcessOutputPolicy = .standard) {
        self.outputPolicy = outputPolicy
    }

    public func renderLogin(
        _ request: LocalRegistryActionRequest,
        secret: OneShotRegistrySecret
    ) throws -> LocalRegistrySecretInputRequest {
        guard case .login(let options) = request.action else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        let base = try LocalProcessRequest(
            id: request.id,
            executableURL: request.executableURL,
            arguments: [
                "registry", "login", "--scheme", options.scheme.rawValue,
                "--username", options.account.rawValue, "--password-stdin",
                options.endpoint.rawValue
            ],
            environment: .empty,
            timeoutSeconds: request.timeoutSeconds,
            outputPolicy: outputPolicy
        )
        return LocalRegistrySecretInputRequest(base: base, secret: secret)
    }

    public func renderLogout(
        _ request: LocalRegistryActionRequest
    ) throws -> LocalProcessRequest {
        guard case .logout(let identity) = request.action else {
            throw LocalRuntimeActionFailure.invalidRequest
        }
        return try LocalProcessRequest(
            id: request.id,
            executableURL: request.executableURL,
            arguments: ["registry", "logout", identity.endpoint.rawValue],
            environment: .empty,
            timeoutSeconds: request.timeoutSeconds,
            outputPolicy: outputPolicy
        )
    }

    public func validate(
        _ result: LocalProcessResult,
        for request: LocalRegistryActionRequest
    ) throws {
        let expected = try preview(request)
        guard result.requestID == request.id,
              result.executableURL.standardizedFileURL == expected.executableURL,
              result.arguments == expected.arguments else {
            throw LocalRuntimeActionFailure.requestMismatch
        }
    }

    public func preview(
        _ request: LocalRegistryActionRequest
    ) throws -> LocalRuntimeActionCommandPreview {
        let process: LocalProcessRequest
        switch request.action {
        case .login(let options):
            process = try LocalProcessRequest(
                id: request.id,
                executableURL: request.executableURL,
                arguments: [
                    "registry", "login", "--scheme", options.scheme.rawValue,
                    "--username", options.account.rawValue, "--password-stdin",
                    options.endpoint.rawValue
                ],
                environment: .empty,
                timeoutSeconds: request.timeoutSeconds,
                outputPolicy: outputPolicy
            )
        case .logout:
            process = try renderLogout(request)
        }
        return .init(executableURL: process.executableURL, arguments: process.arguments)
    }
}

public actor AppleContainerRegistryActionService: LocalRegistryActionExecuting {
    private let adapter: AppleContainerRegistryActionAdapter
    private let secretRunner: LocalRegistrySecretInputRunner
    private let runner: any LocalProcessRunning

    public init(
        adapter: AppleContainerRegistryActionAdapter = AppleContainerRegistryActionAdapter(),
        secretRunner: LocalRegistrySecretInputRunner = LocalRegistrySecretInputRunner(),
        runner: any LocalProcessRunning = LocalProcessRunner()
    ) {
        self.adapter = adapter
        self.secretRunner = secretRunner
        self.runner = runner
    }

    public func executeLogin(
        _ request: LocalRegistryActionRequest,
        secret: OneShotRegistrySecret
    ) async throws -> LocalProcessResult {
        do {
            let result = try await secretRunner.execute(
                adapter.renderLogin(request, secret: secret)
            )
            try adapter.validate(result, for: request)
            return result
        } catch let failure as LocalRuntimeActionFailure {
            throw LocalRuntimeActionExecutionFailure(
                failure: failure,
                dispatchState: .notDispatched
            )
        } catch let failure as LocalProcessFailure {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(failure),
                dispatchState: failure == .launchFailed ? .notDispatched : .outcomeUnknown
            )
        }
    }

    public func executeLogout(
        _ request: LocalRegistryActionRequest
    ) async throws -> LocalProcessResult {
        do {
            let result = try await runner.execute(adapter.renderLogout(request))
            try adapter.validate(result, for: request)
            return result
        } catch let failure as LocalRuntimeActionFailure {
            throw LocalRuntimeActionExecutionFailure(
                failure: failure,
                dispatchState: .notDispatched
            )
        } catch let failure as LocalProcessFailure {
            throw LocalRuntimeActionExecutionFailure(
                failure: .localProcess(failure),
                dispatchState: failure == .launchFailed ? .notDispatched : .outcomeUnknown
            )
        }
    }

    public func cancelAll() async {
        await secretRunner.cancelAll()
        await runner.cancelAll()
    }
}
