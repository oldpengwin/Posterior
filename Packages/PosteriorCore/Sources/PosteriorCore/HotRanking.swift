import Foundation

/// LessWrong's classic Hacker News time-decay score, copied in behaviour from
/// `recalculateScore` in `packages/lesswrong/lib/scoring.ts`:
///
///     round(((baseScore + frontpageBonus + curatedBonus)
///             / (ageInHours + 2) ^ 1.15) * 1_000_000) / 1_000_000
///
/// The source's defaults are `frontpageBonus = 0` and `curatedBonus = 10`; a
/// frontpage or curated date only contributes its bonus when present.
/// The source does not clamp future timestamps. We clamp only that impossible
/// case so a bad clock cannot produce a NaN and scramble the feed.
public enum HotRanking {
    public static let ageOffsetHours: Double = 2
    public static let decayExponent: Double = 1.15
    public static let roundingScale: Double = 1_000_000
    public static let defaultFrontpageBonus: Double = 0
    public static let defaultCuratedBonus: Double = 10

    public static func score(
        baseScore: Double,
        postedAt: Date,
        now: Date,
        frontpageDate: Date? = nil,
        curatedDate: Date? = nil,
        frontpageBonus: Double = defaultFrontpageBonus,
        curatedBonus: Double = defaultCuratedBonus
    ) -> Double {
        let ageInHours = max(0, now.timeIntervalSince(postedAt) / 3_600)
        let bonus = (frontpageDate == nil ? 0 : frontpageBonus)
            + (curatedDate == nil ? 0 : curatedBonus)
        let raw = (baseScore + bonus) / pow(ageInHours + ageOffsetHours, decayExponent)
        return (raw * roundingScale).rounded() / roundingScale
    }

    public static func ranked<Item>(
        _ items: [Item],
        now: Date,
        baseScore: (Item) -> Double,
        postedAt: (Item) -> Date,
        frontpageDate: (Item) -> Date? = { _ in nil },
        curatedDate: (Item) -> Date? = { _ in nil },
        frontpageBonus: Double = defaultFrontpageBonus,
        curatedBonus: Double = defaultCuratedBonus
    ) -> [Item] {
        let indexed = items.enumerated().map { index, item -> (Int, Item, Double, Date) in
            let date = postedAt(item)
            let value = score(
                baseScore: baseScore(item),
                postedAt: date,
                now: now,
                frontpageDate: frontpageDate(item),
                curatedDate: curatedDate(item),
                frontpageBonus: frontpageBonus,
                curatedBonus: curatedBonus
            )
            return (index, item, value, date)
        }
        return indexed.sorted { left, right in
            if left.2 != right.2 { return left.2 > right.2 }
            if left.3 != right.3 { return left.3 > right.3 }
            return left.0 < right.0
        }.map(\.1)
    }
}
