import Foundation

/// LessWrong's classic Hacker News time-decay score, copied in behaviour from
/// `recalculateScore` in `packages/lesswrong/lib/scoring.ts`:
///
///     round((baseScore / (ageInHours + 2) ^ 1.15) * 1_000_000) / 1_000_000
///
/// The source does not clamp future timestamps. We clamp only that impossible
/// case so a bad clock cannot produce a NaN and scramble the feed.
public enum HotRanking {
    public static let ageOffsetHours: Double = 2
    public static let decayExponent: Double = 1.15
    public static let roundingScale: Double = 1_000_000

    public static func score(
        baseScore: Double,
        postedAt: Date,
        now: Date
    ) -> Double {
        let ageInHours = max(0, now.timeIntervalSince(postedAt) / 3_600)
        let raw = baseScore / pow(ageInHours + ageOffsetHours, decayExponent)
        return (raw * roundingScale).rounded() / roundingScale
    }

    public static func ranked<Item>(
        _ items: [Item],
        now: Date,
        baseScore: (Item) -> Double,
        postedAt: (Item) -> Date
    ) -> [Item] {
        let indexed = items.enumerated().map { index, item -> (Int, Item, Double, Date) in
            let date = postedAt(item)
            return (index, item, score(baseScore: baseScore(item), postedAt: date, now: now), date)
        }
        return indexed.sorted { left, right in
            if left.2 != right.2 { return left.2 > right.2 }
            if left.3 != right.3 { return left.3 > right.3 }
            return left.0 < right.0
        }.map(\.1)
    }
}
