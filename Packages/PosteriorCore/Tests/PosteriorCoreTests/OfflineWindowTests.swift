import XCTest
@testable import PosteriorCore

final class OfflineWindowTests: XCTestCase {
    private let savedAt = Date(timeIntervalSince1970: 1_800_000_000)

    func testDefaultRetentionIsExactlySeventyTwoHours() {
        XCTAssertEqual(RetentionPeriod.allCases.map(\.days), [3, 7, 30])
        XCTAssertEqual(OfflineWindow.expiresAt(savedAt: savedAt), savedAt.addingTimeInterval(72 * 3_600))
        XCTAssertTrue(OfflineWindow.isExpired(at: OfflineWindow.expiresAt(savedAt: savedAt), savedAt: savedAt))
        XCTAssertFalse(OfflineWindow.isExpired(
            at: OfflineWindow.expiresAt(savedAt: savedAt).addingTimeInterval(-1),
            savedAt: savedAt
        ))
    }

    func testChosenPeriodsExpireAtTheirOwnBoundary() {
        for retention in RetentionPeriod.allCases {
            let expected = savedAt.addingTimeInterval(Double(retention.days) * 86_400)
            XCTAssertEqual(retention.expiresAt(savedAt: savedAt), expected)
            XCTAssertFalse(OfflineWindow.isExpired(
                at: expected.addingTimeInterval(-1),
                savedAt: savedAt,
                retention: retention
            ))
            XCTAssertTrue(OfflineWindow.isExpired(
                at: expected,
                savedAt: savedAt,
                retention: retention
            ))
        }
    }

    func testRemainingClampsAtZero() {
        XCTAssertEqual(OfflineWindow.remaining(at: savedAt, savedAt: savedAt), 72 * 3_600)
        XCTAssertEqual(OfflineWindow.remaining(at: savedAt.addingTimeInterval(24 * 3_600), savedAt: savedAt), 48 * 3_600)
        XCTAssertEqual(OfflineWindow.remaining(at: savedAt.addingTimeInterval(200 * 3_600), savedAt: savedAt), 0)
        XCTAssertEqual(
            OfflineWindow.remaining(at: savedAt, savedAt: savedAt, retention: .thirtyDays),
            30 * 86_400
        )
    }

    func testReminderMilestonesFollowTheChosenWindow() {
        XCTAssertEqual(RetentionPeriod.threeDays.reminderDaysLeft, [2, 1, 0])
        XCTAssertEqual(RetentionPeriod.sevenDays.reminderDaysLeft, [3, 1, 0])
        XCTAssertEqual(RetentionPeriod.thirtyDays.reminderDaysLeft, [14, 7, 3, 1, 0])

        let reminders = RetentionPeriod.sevenDays.reminderDates(savedAt: savedAt)
        XCTAssertEqual(reminders.map(\.daysLeft), [3, 1, 0])
        XCTAssertEqual(reminders[0].date, savedAt.addingTimeInterval(4 * 86_400))
        XCTAssertEqual(reminders[1].date, savedAt.addingTimeInterval(6 * 86_400))
        XCTAssertEqual(reminders[2].date, savedAt.addingTimeInterval(7 * 86_400))
    }

    func testThreeDayReminderDatesMatchTheOriginalHours() {
        let dates = OfflineWindow.reminderDates(savedAt: savedAt)
        XCTAssertEqual(dates.count, 3)
        XCTAssertEqual(dates[0], savedAt.addingTimeInterval(24 * 3_600))
        XCTAssertEqual(dates[1], savedAt.addingTimeInterval(48 * 3_600))
        XCTAssertEqual(dates[2], savedAt.addingTimeInterval(72 * 3_600))
        XCTAssertEqual(OfflineWindow.reminderElapsedHours, [24, 48, 72])
    }

    func testRetentionIsInferredFromStoredDates() {
        XCTAssertEqual(OfflineWindow.retention(savedAt: savedAt, expiresAt: savedAt.addingTimeInterval(3 * 86_400)), .threeDays)
        XCTAssertEqual(OfflineWindow.retention(savedAt: savedAt, expiresAt: savedAt.addingTimeInterval(7 * 86_400)), .sevenDays)
        XCTAssertEqual(OfflineWindow.retention(savedAt: savedAt, expiresAt: savedAt.addingTimeInterval(30 * 86_400)), .thirtyDays)
        XCTAssertNil(OfflineWindow.retention(savedAt: savedAt, expiresAt: nil))
    }
}
