import Foundation

public enum OfflineWindow {
    /// Three days is the product promise. Use absolute elapsed seconds so the
    /// window is identical across time zones and daylight-saving transitions.
    public static let duration: TimeInterval = 72 * 60 * 60

    public static let reminderElapsedHours: [Int] = [24, 48, 72]

    public static func expiresAt(savedAt: Date) -> Date {
        savedAt.addingTimeInterval(duration)
    }

    public static func remaining(at now: Date, savedAt: Date) -> TimeInterval {
        max(0, expiresAt(savedAt: savedAt).timeIntervalSince(now))
    }

    public static func isExpired(at now: Date, savedAt: Date) -> Bool {
        now >= expiresAt(savedAt: savedAt)
    }

    /// The three local-notification moments: two days left, one day left, and
    /// the moment the archive leaves the library.
    public static func reminderDates(savedAt: Date) -> [Date] {
        reminderElapsedHours.map { savedAt.addingTimeInterval(TimeInterval($0) * 3_600) }
    }
}
