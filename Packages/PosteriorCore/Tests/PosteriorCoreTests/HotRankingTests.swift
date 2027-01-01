import XCTest
@testable import PosteriorCore

final class HotRankingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testAgeTwoOffsetAndExponentMatchLessWrongSource() {
        let postedAt = now.addingTimeInterval(-10 * 3_600)
        let expected = (100.0 / pow(12.0, 1.15) * 1_000_000).rounded() / 1_000_000
        XCTAssertEqual(HotRanking.score(baseScore: 100, postedAt: postedAt, now: now), expected, accuracy: 0.000_001)
    }

    func testHigherKarmaBeatsOlderPostAtSameAge() {
        let postedAt = now.addingTimeInterval(-5 * 3_600)
        let low = HotRanking.score(baseScore: 20, postedAt: postedAt, now: now)
        let high = HotRanking.score(baseScore: 80, postedAt: postedAt, now: now)
        XCTAssertGreaterThan(high, low)
    }

    func testFreshPostBeatsOlderEqualScore() {
        let fresh = HotRanking.score(baseScore: 50, postedAt: now, now: now)
        let old = HotRanking.score(baseScore: 50, postedAt: now.addingTimeInterval(-48 * 3_600), now: now)
        XCTAssertGreaterThan(fresh, old)
    }

    func testFutureTimestampIsBoundedAndFinite() {
        let score = HotRanking.score(
            baseScore: 100,
            postedAt: now.addingTimeInterval(24 * 3_600),
            now: now
        )
        XCTAssertTrue(score.isFinite)
        XCTAssertEqual(score, (100.0 / pow(2.0, 1.15) * 1_000_000).rounded() / 1_000_000, accuracy: 0.000_001)
    }

    func testNegativeKarmaIsPreserved() {
        let postedAt = now.addingTimeInterval(-3 * 3_600)
        let negative = HotRanking.score(baseScore: -10, postedAt: postedAt, now: now)
        let zero = HotRanking.score(baseScore: 0, postedAt: postedAt, now: now)
        XCTAssertLessThan(negative, zero)
    }

    func testCuratedBonusMatchesLessWrongRecalculateScore() {
        let postedAt = now.addingTimeInterval(-10 * 3_600)
        let expected = (110.0 / pow(12.0, 1.15) * 1_000_000).rounded() / 1_000_000
        let score = HotRanking.score(
            baseScore: 100,
            postedAt: postedAt,
            now: now,
            curatedDate: now.addingTimeInterval(-9 * 3_600)
        )
        XCTAssertEqual(score, expected, accuracy: 0.000_001)
        XCTAssertEqual(HotRanking.defaultCuratedBonus, 10)
    }

    func testFrontpageBonusIsZeroByDefaultAndDatesAreRequired() {
        let postedAt = now.addingTimeInterval(-10 * 3_600)
        let plain = HotRanking.score(baseScore: 100, postedAt: postedAt, now: now)
        let frontpage = HotRanking.score(
            baseScore: 100,
            postedAt: postedAt,
            now: now,
            frontpageDate: now.addingTimeInterval(-9 * 3_600)
        )
        XCTAssertEqual(plain, frontpage)
        XCTAssertEqual(HotRanking.defaultFrontpageBonus, 0)
    }

    func testRankedUsesCuratedBonusWhenPresent() {
        struct Item {
            let id: String
            let base: Double
            let curated: Date?
        }
        let date = now.addingTimeInterval(-3_600)
        let items = [
            Item(id: "plain", base: 101, curated: nil),
            Item(id: "curated", base: 100, curated: now),
        ]
        let ranked = HotRanking.ranked(
            items,
            now: now,
            baseScore: \.base,
            postedAt: { _ in date },
            curatedDate: \.curated
        )
        XCTAssertEqual(ranked.map(\.id), ["curated", "plain"])
    }

    func testRankedSortsAndKeepsTieOrderDeterministic() {
        struct Item {
            let id: String
            let base: Double
            let date: Date
        }
        let date = now.addingTimeInterval(-3_600)
        let items = [
            Item(id: "a", base: 10, date: date),
            Item(id: "b", base: 10, date: date),
            Item(id: "c", base: 80, date: date),
        ]
        let ranked = HotRanking.ranked(items, now: now, baseScore: \.base, postedAt: \.date)
        XCTAssertEqual(ranked.map(\.id), ["c", "a", "b"])
    }

    func testEmptyCollection() {
        let ranked: [Int] = HotRanking.ranked([], now: now, baseScore: { _ in 1 }, postedAt: { _ in now })
        XCTAssertTrue(ranked.isEmpty)
    }
}
