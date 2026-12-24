import XCTest
@testable import Promptly

/// Meetings that don't ring get a notification that really shows, and alarms last longer than a weekend.
/// The clock starts on a Friday at 4 PM.
final class AlertCoverageTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()
    private func date(_ day: Int, _ h: Int, _ m: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: h, minute: m))!   // Jan 8, 2027 is a Friday
    }
    private lazy var friday = date(8, 16)
    private func meeting(_ id: String, _ start: Date, minutes: Double = 30) -> Meeting {
        Meeting(id: id, eventID: id, title: id, start: start, end: start.addingTimeInterval(minutes * 60),
                calendarID: "work", joinURL: nil)
    }
    private func alarms(_ meetings: [Meeting]) -> [PlannedAlarm] {
        AlarmPlanner.plan(meetings: meetings, leadMinutes: 1, now: friday, cleared: [], limit: .max)
    }

    // MARK: Seven days of alarms

    func testMondayMorningGetsItsAlarmOnFriday() {
        let parts = AlarmHorizon.split([meeting("sat", date(9, 10)), meeting("mon", date(11, 9))], now: friday)
        XCTAssertEqual(parts.shown.map(\.id), ["sat"], "Home keeps to 48 hours")
        XCTAssertEqual(parts.later.map(\.id), ["mon"])
        let fill = AlarmHorizon.fill(alarms(parts.later), used: 1, limit: 24, now: friday)
        XCTAssertEqual(fill.kept.map(\.fireDate), [date(11, 8, 59)])
        XCTAssertNil(fill.uncovered)
    }

    func testAlarmsStopAtSevenDaysAndSayWhatIsMissing() {
        let fill = AlarmHorizon.fill(alarms([meeting("thu", date(14, 9)), meeting("next mon", date(18, 9))]), used: 0, limit: 24, now: friday)
        XCTAssertEqual(fill.kept.map(\.meeting.id), ["thu"])
        XCTAssertEqual(fill.uncovered, date(18, 8, 59))
    }

    func testBusyCalendarKeepsTheSoonestAndAlwaysSomeLaterOnes() {
        let many = (0..<20).map { meeting("m\($0)", date(11, 8).addingTimeInterval(Double($0) * 3600)) }
        XCTAssertEqual(AlarmHorizon.fill(alarms(many), used: 10, limit: 24, now: friday).kept.map(\.meeting.id), (0..<14).map { "m\($0)" })
        let full = AlarmHorizon.fill(alarms(many), used: 24, limit: 24, now: friday)
        XCTAssertEqual(full.kept.map(\.meeting.id), (0..<AlarmHorizon.reservedSlots).map { "m\($0)" })
        XCTAssertEqual(full.uncovered, many[AlarmHorizon.reservedSlots].start.addingTimeInterval(-60))
    }

    /// A later meeting ends an earlier one's repeats but takes no repeat slots until it's within 48 hours.
    func testLaterMeetingsGetNoRepeatsYetButStillEndEarlierOnes() {
        let near = meeting("near", date(10, 15, 30), minutes: 120), later = meeting("later", date(10, 16, 30), minutes: 120)
        let anchors = MissedAlarmRule.anchors(meetings: [near, later], cleared: [], snoozeRings: [:], leadMinutes: 1, now: friday)
        let repeats = MissedAlarmRule.repeatAlarms(anchors: anchors, dismissed: ["later"], now: friday, budget: 24)
        XCTAssertFalse(repeats.isEmpty)
        for r in repeats {
            XCTAssertEqual(r.meeting.id, "near")
            XCTAssertLessThanOrEqual(r.fireDate.addingTimeInterval(MissedAlarmRule.alertLength), date(10, 16, 29))
        }
    }

    // MARK: The reminder to open Pop In

    func testReminderComesTheMorningBeforeTheFirstMissingAlarm() {
        XCTAssertEqual(AlarmHorizon.reminderDate(uncovered: date(18, 8, 59), now: friday, calendar: calendar), date(17, 9))
        XCTAssertNil(AlarmHorizon.reminderDate(uncovered: nil, now: friday, calendar: calendar), "Nothing missing, nothing to say")
    }

    func testReminderStillComesInTimeWhenThatMorningHasPassed() {
        XCTAssertEqual(AlarmHorizon.reminderDate(uncovered: date(9, 10), now: friday, calendar: calendar), date(9, 1))
    }

    // MARK: Notifications

    private func plan(gentle: [Meeting], rings: [Meeting] = [], buzzes: Bool = false, openBy: Date? = nil) -> [QuietNotices.Notice] {
        QuietNotices.plan(rings: alarms(rings), buzzes: buzzes, gentle: alarms(gentle), openBy: openBy, missingFrom: "Monday", now: friday)
    }

    func testAnEventThatDoesNotRingGetsOneNotificationAtRingTime() {
        let notices = plan(gentle: [meeting("Dentist", date(8, 17))])
        XCTAssertEqual(notices.map(\.title), ["Dentist"])
        XCTAssertEqual(notices.map(\.body), ["Starts in 1 min"])
        XCTAssertEqual(notices.map(\.date), [date(8, 16, 59)])
    }

    func testTheReminderIsKeptWhenThereAreTooManyNotifications() {
        let many = (0..<80).map { meeting("m\($0)", date(9, 8).addingTimeInterval(Double($0) * 1800)) }
        let notices = plan(gentle: [], rings: many, buzzes: true, openBy: date(17, 9))
        XCTAssertEqual(notices.count, QuietNotices.limit)
        XCTAssertEqual(notices.last?.id, QuietNotices.openID)
        XCTAssertEqual(notices.last?.body, "Meetings from Monday on have no alarm yet.")
        XCTAssertEqual(notices.first?.date, date(9, 7, 55))
    }

    /// Pop In plans again every half minute while open; a notification due in the next seconds must survive that.
    func testPlanningAgainNeverRemovesANotificationAboutToShow() {
        let soon = [PlannedAlarm(id: UUID(), meeting: meeting("Dentist", friday.addingTimeInterval(63)),
                                 fireDate: friday.addingTimeInterval(3), countdownSeconds: nil)]
        let notices = QuietNotices.plan(rings: [], buzzes: false, gentle: soon, openBy: nil, missingFrom: "", now: friday)
        XCTAssertTrue(notices.isEmpty)
        let stale = QuietNotices.stale(pending: ["nudge-gentle-Dentist", "nudge-gentle-Old", "other"], planned: notices, gentle: soon, now: friday)
        XCTAssertEqual(stale, ["nudge-gentle-Old"])
    }

    func testOnlyQuietEventsShowWhilePopInIsOpen() {
        XCTAssertTrue(QuietNotices.showsWhileOpen("nudge-gentle-Dentist"))
        XCTAssertFalse(QuietNotices.showsWhileOpen("nudge-Standup-5"))
        XCTAssertFalse(QuietNotices.showsWhileOpen(QuietNotices.openID))
    }

    // MARK: The last setup screen

    private func summary(calendar: Bool = true, alarms: Bool = true, notifications: NotificationAccess = .allowed,
                         rings: Bool? = nil) -> SetupSummary {
        SetupSummary.make(calendar: calendar, alarms: alarms, notifications: notifications,
                          next: rings.map { .init(title: "Dentist", time: "5:52 AM", rings: $0) }, leadMinutes: 1)
    }

    func testSetupPromisesARingOnlyWhenItWillRing() {
        XCTAssertEqual(summary(rings: true).message, "Next up: Dentist, 5:52 AM. Pop In will ring 1 min before.")
        XCTAssertEqual(summary(rings: false).title, "You're covered")
        for s in [summary(rings: false), summary(notifications: .refused, rings: false), summary(alarms: false, rings: true),
                  summary(calendar: false)] {
            XCTAssertFalse(s.message.contains("Pop In will ring"), s.message)
        }
    }

    func testSetupNeverSaysCoveredWhenSomethingWasRefused() {
        for s in [summary(calendar: false), summary(calendar: false, alarms: false), summary(alarms: false, rings: true),
                  summary(alarms: false), summary(notifications: .refused, rings: false), summary(notifications: .notAsked, rings: false)] {
            XCTAssertTrue(s.needsPermission, s.title)
            XCTAssertFalse(["You're covered", "You're all set"].contains(s.title), s.title)
        }
        XCTAssertFalse(summary(notifications: .refused, rings: true).needsPermission, "The next meeting still rings")
        XCTAssertEqual(summary().title, "You're all set")
    }
}
