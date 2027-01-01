import XCTest
@testable import LessWrongCore

final class OfflineWindowTests: XCTestCase {
    private let savedAt = Date(timeIntervalSince1970: 1_800_000_000)

    func testExactlySeventyTwoHours() {
        XCTAssertEqual(OfflineWindow.expiresAt(savedAt: savedAt), savedAt.addingTimeInterval(72 * 3_600))
        XCTAssertTrue(OfflineWindow.isExpired(at: OfflineWindow.expiresAt(savedAt: savedAt), savedAt: savedAt))
        XCTAssertFalse(OfflineWindow.isExpired(
            at: OfflineWindow.expiresAt(savedAt: savedAt).addingTimeInterval(-1),
            savedAt: savedAt
        ))
    }

    func testRemainingClampsAtZero() {
        XCTAssertEqual(OfflineWindow.remaining(at: savedAt, savedAt: savedAt), 72 * 3_600)
        XCTAssertEqual(OfflineWindow.remaining(at: savedAt.addingTimeInterval(24 * 3_600), savedAt: savedAt), 48 * 3_600)
        XCTAssertEqual(OfflineWindow.remaining(at: savedAt.addingTimeInterval(200 * 3_600), savedAt: savedAt), 0)
    }

    func testReminderDatesAreTwentyFourHourSteps() {
        let dates = OfflineWindow.reminderDates(savedAt: savedAt)
        XCTAssertEqual(dates.count, 3)
        XCTAssertEqual(dates[0], savedAt.addingTimeInterval(24 * 3_600))
        XCTAssertEqual(dates[1], savedAt.addingTimeInterval(48 * 3_600))
        XCTAssertEqual(dates[2], savedAt.addingTimeInterval(72 * 3_600))
    }

    func testReminderHoursStayStable() {
        XCTAssertEqual(OfflineWindow.reminderElapsedHours, [24, 48, 72])
    }
}
