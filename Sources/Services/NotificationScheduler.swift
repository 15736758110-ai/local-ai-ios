import Foundation
import UserNotifications
import Combine

final class NotificationScheduler: ObservableObject {
    static let shared = NotificationScheduler()

    @Published var scheduledCount: Int = 0
    private let center = UNUserNotificationCenter.current()

    private init() {}

    func requestAuthorization(enabled: Bool) {
        guard enabled else { return }
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func clearScheduledNotifications() {
        center.removeAllPendingNotificationRequests()
        scheduledCount = 0
    }

    func scheduleDailySummary(enabled: Bool) {
        center.removeAllPendingNotificationRequests()
        guard enabled else {
            scheduledCount = 0
            return
        }

        let content = UNMutableNotificationContent()
        content.title = "本地热点与更新提醒"
        content.body = "点击查看当日新闻、天气与 GitHub 热门开源项目。"
        content.sound = UNNotificationSound.default

        var dateComponents = DateComponents()
        dateComponents.hour = 9
        dateComponents.minute = 0
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)

        let request = UNNotificationRequest(identifier: "daily-summary", content: content, trigger: trigger)
        center.add(request) { [weak self] error in
            DispatchQueue.main.async {
                self?.scheduledCount = error == nil ? 1 : 0
            }
        }
    }
}
