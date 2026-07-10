import Foundation

public enum HostValidator {
    public static func validate(
        _ host: Host,
        existingHosts: [Host],
        credentialReferences: [CredentialReference]
    ) throws {
        guard !host.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HostlightError.invalidHostName
        }
        guard isValidHostname(host.hostname) else {
            throw HostlightError.invalidHostname
        }
        guard (1...65_535).contains(host.port) else {
            throw HostlightError.invalidPort
        }
        guard !host.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HostlightError.invalidUsername
        }
        guard credentialReferences.contains(where: { $0.id == host.credentialReferenceID }) else {
            throw HostlightError.missingCredentialReference
        }
        guard !existingHosts.contains(where: { candidate in
            candidate.id != host.id
                && candidate.hostname.caseInsensitiveCompare(host.hostname) == .orderedSame
                && candidate.port == host.port
                && candidate.username == host.username
        }) else {
            throw HostlightError.duplicateHost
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
