import Foundation
import UserNotifications

/// Pop In's notifications: the quiet one for meetings that don't ring, the optional heads-up buzzes at 5 and 2 minutes
/// before a meeting that does, and the reminder to open Pop In. Focus may hold them back.
/// QuietNotices decides what should be waiting; this makes iOS match it.
final class NudgeService: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    static let offsets: [Int] = [5, 2]

    override init() {
        super.init()
        center.delegate = self
    }

    func requestAccess() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func access() async -> NotificationAccess {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .refused
        default: .allowed
        }
    }

    /// `rings`: alarm meetings, for the buzzes when `enabled`. `gentle`: one quiet notification at ring time for each
    /// meeting that doesn't ring. `uncovered`: the first alarm that couldn't be set yet.
    func sync(_ rings: [PlannedAlarm], enabled: Bool, gentle: [PlannedAlarm], uncovered: Date?, now: Date = .now) async {
        let planned = QuietNotices.plan(rings: rings, buzzes: enabled, gentle: gentle,
                                        openBy: AlarmHorizon.reminderDate(uncovered: uncovered, now: now),
                                        coveredUntil: uncovered?.formatted(.dateTime.weekday(.wide).month().day()) ?? "", now: now)
        let pending = await center.pendingNotificationRequests().map(\.identifier)
        center.removePendingNotificationRequests(
            withIdentifiers: QuietNotices.stale(pending: pending, planned: planned, gentle: gentle, now: now))
        for notice in planned {
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = notice.urgent ? .default : nil
            content.interruptionLevel = notice.urgent ? .timeSensitive : .active
            content.threadIdentifier = notice.thread
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: notice.date)
            // The same identifier replaces the one already waiting.
            try? await center.add(UNNotificationRequest(identifier: notice.id, content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }

    /// iOS hides notifications while Pop In is on screen unless it says otherwise.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(QuietNotices.showsWhileOpen(notification.request.identifier) ? [.banner, .list, .sound] : [])
    }
}
