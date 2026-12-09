import UserNotifications

/// 每月 1 號早上 9 點提醒更新餘額和持股（本機通知，不經伺服器）。
enum Reminder {
    private static let id = "monthly-update"
    static let defaultsKey = "monthlyReminderOn"

    static func enable() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else { return false }
        let content = UNMutableNotificationContent()
        content.title = "OurSaving"
        content.body = "月初了，花 1 分鐘更新台新銀行餘額和持股吧"
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 9), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        return true
    }

    static func disable() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}
