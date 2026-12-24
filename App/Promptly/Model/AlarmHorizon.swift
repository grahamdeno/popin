import Foundation

/// How far ahead alarms are set. Home and the widget show the next 48 hours; alarms are set for seven days, so a
/// weekend without opening Pop In doesn't lose Monday's meeting. iOS doesn't promise a background refresh, so what's
/// set while Pop In runs may be all there is. Pure, unit tested.
enum AlarmHorizon {
    /// What Home, the widget and the clash pick work with.
    static let shown: TimeInterval = 48 * 3600
    /// Alarms are set this far ahead.
    static let planned: TimeInterval = 7 * 24 * 3600
    /// How far Pop In looks for a meeting that has no alarm yet, to know whether a reminder to open it is needed.
    static let looked: TimeInterval = 14 * 24 * 3600
    /// Slots the later meetings always get, however full the next 48 hours are with rings and their repeats.
    static let reservedSlots = 8

    /// Splits what the calendar returned into what's shown now and what only gets alarms.
    static func split(_ meetings: [Meeting], now: Date) -> (shown: [Meeting], later: [Meeting]) {
        let cutoff = now.addingTimeInterval(shown)
        return (meetings.filter { $0.start <= cutoff }, meetings.filter { $0.start > cutoff })
    }

    /// The alarms to set for later meetings, soonest first. `used` is how many the next 48 hours already take: they
    /// are planned first and never give up a slot. `uncovered` is the first alarm that isn't set, because it's past
    /// the seven days or there was no slot left.
    static func fill(_ later: [PlannedAlarm], used: Int, limit: Int, now: Date,
                     reserved: Int = reservedSlots) -> (kept: [PlannedAlarm], uncovered: Date?) {
        let sorted = later.sorted { $0.fireDate < $1.fireDate }
        let end = now.addingTimeInterval(planned)
        let slots = max(reserved, limit - used)
        let kept = Array(sorted.prefix { $0.fireDate <= end }.prefix(slots))
        return (kept, sorted.count > kept.count ? sorted[kept.count].fireDate : nil)
    }

    /// When to ask the person to open Pop In: 9 AM the day before the first alarm that isn't set. If that has passed,
    /// halfway to that alarm. Every run of Pop In plans again and moves this, so it only fires when Pop In hasn't run.
    static func reminderDate(uncovered: Date?, now: Date, calendar: Calendar = .current) -> Date? {
        guard let uncovered, uncovered > now else { return nil }
        if let dayBefore = calendar.date(byAdding: .day, value: -1, to: uncovered),
           let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: dayBefore),
           morning > now.addingTimeInterval(3600) {
            return morning
        }
        return now.addingTimeInterval(uncovered.timeIntervalSince(now) / 2)
    }
}
