import DaykeepDomain
import Foundation
import UserNotifications

/// Wraps `UNUserNotificationCenter`.
@MainActor public final class UserNotificationsAdapter: NSObject, Notifying, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current(), calendar: Calendar
    /// Called with a notification's id and the button that was pressed.
    public var onAction: ((String, NotificationAction) -> Void)?

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
        super.init()
        center.delegate = self
        let done = UNNotificationAction(identifier: NotificationAction.done.rawValue, title: "Done")
        let snooze = UNNotificationAction(identifier: NotificationAction.snooze.rawValue, title: "In 10 minutes")
        let hour = UNNotificationAction(identifier: NotificationAction.snoozeHour.rawValue, title: "In 1 hour")
        let morning = UNNotificationAction(identifier: NotificationAction.snoozeMorning.rawValue, title: "Tomorrow morning")
        let move = UNNotificationAction(identifier: NotificationAction.moveLeft.rawValue, title: "Move what’s left to tomorrow")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "reminder", actions: [done, snooze, hour, morning], intentIdentifiers: []),
            UNNotificationCategory(identifier: "evening", actions: [move], intentIdentifiers: []),
        ])
    }

    public func access() async -> NotificationAccess {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .unknown
        case .denied: .denied
        default: .allowed
        }
    }

    public func requestAccess() async { _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge]) }

    public func replaceQueue(with plans: [PlannedNotification]) async {
        let ids = Set(plans.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: await center.pendingNotificationRequests().map(\.identifier).filter { !ids.contains($0) })
        for plan in plans { // adding an id that is already waiting replaces it
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: plan.date)
            try? await center.add(request(plan, UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }

    public func showNow(_ plan: PlannedNotification) async { try? await center.add(request(plan, nil)) }
    public func delivered() async -> Set<String> { Set(await center.deliveredNotifications().map(\.request.identifier)) }

    private func request(_ plan: PlannedNotification, _ trigger: UNNotificationTrigger?) -> UNNotificationRequest {
        let c = UNMutableNotificationContent()
        c.title = plan.title; c.body = plan.body; c.sound = plan.sound == .silent ? nil : plan.sound.file.map { UNNotificationSound(named: UNNotificationSoundName($0)) } ?? .default
        switch plan.kind {
        case .task, .rule, .again, .ruleAgain: c.categoryIdentifier = "reminder"
        case .evening: c.categoryIdentifier = "evening"
        case .morning, .missed, .review: break
        }
        return UNNotificationRequest(identifier: plan.id, content: c, trigger: trigger)
    }

    /// Show the banner even while Daykeep is in front.
    public nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    public nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier, action = NotificationAction(rawValue: response.actionIdentifier) ?? .open
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else { return }
        await MainActor.run { onAction?(id, action) }
    }
}
