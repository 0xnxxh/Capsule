public enum SSHTerminalState: Equatable, Sendable {
    case idle
    case connecting
    case awaitingTrust
    case awaitingCredential
    case allocatingPTY
    case active
    case closing
    case closed
    case failed(SSHTerminalFailure)
}

public enum SSHTerminalStateEvent: Equatable, Sendable {
    case start
    case trustRequired
    case credentialRequired
    case resume
    case transportConnected
    case activated
    case closeRequested
    case cleanupSucceeded
    case fail(SSHTerminalFailure)
}

public struct SSHTerminalStateMachine: Equatable, Sendable {
    public private(set) var state: SSHTerminalState

    public init(state: SSHTerminalState = .idle) {
        self.state = state
    }

    @discardableResult
    public mutating func apply(
        _ event: SSHTerminalStateEvent
    ) throws -> SSHTerminalState {
        let next = transition(from: state, event: event)
        guard let next else {
            throw CapsuleError.invalidTerminalStateTransition
        }
        state = next
        return next
    }

    private func transition(
        from state: SSHTerminalState,
        event: SSHTerminalStateEvent
    ) -> SSHTerminalState? {
        switch (state, event) {
        case (.idle, .start):
            .connecting
        case (.connecting, .trustRequired):
            .awaitingTrust
        case (.connecting, .credentialRequired):
            .awaitingCredential
        case (.awaitingTrust, .resume), (.awaitingCredential, .resume):
            .connecting
        case (.connecting, .transportConnected):
            .allocatingPTY
        case (.allocatingPTY, .activated):
            .active
        case (.connecting, .closeRequested),
             (.awaitingTrust, .closeRequested),
             (.awaitingCredential, .closeRequested),
             (.allocatingPTY, .closeRequested),
             (.active, .closeRequested):
            .closing
        case (.closing, .cleanupSucceeded):
            .closed
        case (.connecting, .fail(let failure)),
             (.awaitingTrust, .fail(let failure)),
             (.awaitingCredential, .fail(let failure)),
             (.allocatingPTY, .fail(let failure)),
             (.active, .fail(let failure)),
             (.closing, .fail(let failure)):
            .failed(failure)
        default:
            nil
        }
    }
}
