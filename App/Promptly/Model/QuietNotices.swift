import Foundation

/// Whether iOS lets Pop In show notifications. Meetings that don't ring depend on it.
enum NotificationAccess: Equatable, Sendable {
    case notAsked, refused, allowed
}

/// Decides which notifications should be waiting. Pure, unit tested; NudgeService makes iOS match it.
enum QuietNotices {
    static let prefix = "nudge-"
    static let gentlePrefix = "nudge-gentle-"
    static let openID = "nudge-open-pop-in"
    /// iOS keeps 64 waiting notifications per app and drops the rest, so stay under it.
    static let limit = 60
    /// A notification this close is left as it is: removing it now could mean it never shows.
    static let settled: TimeInterval = 5

    struct Notice: Equatable, Sendable {
        var id: String
        var title: String
        var body: String
        var date: Date
        var thread: String
        /// Whether it may break through a Focus that allows time-sensitive notifications, with a sound.
        var urgent = true
    }

    /// Everything that should be waiting, soonest first: the quiet notification for each meeting that doesn't ring,
    /// the heads-up buzzes when they're on, and the reminder to open Pop In (always kept).
    static func plan(rings: [PlannedAlarm], buzzes: Bool, gentle: [PlannedAlarm], openBy: Date?, coveredUntil: String,
                     now: Date, limit: Int = limit) -> [Notice] {
        let soonest = now.addingTimeInterval(settled)
        var out = gentle.map { alarm -> Notice in
            let minutes = Int((alarm.meeting.start.timeIntervalSince(alarm.fireDate) / 60).rounded())
            return Notice(id: gentlePrefix + alarm.meeting.id, title: alarm.meeting.title,
                          body: minutes <= 0 ? "Starting now" : "Starts in \(minutes) min",
                          date: alarm.fireDate, thread: "pop-in-gentle")
        }
        if buzzes {
            for alarm in rings {
                for minutes in NudgeService.offsets {
                    out.append(Notice(id: "\(prefix)\(alarm.meeting.id)-\(minutes)", title: alarm.meeting.title,
                                      body: "Starts in \(minutes) min",
                                      date: alarm.meeting.start.addingTimeInterval(TimeInterval(-minutes * 60)),
                                      thread: "promptly-nudges"))
                }
            }
        }
        out = out.filter { $0.date > soonest }.sorted { $0.date < $1.date }
        guard let openBy, openBy > soonest else { return Array(out.prefix(limit)) }
        let open = Notice(id: openID, title: "Open Pop In to keep your alarms going",
                          body: "Your alarms are set until \(coveredUntil).", date: openBy, thread: "pop-in-open", urgent: false)
        return (Array(out.prefix(limit - 1)) + [open]).sorted { $0.date < $1.date }
    }

    /// Waiting notifications to remove: Pop In's own that are no longer planned, except a quiet one about to show.
    static func stale(pending: [String], planned: [Notice], gentle: [PlannedAlarm], now: Date) -> [String] {
        let keep = Set(planned.map(\.id)).union(
            gentle.filter { $0.fireDate <= now.addingTimeInterval(settled) }.map { gentlePrefix + $0.meeting.id })
        return pending.filter { $0.hasPrefix(prefix) && !keep.contains($0) }
    }

    /// Whether to show it while Pop In is on screen. A meeting that doesn't ring has nothing else to announce it;
    /// Pop In already buzzes for the heads-ups, and being open is what the reminder asks for.
    static func showsWhileOpen(_ id: String) -> Bool { id.hasPrefix(gentlePrefix) }
}
