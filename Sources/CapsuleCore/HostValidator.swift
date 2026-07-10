import Foundation

public enum HostValidator {
    public static func validate(
        _ host: Host,
        existingHosts: [Host],
        credentialReferences: [CredentialReference]
    ) throws {
        try validateConnection(host)
        guard credentialReferences.contains(where: { $0.id == host.credentialReferenceID }) else {
            throw CapsuleError.missingCredentialReference
        }
        guard !existingHosts.contains(where: { candidate in
            candidate.id != host.id
                && candidate.hostname.caseInsensitiveCompare(host.hostname) == .orderedSame
                && candidate.port == host.port
                && candidate.username == host.username
        }) else {
            throw CapsuleError.duplicateHost
        }
    }

    public static func validateConnection(_ host: Host) throws {
        guard !host.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CapsuleError.invalidHostName
        }
        guard isValidHostname(host.hostname) else {
            throw CapsuleError.invalidHostname
        }
        guard (1...65_535).contains(host.port) else {
            throw CapsuleError.invalidPort
        }
        let username = host.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty,
              username.utf8.count <= 255,
              !username.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw CapsuleError.invalidUsername
        }
    }

    private static func isValidHostname(_ value: String) -> Bool {
        let hostname = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hostname.isEmpty, hostname.count <= 253, !hostname.contains(where: { $0.isWhitespace }) else {
            return false
        }
        return hostname.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            guard !label.isEmpty, label.count <= 63 else { return false }
            return label.first.map { $0.isLetter || $0.isNumber } == true
                && label.last.map { $0.isLetter || $0.isNumber } == true
                && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }
    }
}
