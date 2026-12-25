import Foundation
import UserNotifications

/// 每日学习提醒（本地通知）。
final class NotificationService {
    static let shared = NotificationService()

    private let identifier = "com.cay.nihonlist.dailyReminder"

    func sync(enabled: Bool, hour: Int, minute: Int, completion: ((Bool) -> Void)? = nil) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard enabled else {
            DispatchQueue.main.async { completion?(true) }
            return
        }
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else {
                DispatchQueue.main.async { completion?(false) }
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "NihonList"
            content.body = "今天的学习任务还没完成"
            content.sound = .default

            var components = DateComponents()
            components.hour = max(0, min(23, hour))
            components.minute = max(0, min(59, minute))
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: self.identifier, content: content, trigger: trigger)
            center.add(request) { error in
                DispatchQueue.main.async { completion?(error == nil) }
            }
        }
    }

    /// 更新桌面图标角标。首次在桌面角标设置页开启时再请求角标权限，避免启动即弹窗。
    func updateBadge(
        count: Int,
        enabled: Bool,
        requestAuthorization: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        let center = UNUserNotificationCenter.current()
        let finish: (Bool) -> Void = { granted in
            DispatchQueue.main.async { completion?(granted) }
        }
        guard enabled, count > 0 else {
            center.setBadgeCount(0) { _ in finish(true) }
            return
        }
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                center.setBadgeCount(count) { error in finish(error == nil) }
            case .notDetermined where requestAuthorization:
                center.requestAuthorization(options: [.badge]) { granted, _ in
                    guard granted else {
                        finish(false)
                        return
                    }
                    center.setBadgeCount(count) { error in finish(error == nil) }
                }
            case .notDetermined:
                finish(true)
            default:
                finish(false)
            }
        }
    }
}
