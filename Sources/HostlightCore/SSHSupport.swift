import Citadel

final class SSHAuthenticationBox: @unchecked Sendable {
    let method: SSHAuthenticationMethod

    init(_ method: SSHAuthenticationMethod) {
        self.method = method
    }
}

extension Duration {
    var hostlightMilliseconds: Double {
        Double(components.seconds) * 1_000
            + Double(components.attoseconds) / 1_000_000_000_000_000
    }
}
