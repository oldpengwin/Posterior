import XCTest
@testable import Posterior

final class NoteSpeechLogicTests: XCTestCase {
    func testPureSpeechLogicChecks() {
        let failures = NoteSpeechLogicChecks.failures()
        XCTAssertTrue(
            failures.isEmpty,
            "speech logic checks failed:\n\(failures.joined(separator: "\n"))"
        )
    }
}
