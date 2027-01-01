import Foundation
import LessWrongCore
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
        guard article.expiresAt != nil else { return }
        guard await isAuthorized() else { throw ReaderNotificationError.notAuthorized }

        let identifiers = Self.identifiers(for: article.id)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)

        let dates = OfflineWindow.reminderDates(savedAt: article.savedAt)
        let hours = OfflineWindow.reminderElapsedHours
        let now = Date()
        for (date, hour) in zip(dates, hours) {
            guard date > now else { continue }
            let content = UNMutableNotificationContent()
            content.title = title(for: hour)
            content.body = body(for: article, hour: hour)
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, date.timeIntervalSince(now)),
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: Self.identifier(for: article.id, hour: hour),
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

    private func title(for hour: Int) -> String {
        switch hour {
        case 24: return "2 days left to read"
        case 48: return "1 day left to read"
        default: return "Offline copy expired"
        }
    }

    private func body(for article: OfflineArticle, hour: Int) -> String {
        switch hour {
        case 24, 48:
            return article.title
        default:
            return "“\(article.title)” reached the end of its 3-day offline window."
        }
    }

    private static func identifier(for id: String, hour: Int) -> String {
        "offline.\(id).\(hour)"
    }

    private static func identifiers(for id: String) -> [String] {
        OfflineWindow.reminderElapsedHours.map { identifier(for: id, hour: $0) }
    }
}
