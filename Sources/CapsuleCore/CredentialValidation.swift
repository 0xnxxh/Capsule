import Crypto
import Foundation

public enum CredentialValidation {
    private static let maximumPasswordBytes = 4 * 1_024
    private static let maximumPrivateKeyBytes = 1_024 * 1_024

    public static func validate(_ secret: CredentialSecret) throws {
        switch secret {
        case .password(let password):
            guard !password.isEmpty,
                  password.count <= maximumPasswordBytes,
                  String(data: password, encoding: .utf8) != nil else {
                throw CapsuleError.authenticationFailed
            }
        case .privateKey(let data, let passphrase):
            guard !data.isEmpty, data.count <= maximumPrivateKeyBytes else {
                throw CapsuleError.unsupportedPrivateKey
            }
            if let passphrase {
                guard passphrase.count <= maximumPasswordBytes,
                      String(data: passphrase, encoding: .utf8) != nil else {
                    throw CapsuleError.unsupportedPrivateKey
                }
            }
            do {
                _ = try Curve25519.Signing.PrivateKey(
                    sshEd25519: data,
                    decryptionKey: passphrase
                )
            } catch {
                throw CapsuleError.unsupportedPrivateKey
            }
        }
    }
}
