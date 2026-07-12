import XCTest
import CapsuleCore
@testable import CapsuleApp

final class OneTimeSecretInputTests: XCTestCase {
    func testTakeCopiesSecretBeforeClearingInputState() {
        var input = "ONE-TIME-PASSPHRASE-CANARY"

        let submitted = OneTimeSecretInput.take(&input)

        XCTAssertEqual(submitted, "ONE-TIME-PASSPHRASE-CANARY")
        XCTAssertEqual(input, "")
    }

    func testRegistrySecretUsesPreClearValueExactlyOnce() async throws {
        var input = "REGISTRY-ONE-SHOT-CANARY"
        let immutable = OneTimeSecretInput.take(&input)
        let secret = try OneShotRegistrySecret(immutable)

        XCTAssertEqual(input, "")
        let consumed = try await secret.take()
        XCTAssertEqual(
            String(decoding: consumed, as: UTF8.self),
            "REGISTRY-ONE-SHOT-CANARY"
        )
        do {
            _ = try await secret.take()
            XCTFail("Expected one-shot secret consumption")
        } catch {
            XCTAssertEqual(error as? LocalRuntimeActionFailure, .requestStale)
        }
    }
}
