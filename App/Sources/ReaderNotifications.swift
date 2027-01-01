import Foundation
import PosteriorCore
import UserNotifications

enum ReaderNotificationError: Error, Sendable {
    case notAuthorized
}

@MainActor
struct ReaderNotifications {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func requestAuthorization() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    func isAuthorized() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied, .notDetermined:
            return false
        @unknown default:
            return false
        }
    }

    func schedule(for article: OfflineArticle) async throws {
        guard let retention = article.retention else { return }
        guard await isAuthorized() else { throw ReaderNotificationError.notAuthorized }

        let identifiers = Self.identifiers(for: article.id)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)

        let reminders = retention.reminderDates(savedAt: article.savedAt)
        let now = Date()
        for reminder in reminders {
            guard reminder.date > now else { continue }
            let content = UNMutableNotificationContent()
            content.title = title(for: reminder.daysLeft)
            content.body = body(for: article, retention: retention, daysLeft: reminder.daysLeft)
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, reminder.date.timeIntervalSince(now)),
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: Self.identifier(for: article.id, daysLeft: reminder.daysLeft),
                content: content,
                trigger: trigger
            )
            try await center.add(request)
        }
    }

    func cancel(for id: String) async {
        let identifiers = Self.identifiers(for: id)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    private func title(for daysLeft: Int) -> String {
        switch daysLeft {
        case 0: return "Offline copy expired"
        case 1: return "1 day left to read"
        default: return "\(daysLeft) days left to read"
        }
    }

    private func body(for article: OfflineArticle, retention: RetentionPeriod, daysLeft: Int) -> String {
        if daysLeft == 0 {
            return "“\(article.title)” reached the end of its \(retention.days)-day offline window."
        }
        return article.title
    }

    private static func identifier(for id: String, daysLeft: Int) -> String {
        "offline.\(id).\(daysLeft)"
    }

    private static func identifiers(for id: String) -> [String] {
        var values = Set<Int>([24, 48, 72])
        for retention in RetentionPeriod.allCases {
            values.formUnion(retention.reminderDaysLeft)
        }
        return values.sorted().map { identifier(for: id, daysLeft: $0) }
    }
}
