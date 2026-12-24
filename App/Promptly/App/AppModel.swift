import BackgroundTasks
import EventKit
import Observation
import SwiftUI
import UIKit

/// Holds the meetings, settings and permissions, and keeps AlarmKit in step with the calendar.
@MainActor
@Observable
final class AppModel {
    static let refreshTaskID = "com.grahamdeno.promptly.refresh"

    @ObservationIgnored let calendarService = CalendarService()
    @ObservationIgnored let alarmService = AlarmService()
    @ObservationIgnored let nudgeService = NudgeService()
    /// Pop In Pro (observable, so views update when it unlocks).
    let store = ProStore()
    /// Shows the Pro sheet from anywhere a locked choice is tapped.
    var showPro = false
    @ObservationIgnored let prefs: Prefs
    @ObservationIgnored private var storeObserver: NSObjectProtocol?

    /// The next 48 hours: what Home, the widget and the clash pick show.
    var meetings: [Meeting] = []
    /// Meetings after that. They only get alarms and quiet notifications (see AlarmHorizon).
    @ObservationIgnored private var laterMeetings: [Meeting] = []
    /// Pretend meetings from the "Check the alarm" buttons, so the test also shows the bubble and the takeover.
    var testMeetings: [Meeting] = []
    /// Alarms for the test meetings (kept with the meeting alarms so the same open/closed rules apply).
    @ObservationIgnored private var testPlanned: [PlannedAlarm] = []
    /// True while Pop In is on screen. Then Pop In itself takes over at ring time, so Apple's alarm (and its banner
    /// and Lock Screen card) is held back for meetings in the next 20 minutes, and put back the moment Pop In leaves
    /// the screen or the phone locks.
    @ObservationIgnored private var isForeground = false
    static let openQuietWindow: TimeInterval = 20 * 60
    /// Set while the settings sheet is open, so a takeover waits until it closes.
    @ObservationIgnored var settingsOpen = false
    var calendars: [CalendarInfo] = []
    var calendarAuthorized = false
    var alarmsAuthorized = false
    /// Meetings that don't ring get a quiet notification, which iOS shows only when this is allowed.
    /// Read as Pop In opens; until then Home doesn't claim they're off.
    var notifications: NotificationAccess = .allowed
    var onboarded: Bool
    var cleared: Set<String>
    /// The cleared meetings that were skipped with Not going, so they can come back until they start (item 7.2).
    var skipped: Set<String> = []
    /// Story 1.4: meetings the owner popped themselves.
    var popped: Set<String> = []
    /// Story 1.1: meetings dropped by a clash pick. No alarm; a quiet line with Join on Home.
    var clashDropped: Set<String> = []
    /// Story 1.1: same-minute meetings the owner chose to keep ringing together.
    var clashKeptBoth: Set<String> = []
    /// The meeting shown full screen on the Now screen.
    var arrived: Meeting?
    /// A meeting link waiting for the view to open it.
    var linkToOpen: URL?
    /// Increments each time a meeting is joined or cleared; the bubble pops on change.
    var popCount = 0
    /// Increments on "Not going"; the bubble deflates quietly instead of popping (popping means join).
    var skipCount = 0
    var taughtPop: Bool
    var syncProblem: String?
    /// For the settings screen's alarm check.
    var nextAlarm: Date?
    var scheduledAlarms = 0
    var testMessage: String?

    var leadMinutes: Int {
        didSet { prefs.leadMinutes = leadMinutes; Task { await syncAlarms() } }
    }
    var ballStyle: BallStyle {
        didSet { prefs.ballStyle = ballStyle }
    }
    var countdownCard: Bool {
        didSet { prefs.countdownCard = countdownCard; Task { await syncAlarms() } }
    }
    // MARK: Try a theme, and New this month

    /// Whether this theme can be used now: owned, or today's one-day trial.
    func canUse(_ palette: GumPalette) -> Bool {
        guard GumPalette.available.contains(palette) else { return false }   // not released yet
        return store.unlocks(palette)
            || ThemeTrial.active(theme: palette.rawValue, day: ThemeTrial.today(), trialTheme: prefs.trialTheme, trialDay: prefs.trialDay)
    }

    /// A free user hasn't tried this theme yet.
    func canTry(_ palette: GumPalette) -> Bool {
        palette.isPro && !store.isPro && !prefs.triedThemes.contains(palette.rawValue)
    }

    /// Use a Pro theme for the rest of today. Once per theme.
    func tryTheme(_ palette: GumPalette, apply: Bool = true) {
        guard canTry(palette) else { showPro = true; return }
        prefs.triedThemes.insert(palette.rawValue)
        prefs.trialTheme = palette.rawValue
        prefs.trialDay = ThemeTrial.today()
        if apply { surprise = false; gumColor = palette } else { pendingTheme = palette }
    }

    /// A theme picked in Settings › Theme. Changing `gumColor` redraws the whole app (and would close Settings), so the
    /// pick waits here while the person tries other themes' pops, and lands when Settings closes or on "See it on Home".
    var pendingTheme: GumPalette?
    /// Set by "See it on Home"; HomeView closes Settings and clears it.
    var closeSettings = false

    func applyPendingTheme() {
        guard let p = pendingTheme else { return }
        pendingTheme = nil
        if p != gumColor || surprise { surprise = false; gumColor = p }
    }

    /// A trial ends with the day: back to Bubblegum unless the theme is owned.
    func endTrialIfOver() {
        if !canUse(gumColor) { gumColor = .bubblegum }
        // A sound whose theme isn't out yet (TestFlight testers before the calendar applied to them) falls back too.
        if !AlarmSoundChoice.available.contains(alarmSound) { alarmSound = .recorded }
        if !PopChoice.available.contains(popChoice) { popChoice = .pop }
    }

    /// Themes for the "New this month" card on Home, or empty when it shouldn't show.
    var whatsNew: [GumPalette] {
        // Every dated theme gets its month on Home, not only the twelve editions (the release calendar depends on it).
        let fresh = GumPalette.recentlyReleased(at: .now).filter { !GumPalette.retiredFromGallery.contains($0) }
        guard !ScreenshotMode.isOn, WhatsNew.shouldShow(new: fresh.map(\.rawValue), seen: prefs.whatsNewSeen,
                                                       ignoredInARow: prefs.whatsNewIgnored, lastShown: prefs.whatsNewLastShown, now: .now)
        else { return [] }
        return fresh
    }

    /// Opened the card (tried or looked): it counts as seen and resets the wave-away count.
    func whatsNewOpened(_ themes: [GumPalette]) {
        prefs.whatsNewSeen.formUnion(themes.map(\.rawValue))
        prefs.whatsNewIgnored = 0
        prefs.whatsNewLastShown = .now
        whatsNewTick += 1
    }

    /// Waved away: seen, and two in a row stops the cards.
    func whatsNewDismissed(_ themes: [GumPalette]) {
        prefs.whatsNewSeen.formUnion(themes.map(\.rawValue))
        prefs.whatsNewIgnored += 1
        prefs.whatsNewLastShown = .now
        whatsNewTick += 1
    }

    /// Bumped so Home redraws after the card is handled.
    var whatsNewTick = 0

    /// Ring for Apple Reminders with a time (Siri reminders). Turning it on asks for Reminders access.
    var appleReminders: Bool {
        didSet { prefs.appleReminders = appleReminders; Task { await refresh() } }
    }

    /// Turn Apple Reminders on, asking iOS for access first. False if access was refused.
    @discardableResult
    func enableAppleReminders() async -> Bool {
        let ok = calendarService.remindersAuthorized ? true : await calendarService.requestRemindersAccess()
        appleReminders = ok
        return ok
    }

    /// Reminders made inside Pop In; they ring like meetings.
    var ownReminders: [OwnReminder] = [] {
        didSet { prefs.ownReminders = ownReminders }
    }

    func addReminder(title: String, at date: Date) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        ownReminders.append(OwnReminder(id: UUID().uuidString, title: t.isEmpty ? "Reminder" : t, date: date))
        Task { await refresh() }
    }

    func deleteReminder(_ id: String) {
        ownReminders.removeAll { $0.id == id }
        Task { await refresh() }
    }

    /// A second, earlier alarm (a heads-up), minutes before the start; 0 for none.
    var earlyMinutes: Int {
        didSet { prefs.earlyMinutes = earlyMinutes; Task { await syncAlarms() } }
    }
    /// Skip tentative and unanswered meetings.
    var acceptedOnly: Bool {
        didSet { prefs.acceptedOnly = acceptedOnly; Task { await refresh() } }
    }
    /// Ring full screen only inside these hours; outside, a quiet notification.
    var workHours: WorkHours {
        didSet { prefs.workHours = workHours; writeWidgetSnapshot(); Task { await syncAlarms() } }
    }
    /// Alerts paused until this time (Home's pause menu).
    var pausedUntil: Date? {
        didSet { prefs.pausedUntil = pausedUntil; Task { await syncAlarms() } }
    }
    /// Meetings snoozed from the alarm screen, and when to ring again.
    var snoozedUntil: [String: Date] = [:]
    @ObservationIgnored private var snoozePlanned: [PlannedAlarm] = []
    var buzz: Bool {
        didSet { prefs.buzz = buzz }
    }
    /// Pop, Sparkle or Off. Follows the bubble color (Sparkle for Unicorn) until the owner picks one.
    var popChoice: PopChoice {
        didSet { if !followingColor { prefs.popChoiceSaved = popChoice } }
    }
    @ObservationIgnored private var followingColor = false
    /// Bubble color. Also tints the alarm's buttons, so a change reschedules the alarms; widgets redraw.
    var gumColor: GumPalette {
        didSet {
            prefs.gumColor = gumColor
            if prefs.popChoiceSaved == nil {
                followingColor = true
                popChoice = prefs.popChoice
                followingColor = false
            }
            // The app icon follows the bubble color (iOS shows a one-line notice when it changes).
            // Each color has a matching app icon named after it (AppIcon-Coral, AppIcon-Moon…); Bubblegum is the main one.
            // Surprise me changes the theme daily; the icon stays put so iOS doesn't show its notice every morning.
            matchIcon()
            alarmService.cancelOwned()
            writeWidgetSnapshot()
            Task { await syncAlarms() }
        }
    }
    var alarmSound: AlarmSoundChoice {
        didSet {
            prefs.alarmSound = alarmSound
            alarmService.sound = alarmSound
            alarmService.cancelOwned()
            Task { await syncAlarms() }
        }
    }
    var gentleCalendarIDs: Set<String> {
        didSet {
            prefs.gentleCalendarIDs = gentleCalendarIDs
            Task {
                if !gentleCalendarIDs.isEmpty, !ScreenshotMode.isOn { await askForNotifications() }
                await syncAlarms()
            }
        }
    }
    /// The icon this theme wants (nil = the main Bubblegum icon). Surprise me keeps whatever icon is showing.
    var wantedIcon: String? {
        if surprise { return UIApplication.shared.alternateIconName }
        guard gumColor.hasIcon else { return nil }
        return "AppIcon-" + gumColor.rawValue.prefix(1).uppercased() + String(gumColor.rawValue.dropFirst())
    }

    /// Switches the Home Screen icon to the theme's. iOS refuses the change while a sheet is closing (the theme now
    /// lands as Settings closes, which is why build 1050 never changed it), so this waits a moment, retries once,
    /// and is checked again whenever Pop In comes to the front.
    func matchIcon(after delay: Double = 0.8, retry: Bool = true) {
        guard !ScreenshotMode.isOn, UIApplication.shared.supportsAlternateIcons else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            let icon = wantedIcon
            guard UIApplication.shared.alternateIconName != icon,
                  UIApplication.shared.applicationState == .active else { return }
            do {
                try await UIApplication.shared.setAlternateIconName(icon)
                currentIcon = UIApplication.shared.alternateIconName
                iconError = nil
            } catch {
                currentIcon = UIApplication.shared.alternateIconName
                iconError = error.localizedDescription
                if retry { matchIcon(after: 1.5, retry: false) }
            }
        }
    }

    /// The icon on the Home Screen right now (nil = the main Bubblegum icon), and the last refusal from iOS, if any.
    /// Settings › Theme shows both, with a button to switch by hand (owner, 2026-11-14: the icon stopped following).
    var currentIcon: String? = UIApplication.shared.alternateIconName
    var iconError: String?

    /// Switches the icon straight from a tap, the way iOS most reliably allows it.
    func setIconNow() {
        let icon = wantedIcon
        UIApplication.shared.setAlternateIconName(icon) { [weak self] error in
            Task { @MainActor in
                self?.currentIcon = UIApplication.shared.alternateIconName
                self?.iconError = error?.localizedDescription
            }
        }
    }

    /// The theme an icon name belongs to (for showing it in Settings).
    static func theme(forIcon name: String?) -> GumPalette {
        guard let name, name.hasPrefix("AppIcon-") else { return .bubblegum }
        let raw = String(name.dropFirst("AppIcon-".count))
        return GumPalette(rawValue: raw.prefix(1).lowercased() + raw.dropFirst()) ?? .bubblegum
    }

    var surprise: Bool {
        didSet { prefs.surprise = surprise }
    }
    var fortunes: Bool {
        didSet { prefs.fortunes = fortunes }
    }
    var keepAwake: Bool {
        didSet { prefs.keepAwake = keepAwake; applyKeepAwake() }
    }
    /// System, Light, or Dark. Applies to every window so Settings, sheets, and the alarm screen switch together.
    var appearance: AppearanceMode {
        didSet {
            prefs.appearance = appearance
            applyAppearance()
        }
    }
    var nudges: Bool {
        didSet {
            prefs.nudges = nudges
            Task {
                if nudges, !ScreenshotMode.isOn, !(await askForNotifications()) { nudges = false; return }
                await syncAlarms()
            }
        }
    }
    var disabledCalendarIDs: Set<String> {
        didSet { prefs.disabledCalendarIDs = disabledCalendarIDs; Task { await refresh() } }
    }

    @ObservationIgnored private var shownNowFor: Set<String> = []

    init() {
        // Demo mode (screenshots and the audit walk) works on its own throwaway settings, so it saves nothing (item 11).
        let prefs = Prefs.current
        self.prefs = prefs
        onboarded = prefs.onboarded
        leadMinutes = prefs.leadMinutes
        ballStyle = prefs.ballStyle
        disabledCalendarIDs = prefs.disabledCalendarIDs
        countdownCard = prefs.countdownCard
        acceptedOnly = prefs.acceptedOnly
        earlyMinutes = prefs.earlyMinutes
        appleReminders = prefs.appleReminders
        ownReminders = OwnReminder.live(prefs.ownReminders, now: .now)
        workHours = prefs.workHours
        pausedUntil = prefs.pausedUntil
        buzz = prefs.buzz
        popChoice = prefs.popChoice
        alarmSound = prefs.alarmSound
        gumColor = prefs.gumColor
        gentleCalendarIDs = prefs.gentleCalendarIDs
        alarmCalendarIDs = prefs.alarmCalendarIDs
        keepAwake = prefs.keepAwake
        fortunes = prefs.fortunes
        surprise = prefs.surprise
        appearance = prefs.appearance
        alarmService.sound = prefs.alarmSound
        nudges = prefs.nudges
        cleared = prefs.clearedMeetingIDs
        skipped = prefs.skippedMeetingIDs.intersection(prefs.clearedMeetingIDs)
        popped = prefs.poppedMeetingIDs.intersection(prefs.clearedMeetingIDs)
        clashDropped = ScreenshotMode.isOn ? [] : prefs.clashDroppedIDs
        clashKeptBoth = ScreenshotMode.isOn ? [] : prefs.clashKeptBothIDs
        taughtPop = prefs.taughtPop
        calendarAuthorized = calendarService.isAuthorized
        alarmsAuthorized = alarmService.isAuthorized
        // If Pro goes away (refund), fall back to free choices.
        store.onLost = { [weak self] in
            guard let self else { return }
            if !self.canUse(self.gumColor) { self.gumColor = .bubblegum }
            guard !self.store.isPro else { return }
            if self.alarmSound.isPro { self.alarmSound = .recorded }
            if self.popChoice.isPro { self.popChoice = .pop }
            if self.store.ownedPacks.isEmpty { self.surprise = false }
            if self.leadMinutes > 5 { self.leadMinutes = 5 }
            if self.keepAwake { self.keepAwake = false }
        }
        PopHaptics.prepare()
        applyAppearance()
        if let scene = ScreenshotMode.scene {
            // App Store screenshots: demo meetings, no alarms, everything unlocked. didSet doesn't run in init,
            // so none of this is saved or scheduled.
            onboarded = scene != .welcome
            calendarAuthorized = scene != .welcome
            alarmsAuthorized = scene != .welcome
            notifications = scene != .welcome ? .allowed : .notAsked
            taughtPop = true
            buzz = false
            popChoice = .off
            keepAwake = false
            gumColor = switch scene {
            case .unicorn: .unicorn
            case .fortune: .fortune
            case .moon: .moon
            case .grenade: .grenade
            default: ScreenshotMode.theme ?? .bubblegum
            }
            // The scene's theme goes into the demo store explicitly, so GumPalette.current draws it (item 11).
            prefs.gumColor = gumColor
            ballStyle = .bubble
            leadMinutes = 2
            cleared = []
            skipped = []
            calendars = scene == .manycals ? ScreenshotMode.manyCalendars : ScreenshotMode.calendars
            meetings = scene == .empty ? [] : MeetingMerge.merge(ScreenshotMode.meetings())
            pausedUntil = scene == .paused ? Date.now.addingTimeInterval(3600) : nil
            var hours = WorkHours.standard
            if scene == .outside {
                // Work hours that have already ended today, so the next meeting is outside them.
                hours = WorkHours(on: true, start: 6 * 60, end: 6 * 60 + 1, days: Set(1...7))
            }
            workHours = hours
            // The Pro sheet scene shows the App Store version of the sheet (price and buy button), for Apple's
            // in-app purchase review screenshot; every other scene shows Pro features unlocked.
            store.setDemoAccess(![.pro, .settings].contains(scene) && !ScreenshotMode.free)   // App Store pictures of Settings and Pro show the price
            if scene == .now || scene == .late { arrived = meetings.first }
            if scene == .missed { arrived = meetings.first { $0.id == "shot-design" } }
            if scene == .pro { showPro = true }
            return
        }
        Task { await store.load() }
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: calendarService.store, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        // Travel and clock changes: re-plan so alarms follow each meeting's real time.
        for name in [Notification.Name.NSSystemTimeZoneDidChange, UIApplication.significantTimeChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.refresh() }
            }
        }
    }

    // MARK: Upcoming

    /// Surprise me: once a day, a different theme from the ones available (Pro only).
    func surpriseIfNewDay(now: Date = .now) {
        guard surprise, store.isPro || !store.ownedPacks.isEmpty else { return }
        let day = Calendar.current.startOfDay(for: now).formatted(.iso8601.year().month().day())
        guard prefs.lastSurpriseDay != day else { return }
        prefs.lastSurpriseDay = day
        if let next = GumPalette.available.filter({ $0 != gumColor && store.unlocks($0) }).randomElement() { gumColor = next }
    }

    /// Seconds since this meeting's alarm rang (0 before it). The extra bubbles bud off from here, so the first
    /// appears about 15 seconds after the ring rather than after the start time.
    func sinceRing(_ meeting: Meeting, now: Date) -> TimeInterval {
        guard ringsFully(meeting) else { return max(0, now.timeIntervalSince(meeting.start)) }
        return max(0, now.timeIntervalSince(meeting.start.addingTimeInterval(-TimeInterval(leadMinutes * 60))))
    }

    /// Meetings not yet cleared that haven't ended.
    func upcoming(at now: Date) -> [Meeting] {
        let open = (meetings + testMeetings).filter { !cleared.contains($0.id) && $0.end > now }
        // A meeting dropped by a clash pick lives only on the quiet line (story 1.1).
        return open.filter { !isMissed($0, among: open, now: now) && !clashDropped.contains($0.id) }.sorted { $0.start < $1.start }
    }

    /// The rules the alarm screen runs by right now.
    func screenConfig(_ now: Date) -> AlarmScreenRule.Config {
        AlarmScreenRule.Config(lead: TimeInterval(leadMinutes * 60), rings: { self.ringsFully($0) },
                               paused: { self.isPaused($0, now: now) })
    }

    /// Story 1.1: the clash `meeting` is in (two or more ringing meetings in the same minute, no pick yet).
    func clash(for meeting: Meeting, now: Date = .now) -> [Meeting]? {
        let open = (meetings + testMeetings).filter { !cleared.contains($0.id) && $0.end > now }
        let groups = ClashRule.groups(open, rings: { self.ringsFully($0) && !self.isPaused($0, now: now) })
        guard let group = ClashRule.group(for: meeting, in: groups) else { return nil }
        if group.allSatisfy({ clashKeptBoth.contains($0.id) }) { return nil }
        return group
    }

    /// Story 1.1: only the picked meeting rings; the others drop to a quiet line with Join. The calendar is untouched.
    func pick(_ meeting: Meeting, from group: [Meeting]) {
        clashDropped.formUnion(ClashRule.dropped(picking: meeting, from: group))
        clashDropped.remove(meeting.id)
        clashKeptBoth.subtract(group.map(\.id))
        if !ScreenshotMode.isOn {
            prefs.clashDroppedIDs = clashDropped
            prefs.clashKeptBothIDs = clashKeptBoth
        }
        writeWidgetSnapshot()
        Task { await syncAlarms() }
    }

    /// Keep every meeting in the clash ringing. The calendar is untouched.
    func ringForBoth(_ group: [Meeting]) {
        clashKeptBoth.formUnion(group.map(\.id))
        for m in group { clashDropped.remove(m.id) }
        if !ScreenshotMode.isOn {
            prefs.clashKeptBothIDs = clashKeptBoth
            prefs.clashDroppedIDs = clashDropped
        }
        writeWidgetSnapshot()
        Task { await syncAlarms() }
    }

    /// Story 1.1: Undo on the "Not ringing" line: the meeting rings again (and clashes again, so the pick shows).
    func unpick(_ meeting: Meeting) {
        clashDropped.remove(meeting.id)
        if !ScreenshotMode.isOn { prefs.clashDroppedIDs = clashDropped }
        writeWidgetSnapshot()
        Task { await syncAlarms() }
    }

    /// Story 1.1: meetings dropped by a pick, for Home's quiet line.
    func droppedLines(at now: Date) -> [Meeting] {
        ClashRule.droppedLines(meetings + testMeetings, dropped: clashDropped, cleared: cleared, now: now)
    }

    /// Superseded by a later meeting whose alarm has come due (see NewestWins).
    func isMissed(_ m: Meeting, among open: [Meeting], now: Date) -> Bool {
        NewestWins.isMissed(m, among: open, now: now, lead: TimeInterval(leadMinutes * 60),
                            rings: { self.ringsFully($0) && !self.isPaused($0, now: now) })
    }

    /// Meetings missed because this one took over and still running, for the alarm screen's "Missed" line.
    func missed(before meeting: Meeting, now: Date = .now) -> [Meeting] {
        let open = (meetings + testMeetings).filter { !cleared.contains($0.id) && $0.end > now }
        return open.filter { $0.start < meeting.start && isMissed($0, among: open, now: now) }.sorted { $0.start < $1.start }
    }

    /// Story 1.3: ringing meetings in the same minute as this one, which share its alarm screen, each with a Join.
    func sameMinute(as meeting: Meeting, now: Date = .now) -> [Meeting] {
        let open = (meetings + testMeetings).filter { !cleared.contains($0.id) && $0.end > now }
        return open.filter { $0.id != meeting.id && NewestWins.sameMinute($0.start, meeting.start)
            && ringsFully($0) && !isPaused($0, now: now) }
    }

    /// Story 1.3: same-minute meetings sharing this meeting's alarm (see NewestWins.twins).
    func twins(of meeting: Meeting, now: Date = .now) -> [Meeting] {
        let open = (meetings + testMeetings).filter { !cleared.contains($0.id) && $0.end > now }
        return NewestWins.twins(of: meeting, among: open, now: now, lead: TimeInterval(leadMinutes * 60),
                                rings: { self.ringsFully($0) && !self.isPaused($0, now: now) })
    }

    /// Story 1.3: what clears with this meeting's alarm (see NewestWins.stack).
    func stack(clearingWith meeting: Meeting, now: Date = .now) -> [Meeting] {
        let open = (meetings + testMeetings).filter { !cleared.contains($0.id) && $0.end > now }
        return NewestWins.stack(for: meeting, among: open, now: now, lead: TimeInterval(leadMinutes * 60),
                                rings: { self.ringsFully($0) && !self.isPaused($0, now: now) })
    }

    // MARK: Permissions and first run

    func requestPermissions() async {
        await requestCalendarAccess()
        await requestAlarmAccess()
    }

    /// iOS asks once; after that it answers with the earlier choice.
    @discardableResult
    private func askForNotifications() async -> Bool {
        let ok = await nudgeService.requestAccess()
        notifications = await nudgeService.access()
        return ok
    }

    /// For the quiet notifications. The first sync ran without permission, so plan them again.
    func requestNotificationAccess() async {
        if ScreenshotMode.isOn { notifications = .allowed; return }
        if await askForNotifications() { await syncAlarms() }
    }

    /// Whether Home offers to turn notifications on: always while iOS hasn't asked yet (people who set up Pop In before
    /// 1.2), and after a refusal only when an event coming up doesn't ring, so it can't alert anyone.
    func offersNotifications(_ upcoming: [Meeting], now: Date) -> Bool {
        if notifications == .notAsked { return true }
        return notifications == .refused && upcoming.contains { $0.start > now && !ringsFully($0) && !isPaused($0, now: now) }
    }

    func requestCalendarAccess() async {
        if ScreenshotMode.isOn { calendarAuthorized = true; return }   // the audit walks first run without system prompts
        calendarAuthorized = await calendarService.requestAccess()
        await refresh()
    }

    func requestAlarmAccess() async {
        if ScreenshotMode.isOn { alarmsAuthorized = true; notifications = .allowed; return }
        alarmsAuthorized = await alarmService.requestAccess()
        // Without alarms nothing is scheduled yet, so there is nothing to ask about.
        if alarmsAuthorized { await askForNotifications() }
        await refresh()
    }

    // MARK: Alert rules

    enum AlertRule: String, CaseIterable { case smart, alarm, gentle }

    /// Per calendar: Smart (the default: a full alarm for meetings with a video link, a gentle notification for the
    /// rest), Always alarm, or Gentle.
    func rule(forCalendar id: String) -> AlertRule {
        if alarmCalendarIDs.contains(id) { return .alarm }
        if gentleCalendarIDs.contains(id) { return .gentle }
        return .smart
    }

    func setRule(_ rule: AlertRule, forCalendar id: String) {
        var alarms = alarmCalendarIDs, gentles = gentleCalendarIDs
        alarms.remove(id); gentles.remove(id)
        if rule == .alarm { alarms.insert(id) }
        if rule == .gentle { gentles.insert(id) }
        alarmCalendarIDs = alarms
        gentleCalendarIDs = gentles
    }

    /// Whether this meeting gets the full alarm (and Pop In's takeover) rather than a gentle notification.
    func ringsFully(_ meeting: Meeting) -> Bool {
        if clashDropped.contains(meeting.id) { return false }
        if meeting.calendarID == "test" || meeting.calendarID == OwnReminder.calendarID
            || meeting.calendarID == CalendarService.remindersCalendarID { return true }
        guard workHours.contains(meeting.start) else { return false }
        switch rule(forCalendar: meeting.calendarID) {
        case .alarm: return true
        case .gentle: return false
        case .smart: return meeting.joinURL != nil
        }
    }

    /// Whether alerts are paused for this meeting.
    func isPaused(_ meeting: Meeting, now: Date = .now) -> Bool {
        meeting.calendarID != "test" && PauseRule.silences(meeting.start, pausedUntil: pausedUntil, now: now)
    }

    func pause(until date: Date) { pausedUntil = date }
    func resume() { pausedUntil = nil }

    /// Snooze from the alarm screen: silence it now and ring again in two minutes, with the alarm screen.
    func snooze(_ meeting: Meeting) {
        alarmService.stopAlerting()
        AlarmLoop.stop()
        let when = Date.now.addingTimeInterval(Snooze.length)
        snoozedUntil[meeting.id] = when
        // Same-minute twins share the alarm, so they snooze with it (story 1.3).
        for twin in sameMinute(as: meeting) { snoozedUntil[twin.id] = when }
        snoozePlanned.removeAll { $0.meeting.id == meeting.id }
        snoozePlanned.append(PlannedAlarm(id: UUID(), meeting: meeting, fireDate: when, countdownSeconds: nil))
        // Story 1.2: repeats follow the rules from the snooze ring, and a snooze undoes a Lock Screen Dismiss.
        prefs.snoozeRings[meeting.id] = when
        prefs.dismissedMeetingIDs.remove(meeting.id)
        arrived = nil
        Task { await syncAlarms() }
    }

    var alarmCalendarIDs: Set<String> {
        didSet { prefs.alarmCalendarIDs = alarmCalendarIDs; Task { await syncAlarms() } }
    }

    // MARK: Demo and undo

    /// A pretend meeting so a new user can feel the bubble and the pop right away. No Apple alarm, just Pop In.
    func startDemo() {
        let start = Date.now.addingTimeInterval(TimeInterval(leadMinutes * 60) + 12)
        testMeetings = [Meeting(id: "demo-\(UUID().uuidString)", eventID: "demo", title: "Try a pop", start: start,
                                end: start.addingTimeInterval(5 * 60), calendarID: "test", joinURL: nil)]
    }

    /// The last meeting popped or marked Not going, for the 5-second Undo.
    var lastCleared: Meeting?
    /// True when `lastCleared` was skipped with Not going, false when it was popped. The toast says which.
    var lastClearedSkipped = false
    /// The meetings that cleared along with `lastCleared` (story 1.3), so Undo brings them back too.
    @ObservationIgnored var lastClearedStack: [Meeting] = []
    /// Same-minute twins dropped along with `lastCleared`, so Undo lets them ring again.
    @ObservationIgnored var lastClearedTwins: [Meeting] = []

    func undoClear() {
        guard let meeting = lastCleared else { return }
        lastCleared = nil
        // The stack that cleared with it comes back too (story 1.3).
        for m in lastClearedStack { cleared.remove(m.id) }
        lastClearedStack = []
        for m in lastClearedTwins { clashDropped.remove(m.id) }
        if !lastClearedTwins.isEmpty, !ScreenshotMode.isOn { prefs.clashDroppedIDs = clashDropped }
        lastClearedTwins = []
        bringBack(meeting)
    }

    /// Skipped meetings that can still be brought back, soonest first, for Home's quiet line. The one whose toast is
    /// still up is left out until the toast goes.
    func skippedLines(at now: Date) -> [Meeting] {
        SkipRule.restorable(meetings + testMeetings, skipped: skipped, now: now,
                            hiding: lastClearedSkipped ? lastCleared?.id : nil)
    }

    /// Undo on the quiet line: brings a skipped meeting back until it starts. Its alarm is planned again from the
    /// same meeting and settings, so it gets the same ID and ring time as before.
    func restore(_ meeting: Meeting, now: Date = .now) {
        guard SkipRule.canRestore(meeting, skipped: skipped, now: now) else { return }
        if lastCleared?.id == meeting.id { lastCleared = nil }
        bringBack(meeting)
    }

    private func bringBack(_ meeting: Meeting) {
        cleared.remove(meeting.id)
        skipped.remove(meeting.id)
        popped.remove(meeting.id)
        if !ScreenshotMode.isOn {
            prefs.clearedMeetingIDs = cleared
            prefs.skippedMeetingIDs = skipped
            prefs.poppedMeetingIDs = popped
        }
        shownNowFor.remove(meeting.id)
        writeWidgetSnapshot()
        Task { await syncAlarms() }
    }

    func finishOnboarding() {
        onboarded = true
        prefs.onboarded = true
    }

    // MARK: Lifecycle

    /// Keeps the screen on while Pop In is open, when the owner turns that on.
    func applyKeepAwake() {
        UIApplication.shared.isIdleTimerDisabled = keepAwake && onboarded
    }

    /// Pins every window to Light or Dark, or clears the pin so the iPhone's own setting shows through.
    /// `preferredColorScheme(nil)` alone can leave a window on the last forced scheme.
    func applyAppearance() {
        let style = appearance.interfaceStyle
        for scene in UIApplication.shared.connectedScenes {
            guard let windows = (scene as? UIWindowScene)?.windows else { continue }
            for window in windows { window.overrideUserInterfaceStyle = style }
        }
    }

    func becameActive() async {
        isForeground = true
        if ScreenshotMode.isOn { return }
        // The old saved "show upcoming themes" flag (build 1054) is no longer read; clear it.
        prefs.defaults.removeObject(forKey: "previewUpcomingThemes")
        surpriseIfNewDay()
        endTrialIfOver()
        matchIcon()
        applyKeepAwake()
        applyAppearance()
        calendarAuthorized = calendarService.isAuthorized
        alarmsAuthorized = alarmService.isAuthorized
        notifications = await nudgeService.access()
        await refresh()
        // Opening Pop In while an alarm rings (say by tapping the banner) counts as seeing it: silence it and show
        // the meeting full screen, even if Pop In showed it once already.
        let ringing = alarmService.isAlerting
        alarmService.stopAlerting()
        handleArrival(force: ringing)
        scheduleBackgroundRefresh()
        startWatching()
    }

    /// While Pop In is open (say, on an iPad left on the desk), take over the screen with the Now view when a
    /// meeting's alarm time arrives, like In Your Face. Apple's alarm still rings alongside.
    @ObservationIgnored private var watcher: Task<Void, Never>?

    /// Pop In left the screen or the phone locked: put Apple's alarms back for everything, right away.
    func wentToBackground() async {
        isForeground = false
        if ScreenshotMode.isOn { return }
        watcher?.cancel()
        AlarmLoop.stop()
        let task = UIApplication.shared.beginBackgroundTask(withName: "restore-alarms")
        await syncAlarms()
        UIApplication.shared.endBackgroundTask(task)
    }

    private func startWatching() {
        watcher?.cancel()
        watcher = Task { @MainActor [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                tick += 1
                // Every half minute, hold back any alarm that has come within the quiet window.
                if tick % 15 == 0 { await self?.syncAlarms() }
                guard let self, UIApplication.shared.applicationState == .active, !self.settingsOpen, !ScreenshotMode.isOn else { continue }
                let now = Date.now
                let open = (self.meetings + self.testMeetings).filter { !self.cleared.contains($0.id) && $0.end > now }
                let state = AlarmScreenRule.State(showing: self.arrived?.id, shown: self.shownNowFor, snoozedUntil: self.snoozedUntil)
                let (action, next) = AlarmScreenRule.tick(open: open, state: state, now: now, config: self.screenConfig(now))
                self.snoozedUntil = next.snoozedUntil
                switch action {
                case .none:
                    break
                case .close:
                    AlarmLoop.stop()
                    self.arrived = nil
                case .show(let id), .replace(let id):
                    if case .replace = action { AlarmLoop.stop(); self.arrived = nil }
                    if let m = open.first(where: { $0.id == id }) { self.show(m, ring: true) }
                }
            }
        }
    }

    func backgroundRefresh() async {
        scheduleBackgroundRefresh()
        await refresh()
    }

    func refresh() async {
        if ScreenshotMode.isOn { return }
        guard calendarAuthorized else { meetings = []; laterMeetings = []; calendars = []; return }
        calendars = calendarService.calendars()
        // One meeting in two calendars (say the invite and a forwarded copy) gets one alarm, not two.
        let live = OwnReminder.live(ownReminders, now: .now)
        if live != ownReminders { ownReminders = live }
        let now = Date.now
        let hours = AlarmHorizon.looked / 3600
        let siri = AlarmHorizon.split(appleReminders ? await calendarService.timedReminders(hours: hours, now: now) : [], now: now)
        let events = AlarmHorizon.split(
            MeetingMerge.merge(calendarService.upcoming(hours: hours, disabled: disabledCalendarIDs, acceptedOnly: acceptedOnly, now: now),
                               preferred: { self.ringsFully($0) }), now: now)
        meetings = (events.shown + live.map(\.meeting) + siri.shown).sorted { $0.start < $1.start }
        laterMeetings = (events.later + siri.later).sorted { $0.start < $1.start }
        // Forget cleared meetings that have dropped out of the window.
        // Test and practice meetings live outside the calendar list; keep them cleared too, or a popped test
        // alarm comes back the next time Settings refreshes the calendar.
        let liveIDs = Set((meetings + testMeetings).map(\.id))
        let pruned = cleared.intersection(liveIDs)
        if pruned != cleared { cleared = pruned; prefs.clearedMeetingIDs = pruned }
        let keptPops = popped.intersection(pruned)
        if keptPops != popped { popped = keptPops; if !ScreenshotMode.isOn { prefs.poppedMeetingIDs = keptPops } }
        let keptDrops = clashDropped.intersection(liveIDs)
        if keptDrops != clashDropped { clashDropped = keptDrops; if !ScreenshotMode.isOn { prefs.clashDroppedIDs = keptDrops } }
        let keptBoth = clashKeptBoth.intersection(liveIDs)
        if keptBoth != clashKeptBoth { clashKeptBoth = keptBoth; if !ScreenshotMode.isOn { prefs.clashKeptBothIDs = keptBoth } }
        let keptSkips = skipped.intersection(pruned)
        if keptSkips != skipped { skipped = keptSkips; if !ScreenshotMode.isOn { prefs.skippedMeetingIDs = keptSkips } }
        // Dismissals only matter while their meeting is still on the calendar (story 1.2).
        let keptDismissals = prefs.dismissedMeetingIDs.intersection(liveIDs)
        if keptDismissals != prefs.dismissedMeetingIDs { prefs.dismissedMeetingIDs = keptDismissals }
        let keptSnoozes = prefs.snoozeRings.filter { liveIDs.contains($0.key) }
        if keptSnoozes.count != prefs.snoozeRings.count { prefs.snoozeRings = keptSnoozes }
        writeWidgetSnapshot()
        await syncAlarms()
    }

    func syncAlarms() async {
        if ScreenshotMode.isOn { return }
        guard alarmsAuthorized else { return }
        let now = Date.now
        if let p = pausedUntil, p <= now { pausedUntil = nil; return }
        let open = meetings.filter { !cleared.contains($0.id) && $0.end > now }
        let live = meetings.filter { !isPaused($0, now: now) && !isMissed($0, among: open, now: now) }
        let alarmMeetings = live.filter { ringsFully($0) }
        // A meeting dropped by a clash pick gets no alarm and no notification (story 1.1).
        let gentleMeetings = live.filter { !ringsFully($0) && !clashDropped.contains($0.id) }
        let planned = AlarmPlanner.plan(meetings: alarmMeetings, leadMinutes: leadMinutes, now: now, cleared: cleared,
                                        countdown: countdownCard)
        // Past the next 48 hours: the same rules, set only while there's room (see AlarmHorizon).
        let later = laterMeetings.filter { !isPaused($0, now: now) }
        let laterRinging = later.filter { ringsFully($0) }
        let gentleNear = AlarmPlanner.plan(meetings: gentleMeetings, leadMinutes: leadMinutes, now: now, cleared: cleared)
        let gentleLater = AlarmHorizon.fill(
            AlarmPlanner.plan(meetings: later.filter { !ringsFully($0) }, leadMinutes: leadMinutes, now: now, cleared: [], limit: .max),
            used: gentleNear.count, limit: AlarmPlanner.defaultLimit, now: now)
        let gentlePlanned = gentleNear + gentleLater.kept
        testPlanned = testPlanned.filter { $0.fireDate > now && !cleared.contains($0.meeting.id) }
        // A snooze still to ring survives Pop In being killed: rebuild it from the saved snooze time.
        for (id, when) in prefs.snoozeRings where when > now && !snoozePlanned.contains(where: { $0.meeting.id == id }) {
            if let m = meetings.first(where: { $0.id == id }) {
                snoozePlanned.append(PlannedAlarm(id: UUID(), meeting: m, fireDate: when, countdownSeconds: nil))
            }
        }
        snoozePlanned = snoozePlanned.filter { $0.fireDate > now && !cleared.contains($0.meeting.id) }
        // A snoozed meeting's original alarm is replaced by the snooze.
        let snoozedIDs = Set(snoozePlanned.map(\.meeting.id))
        let all = (planned.filter { !snoozedIDs.contains($0.meeting.id) } + testPlanned + snoozePlanned)
            .sorted { $0.fireDate < $1.fireDate }
        // While Pop In is open it handles anything soon itself; Apple's alarm covers later meetings, and a backup one
        // minute after each soon ring covers Pop In being killed. A meeting Pop In has already taken over gets none.
        // The early heads-up alarm, when set and earlier than the main one. Always left to Apple's alarm.
        let early: [PlannedAlarm] = earlyMinutes > leadMinutes
            ? AlarmPlanner.plan(meetings: alarmMeetings.filter { m in !snoozedIDs.contains(m.id) },
                                leadMinutes: earlyMinutes, now: now, cleared: cleared)
            : []
        var toSchedule: [PlannedAlarm]
        if isForeground {
            let soonCutoff = now.addingTimeInterval(Self.openQuietWindow)
            let later = all.filter { $0.scheduleDate > soonCutoff }
            let backups = all.filter { $0.scheduleDate <= soonCutoff && !shownNowFor.contains($0.meeting.id) }
                .map(AlarmPlanner.safetyBackup)
            toSchedule = later + backups
        } else {
            toSchedule = all
        }
        // Story 1.2: a missed alarm keeps ringing through repeats until it's dismissed, the next ringing meeting's
        // ring time, or its meeting's end, with a quiet gap rather than an overlap. Planned in Model/ and tested there.
        let snoozeRings = prefs.snoozeRings.filter { id, _ in !cleared.contains(id) && meetings.contains { $0.id == id && $0.end > now } }
        if snoozeRings.count != prefs.snoozeRings.count { prefs.snoozeRings = snoozeRings }
        // A later meeting ends an earlier one's repeats like any other, but gets its own once it's within 48 hours.
        let anchors = MissedAlarmRule.anchors(meetings: alarmMeetings + laterRinging, cleared: cleared, snoozeRings: snoozeRings,
                                              leadMinutes: leadMinutes, now: now)
        let plan = MissedAlarmRule.schedule(firstRings: toSchedule + early, anchors: anchors,
                                            dismissed: prefs.dismissedMeetingIDs.union(laterRinging.map(\.id)), now: now,
                                            limit: AlarmPlanner.defaultLimit,
                                            openUntil: isForeground ? now.addingTimeInterval(Self.openQuietWindow) : nil,
                                            showing: shownNowFor)
        let laterMain = AlarmPlanner.plan(meetings: laterRinging, leadMinutes: leadMinutes, now: now, cleared: [],
                                          countdown: countdownCard, limit: .max)
        let laterEarly = earlyMinutes > leadMinutes
            ? AlarmPlanner.plan(meetings: laterRinging, leadMinutes: earlyMinutes, now: now, cleared: [], limit: .max) : []
        let laterAlarms = AlarmHorizon.fill(laterMain + laterEarly, used: plan.firstRings.count + plan.repeats.count,
                                            limit: AlarmPlanner.defaultLimit, now: now)
        nextAlarm = all.first?.fireDate ?? laterAlarms.kept.first?.fireDate
        // Story 1.4: alarms that ring while a popped meeting is still running use the quieter sound.
        let popped = InMeetingRule.popped(meetings, poppedIDs: popped, cleared: cleared)
        let protected = Set((testPlanned + snoozePlanned).map(\.id))
        let firsts = InMeetingRule.apply(plan.firstRings + laterAlarms.kept, popped: popped, except: protected)
        let repeatsQ = InMeetingRule.apply(plan.repeats, popped: popped)
        // A heads-up keeps its no-Dismiss-intent rule in its quiet version too.
        let earlyIDs = Set((early + laterEarly).map(\.id))
        let headsUp = earlyIDs.union(earlyIDs.map(InMeetingRule.quietID))
        toSchedule = firsts.alarms + repeatsQ.alarms
        prefs.repeatAlarmIDs = Dictionary(grouping: repeatsQ.alarms, by: { $0.meeting.id }).mapValues { $0.map(\.id.uuidString) }
        var uncovered = [laterAlarms.uncovered, gentleLater.uncovered].compactMap { $0 }.min()
        do {
            try await alarmService.sync(toSchedule, keep: Set((testPlanned + snoozePlanned).map(\.id)), headsUp: headsUp,
                                        quiet: firsts.quiet.union(repeatsQ.quiet))
            syncProblem = nil
            scheduledAlarms = alarmService.scheduledCount
        } catch {
            syncProblem = "Couldn't set an alarm: \(error.localizedDescription)"
            // Later alarms are set last, so they may be missing: ask the person to come back before the first one.
            uncovered = [uncovered, laterAlarms.kept.first?.fireDate].compactMap { $0 }.min()
        }
        await nudgeService.sync(planned, enabled: nudges, gentle: gentlePlanned, uncovered: uncovered)
    }

    /// Rings a test alarm so the full-screen alert can be checked with the phone locked.
    func testAlarm(withCountdown: Bool) async {
        alarmsAuthorized = alarmService.isAuthorized
        guard alarmsAuthorized else {
            testMessage = "Alarms are off for Pop In. Turn them on in Settings, then try again."
            return
        }
        do {
            // A pretend meeting that starts one lead time after the ring, like a real one.
            let fire = Date.now.addingTimeInterval(withCountdown ? 90 : 20)
            let start = fire.addingTimeInterval(TimeInterval(max(1, leadMinutes) * 60))
            let meeting = Meeting(id: "test-\(UUID().uuidString)", eventID: "test", title: "Test meeting",
                                  start: start, end: start.addingTimeInterval(10 * 60), calendarID: "test", joinURL: nil)
            testMeetings = [meeting]
            testPlanned = [PlannedAlarm(id: UUID(), meeting: meeting, fireDate: fire, countdownSeconds: withCountdown ? 60 : nil)]
            await syncAlarms()
            testMessage = withCountdown
                ? "Set. Close Settings to see the bubble take over in about 90 seconds, or lock your phone to see the locked alarm."
                : "Set for 20 seconds from now. Close Settings to see the bubble take over, or lock your phone to see the locked alarm."
        } catch {
            testMessage = "Couldn't set the test alarm: \(error.localizedDescription)"
        }
    }

    private func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Arriving from an alarm

    /// After the alarm's Join button: open the link straight away, or show the Now screen when there is none.
    /// Opening Promptly near a meeting's alarm time also shows the Now screen, as a fallback in case the
    /// alarm button's intent doesn't reach the app.
    private func handleArrival(now: Date = .now, force: Bool = false) {
        if let pending = PendingJoin.take(now: now) {
            let meeting = meetings.first { $0.id == pending.meetingID }
            if let url = URL(string: pending.joinURL), !pending.joinURL.isEmpty {
                if let meeting { markCleared(meeting, skipped: false) }
                linkToOpen = url
            } else if let meeting {
                show(meeting)
            }
            return
        }
        let lead = TimeInterval(leadMinutes * 60)
        if let due = upcoming(at: now).first(where: {
            ringsFully($0) && !isPaused($0, now: now) && (force || snoozedUntil[$0.id] == nil)
                && now >= $0.start.addingTimeInterval(-lead - 60) && now <= $0.start.addingTimeInterval(5 * 60)
        }), force || !shownNowFor.contains(due.id) {
            show(due)
        }
    }

    /// From the Lock Screen or Dynamic Island card (promptly://meeting?id=…) or the Home Screen widget's bubble
    /// (promptly://pop?id=…, which pops it on Home and then opens the meeting link).
    func open(_ url: URL) async {
        guard url.scheme == "promptly", url.host == "meeting" || url.host == "pop",
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value
        else { return }
        if meetings.first(where: { $0.id == id }) == nil { await refresh() }
        guard let meeting = meetings.first(where: { $0.id == id }), !cleared.contains(id) else { return }
        if url.host == "meeting" {
            show(meeting)
            return
        }
        // Let Home appear, pop the bubble there, then open the link once the pop has played.
        shownNowFor.insert(meeting.id)
        arrived = nil
        try? await Task.sleep(for: .milliseconds(450))
        let link = join(meeting)
        try? await Task.sleep(for: .milliseconds(450))
        if let link { linkToOpen = link }
    }

    private func writeWidgetSnapshot() {
        // Demo meetings never reach the real widget (item 11).
        if ScreenshotMode.isOn { return }
        // Dropped by a clash pick: not the widget's next either (story 1.1).
        let items = meetings.filter { !cleared.contains($0.id) && !clashDropped.contains($0.id) }.prefix(12).map {
            WidgetSnapshot.Item(id: $0.id, title: $0.title, start: $0.start, end: $0.end,
                                service: $0.service?.rawValue ?? "", hasLink: $0.joinURL != nil)
        }
        WidgetSnapshot(items: Array(items)).save()
    }

    /// `ring`: Pop In was open at ring time, so Apple's alarm was held back and Pop In rings itself until the
    /// bubble is popped. Arriving from Apple's alarm (already heard) doesn't ring again.
    private func show(_ meeting: Meeting, ring: Bool = false) {
        guard !settingsOpen else { return }   // the watcher tries again once settings close
        shownNowFor.insert(meeting.id)
        arrived = meeting
        if ring && isForeground {
            // Story 1.4: quieter while a popped meeting is still running.
            let popped = InMeetingRule.popped(meetings, poppedIDs: popped, cleared: cleared).filter { $0.id != meeting.id }
            AlarmLoop.start(meetingStart: meeting.start, quiet: InMeetingRule.isInMeeting(at: .now, popped: popped))
        }
        Task { await syncAlarms() }   // drops the backup alarm for this meeting
    }

    // MARK: Join and clear

    /// Returns the link to open, if any, and clears the meeting so the bubble pops.
    func join(_ meeting: Meeting) -> URL? {
        markCleared(meeting, skipped: false)
        if meeting.joinURL != nil && !ScreenshotMode.isOn { prefs.joins += 1 }
        return meeting.joinURL
    }

    /// True once, after the third join, when Pop In is back on screen with no alarm up. The caller asks iOS.
    func takeReviewTurn() -> Bool {
        guard ReviewPrompt.isDue(joins: prefs.joins, asked: prefs.askedForReview, alarmShowing: arrived != nil) else { return false }
        prefs.askedForReview = true
        return true
    }

    /// Not going: cleared with a quiet deflate, not a pop.
    func clear(_ meeting: Meeting) {
        markCleared(meeting, skipped: true)
    }

    private func markCleared(_ meeting: Meeting, skipped: Bool) {
        alarmService.stopAlerting()
        AlarmLoop.stop()
        // Story 1.3: popping or Not going on the ringing alarm clears the whole stack with it.
        let alongWith = stack(clearingWith: meeting)
        for m in alongWith { cleared.insert(m.id); self.skipped.remove(m.id) }
        lastClearedStack = alongWith
        // Same-minute twins stop ringing but stay on Home with Join (stories 1.1 and 1.3).
        let sharing = twins(of: meeting)
        lastClearedTwins = sharing.filter { !clashDropped.contains($0.id) }
        if !sharing.isEmpty {
            clashDropped.formUnion(sharing.map(\.id))
            for m in sharing { snoozedUntil[m.id] = nil }
            if !ScreenshotMode.isOn { prefs.clashDroppedIDs = clashDropped }
        }
        cleared.insert(meeting.id)
        if skipped { self.skipped.insert(meeting.id) } else { self.skipped.remove(meeting.id) }
        if skipped { popped.remove(meeting.id) } else { popped.insert(meeting.id) }
        if meeting.calendarID == "test" { testPlanned.removeAll { $0.meeting.id == meeting.id } }
        if !ScreenshotMode.isOn {
            prefs.clearedMeetingIDs = cleared
            prefs.skippedMeetingIDs = self.skipped
            prefs.poppedMeetingIDs = popped
        }
        lastCleared = meeting
        lastClearedSkipped = skipped
        if skipped { skipCount += 1 } else { popCount += 1 }
        if !taughtPop { taughtPop = true; prefs.taughtPop = true }
        writeWidgetSnapshot()
        Task { await syncAlarms() }
    }
}
