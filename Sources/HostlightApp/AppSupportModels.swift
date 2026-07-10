import Foundation
import HostlightCore

struct HostHealth {
    enum State: Equatable {
        case healthy
        case warning
        case offline
        case unknown
    }

    let state: State
    let reason: String
    let sortOrder: Int

    init(snapshot: HostSnapshot?) {
        guard let snapshot else {
            state = .unknown
            reason = "Never refreshed"
            sortOrder = 2
            return
        }
        if let failure = snapshot.failure {
            state = .offline
            reason = failure.message
            sortOrder = 0
            return
        }
        let elevated = [snapshot.cpuPercent, snapshot.memoryPercent, snapshot.diskPercent]
            .compactMap { $0 }
            .first { $0 >= 85 }
        if elevated != nil {
            state = .warning
            reason = "A health metric is above 85%"
            sortOrder = 1
        } else if snapshot.fieldErrors.isEmpty {
            state = .healthy
            reason = "Read-only probe succeeded"
            sortOrder = 3
        } else {
            state = .unknown
            reason = snapshot.fieldErrors.values.sorted().first ?? "Some metrics are unknown"
            sortOrder = 2
        }
    }

    var isUnhealthy: Bool { state == .offline || state == .warning || state == .unknown }
}

struct HostDraft: Identifiable {
    let id = UUID()
    var hostID: UUID?
    var name = ""
    var hostname = ""
    var port = 22
    var username = ""
    var group = ""
    var tags = ""
    var environment: HostEnvironment = .development
    var defaultRemotePath = ""
    var credential = CredentialDraft()
    var replaceCredential = false

    init() {}

    init(host: HostlightCore.Host, reference: CredentialReference?) {
        hostID = host.id
        name = host.name
        hostname = host.hostname
        port = host.port
        username = host.username
        group = host.group
        tags = host.tags.joined(separator: ", ")
        environment = host.environment
        defaultRemotePath = host.defaultRemotePath
        credential.displayName = reference?.displayName ?? "Existing credential"
        credential.kind = reference?.kind ?? .password
    }

    func makeHost(credentialReferenceID: UUID) -> HostlightCore.Host {
        HostlightCore.Host(
            id: hostID ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            hostname: hostname.trimmingCharacters(in: .whitespacesAndNewlines),
            port: port,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            credentialReferenceID: credentialReferenceID,
            group: group.trimmingCharacters(in: .whitespacesAndNewlines),
            tags: tags.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty },
            environment: environment,
            defaultRemotePath: defaultRemotePath.trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: Date()
        )
    }
}

struct CredentialDraft {
    var displayName = ""
    var kind: CredentialKind = .password
    var password = ""
    var privateKey = ""
    var passphrase = ""
    var savePassphrase = false

    func makeSecret() throws -> CredentialSecret {
        switch kind {
        case .password:
            return .password(Data(password.utf8))
        case .privateKey:
            return .privateKey(Data(privateKey.utf8), savedPassphrase: nil)
        case .privateKeyWithPassphrase:
            guard !passphrase.isEmpty else { throw HostlightError.unsupportedPrivateKey }
            return .privateKey(
                Data(privateKey.utf8),
                savedPassphrase: savePassphrase ? Data(passphrase.utf8) : nil
            )
        }
    }

    func makeValidationSecret() throws -> CredentialSecret {
        switch kind {
        case .password:
            return .password(Data(password.utf8))
        case .privateKey:
            return .privateKey(Data(privateKey.utf8), savedPassphrase: nil)
        case .privateKeyWithPassphrase:
            guard !passphrase.isEmpty else { throw HostlightError.unsupportedPrivateKey }
            return .privateKey(Data(privateKey.utf8), savedPassphrase: Data(passphrase.utf8))
        }
    }
}
