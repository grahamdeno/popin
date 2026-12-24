import Foundation

/// What the last setup screen says: only what will really happen. Pure, unit tested.
struct SetupSummary: Equatable {
    var title: String
    var message: String
    /// Something the next event depends on is off, so the screen offers to turn it on.
    var needsPermission = false

    /// The next event, and whether it rings or gets the quiet notification.
    struct Next: Equatable {
        var title: String
        var time: String
        var rings: Bool
    }

    static func make(calendar: Bool, alarms: Bool, notifications: NotificationAccess, next: Next?,
                     leadMinutes: Int) -> SetupSummary {
        guard calendar else {
            return SetupSummary(title: "Pop In can't see your calendar",
                                message: "Allow Full Access to Calendars for Pop In in Settings. It only reads, and nothing leaves this iPhone.",
                                needsPermission: true)
        }
        guard alarms else {
            return SetupSummary(title: "Alarms are off",
                                message: "Turn on Alarms for Pop In in Settings so it can ring before your meetings.",
                                needsPermission: true)
        }
        guard let next else {
            return SetupSummary(title: "You're all set",
                                message: "Nothing in the next two days. Want to see what a meeting feels like?")
        }
        let upNext = "Next up: \(next.title), \(next.time)."
        if next.rings {
            return SetupSummary(title: "You're covered", message: "\(upNext) Pop In will ring \(leadMinutes) min before.")
        }
        if notifications == .allowed {
            return SetupSummary(title: "You're covered",
                                message: "\(upNext) You'll get a quiet notification \(leadMinutes) min before. Meetings with a video link ring.")
        }
        return SetupSummary(title: "Notifications are off",
                            message: "\(upNext) It won't ring, because only meetings with a video link do. Turn on notifications to hear about the rest.",
                            needsPermission: true)
    }
}
