import Foundation

/// The retention period chosen at save time. Three days is the default the
/// product started with; seven and thirty days are the other explicit choices.
public enum RetentionPeriod: Int, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case threeDays = 3
    case sevenDays = 7
    case thirtyDays = 30

    public var id: Int { rawValue }
    public var days: Int { rawValue }
    public var seconds: TimeInterval { Double(rawValue) * 86_400 }
    public var title: String { "\(rawValue) days" }

    /// Notification moments, expressed as days remaining. Zero means the
    /// expiry moment itself. We never spam every day of a thirty-day window.
    public var reminderDaysLeft: [Int] {
        switch self {
        case .threeDays: return [2, 1, 0]
        case .sevenDays: return [3, 1, 0]
        case .thirtyDays: return [14, 7, 3, 1, 0]
        }
    }

    public func expiresAt(savedAt: Date) -> Date {
        savedAt.addingTimeInterval(seconds)
    }

    public func reminderDates(savedAt: Date) -> [Reminder] {
        reminderDaysLeft.map { daysLeft in
            Reminder(
                date: savedAt.addingTimeInterval(Double(rawValue - daysLeft) * 86_400),
                daysLeft: daysLeft
            )
        }
    }

    public struct Reminder: Sendable, Equatable {
        public let date: Date
        public let daysLeft: Int

        public init(date: Date, daysLeft: Int) {
            self.date = date
            self.daysLeft = daysLeft
        }
    }
}

public enum OfflineWindow {
    /// Three-day default retained for the original API and tests.
    public static let duration: TimeInterval = 3 * 24 * 60 * 60
    public static let defaultRetention: RetentionPeriod = .threeDays

    public static let reminderElapsedHours: [Int] = [24, 48, 72]

    public static func expiresAt(savedAt: Date) -> Date {
        defaultRetention.expiresAt(savedAt: savedAt)
    }

    public static func expiresAt(savedAt: Date, retention: RetentionPeriod) -> Date {
        retention.expiresAt(savedAt: savedAt)
    }

    public static func remaining(at now: Date, savedAt: Date) -> TimeInterval {
        max(0, expiresAt(savedAt: savedAt).timeIntervalSince(now))
    }

    public static func remaining(at now: Date, savedAt: Date, retention: RetentionPeriod) -> TimeInterval {
        max(0, retention.expiresAt(savedAt: savedAt).timeIntervalSince(now))
    }

    public static func isExpired(at now: Date, savedAt: Date) -> Bool {
        now >= expiresAt(savedAt: savedAt)
    }

    public static func isExpired(at now: Date, savedAt: Date, retention: RetentionPeriod) -> Bool {
        now >= retention.expiresAt(savedAt: savedAt)
    }

    /// The original three-day notification schedule.
    public static func reminderDates(savedAt: Date) -> [Date] {
        defaultRetention.reminderDates(savedAt: savedAt).map(\.date)
    }

    /// Infers the chosen period from the stored dates. Older 3-day archives
    /// resolve to `.threeDays`; the permanent EPUB case returns nil.
    public static func retention(savedAt: Date, expiresAt: Date?) -> RetentionPeriod? {
        guard let expiresAt else { return nil }
        let days = Int((expiresAt.timeIntervalSince(savedAt) / 86_400).rounded())
        return RetentionPeriod(rawValue: days)
    }
}
