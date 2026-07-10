import Crypto
import Foundation

public enum CredentialValidation {
    public static func validate(_ secret: CredentialSecret) throws {
        switch secret {
        case .password(let password):
            guard !password.isEmpty, String(data: password, encoding: .utf8) != nil else {
                throw HostlightError.authenticationFailed
            }
        case .privateKey(let data, let passphrase):
            do {
                _ = try Curve25519.Signing.PrivateKey(
                    sshEd25519: data,
                    decryptionKey: passphrase
                )
            } catch {
                throw HostlightError.unsupportedPrivateKey
            }
        }
    }
}
