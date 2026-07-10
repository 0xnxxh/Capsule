import Foundation

public struct SSHProbeActivity: Equatable, Sendable {
    public var activeOperations: Int
    public var transportChannels: Int
    public var sessionChannels: Int
    public var peakOperations: Int

    public init(
        activeOperations: Int,
        transportChannels: Int,
        sessionChannels: Int,
        peakOperations: Int
    ) {
        self.activeOperations = activeOperations
        self.transportChannels = transportChannels
        self.sessionChannels = sessionChannels
        self.peakOperations = peakOperations
    }
}

public protocol SSHProbing: Sendable {
    func probe(
        host: Host,
        credential: CredentialSecret,
        unsavedPassphrase: Data?,
        knownHost: KnownHostRecord?,
        timeoutSeconds: Int
    ) async throws -> HostSnapshot

    func cancelAll() async
    func activity() async -> SSHProbeActivity
}
