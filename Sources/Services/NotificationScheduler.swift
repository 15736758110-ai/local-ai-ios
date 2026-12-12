import Foundation
import UserNotifications
import Combine

// 本地通知调度：到点提示当日热点新闻、天气与 GitHub 热门项目；点击通知回到对应页面查看来源。
// iOS 后台刷新由系统调度，时间不完全可控；远程推送通道不在第一版范围。
final class NotificationScheduler: ObservableObject {
    static let shared = NotificationScheduler()

    @Published var scheduledCount: Int = 0
    private let center = UNUserNotificationCenter.current()

    private init() {}

    // 申请通知权限；开关关闭时不请求、不排期。
    func requestAuthorization(enabled: Bool) {
        guard enabled else { return }
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // 清理已排期通知；设置关闭通知或后台刷新时调用，避免旧条目继续提醒。
    func clearScheduledNotifications() {
        center.removeAllPendingNotificationRequests()
        scheduledCount = 0
    }

    // 是否存在已排期通知；供设置页通知状态角标展示。
    var hasScheduledNotification: Bool {
        return scheduledCount > 0
    }

    // 通知标题字符数；供通知内容占用估算。
    static var reminderTitleCharacterCount: Int {
        return "本地热点与更新提醒".count
    }

    // 通知正文字符数；供通知内容占用估算。
    static var reminderBodyCharacterCount: Int {
        return "点击查看当日新闻、天气与 GitHub 热门开源项目。".count
    }

    // 当前待排期通知条数：供设置页通知状态展示。
    func pendingNotificationCount(completion: @escaping (Int) -> Void) {
        center.getPendingNotificationRequests { requests in
            DispatchQueue.main.async {
                completion(requests.count)
            }
        }
    }

    // 注册每日本地通知；第一版只排期通知条目，联网检索内容在后台刷新模块接入。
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
