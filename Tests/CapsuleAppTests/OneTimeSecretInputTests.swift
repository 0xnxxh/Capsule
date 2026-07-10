import XCTest
@testable import CapsuleApp

final class OneTimeSecretInputTests: XCTestCase {
    func testTakeCopiesSecretBeforeClearingInputState() {
        var input = "ONE-TIME-PASSPHRASE-CANARY"

        let submitted = OneTimeSecretInput.take(&input)

        XCTAssertEqual(submitted, "ONE-TIME-PASSPHRASE-CANARY")
        XCTAssertEqual(input, "")
    }
}
