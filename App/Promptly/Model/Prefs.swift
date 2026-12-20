import Foundation
import SwiftUI
import UIKit

/// Light, Dark, or follow the iPhone. System is the default and leaves the color scheme unset.
enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// `nil` follows the system. Light and Dark pin the app to that scheme.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// Window override that matches `colorScheme`, so a sheet already on screen switches with Settings.
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AlarmSoundChoice: String, CaseIterable, Sendable {
    /// "Popcorn", the default and free: the owner's own recorded pops, cleaned up, evened out and raised to full
    /// alarm loudness (Sounds/recorded_pops_alarm.wav). It replaced "Gum pops" (owner, 2026-11-14: the speeding-up pops
    /// felt like impatient knocking); a saved "bubbleBlow" no longer decodes, so those users land here.
    case recorded
    /// Apple's standard alarm sound. AlarmKit can't pick a named system tone such as Mercury.
    case appleDefault
    /// Bright rising chimes for Unicorn mode (Sounds/unicorn_chimes_alarm.wav). Pro.
    case chimes
    /// "Oracle": a humming singing bowl, struck and swelling, made for Fortune (Sounds/oracle_alarm.wav). Pro.
    case oracle
    /// "Sonar": a friendly radar ping that speeds up, made for Moon (Sounds/sonar_alarm.wav). Pro.
    case sonar
    /// "Tick-tock": wooden ticks that quicken, then a soft two-note chime; made for Clock (Sounds/tick_tock_alarm.wav). Pro.
    case tickTock
    /// "Bubbles": underwater bloops rising faster into a marimba run; for Fishbowl and Soap (Sounds/bubbles_alarm.wav). Pro.
    case bubbles
    /// "Groove": a 70s kick, hi-hat and octave bass that builds in; made for Disco (Sounds/groove_alarm.wav). Pro.
    case groove
    /// "Sleigh bells": jingles and a bell tune, for the holiday themes; held back with them (Sounds/sleigh_alarm.wav). Pro.
    case sleighBells
    /// "Whistle": a referee's whistle, trilling faster; for Soccer and held with it (Sounds/whistle_alarm.wav). Pro.
    case whistle
    /// "Skates": blades carving the ice, faster, then a goal horn; for Hockey and held with it (Sounds/skates_alarm.wav). Pro.
    case skates

    var isPro: Bool { !(self == .recorded || self == .appleDefault) }
    /// The sounds offered in Settings (seasonal ones wait for their themes).
    /// A theme's own alarm sound appears once its theme is released.
    var theme: GumPalette? {
        switch self {
        case .sleighBells: .ornament
        case .whistle: .soccer
        case .skates: .hockey
        default: nil
        }
    }
    static var available: [AlarmSoundChoice] { allCases.filter { GumPalette.seasonsReady || !($0.theme?.isHeld ?? false) } }

    var label: String {
        switch self {
        case .recorded: "Popcorn"
        case .chimes: "Chimes"
        case .oracle: "Oracle"
        case .sonar: "Sonar"
        case .tickTock: "Tick-tock"
        case .bubbles: "Bubbles"
        case .groove: "Groove"
        case .sleighBells: "Sleigh bells"
        case .whistle: "Whistle"
        case .skates: "Skates"
        case .appleDefault: "Apple"
        }
    }

    /// The bundled file for this sound; Apple's default has none, so Pop In's own ring uses Popcorn for it.
    var fileName: String {
        switch self {
        case .chimes: "unicorn_chimes_alarm.wav"
        case .oracle: "oracle_alarm.wav"
        case .sonar: "sonar_alarm.wav"
        case .tickTock: "tick_tock_alarm.wav"
        case .bubbles: "bubbles_alarm.wav"
        case .groove: "groove_alarm.wav"
        case .sleighBells: "sleigh_alarm.wav"
        case .whistle: "whistle_alarm.wav"
        case .skates: "skates_alarm.wav"
        default: "recorded_pops_alarm.wav"
        }
    }
}

/// The sound when a bubble pops. Unicorn mode defaults to Sparkle, other colors to Pop, until the owner picks one.
enum PopChoice: String, CaseIterable, Sendable {
    /// One real gum pop, taken from the owner's recording (Sounds/pop.wav).
    case pop
    /// A pop with a shower of tiny bells (Sounds/unicorn_pop.wav).
    case sparkle
    /// A quick swell into a bright ting with a sparkly tail (Sounds/fortune_pop.wav). Fortune's default.
    case star
    /// Moon: a sci-fi bloop with a wobbly tail.
    case bloop
    /// Grenade: the pin's ping, the spoon's clink, and a soft puff.
    case pinPull
    /// Snowball: a soft snow crunch.
    case crunch
    /// Ornament: a bright glass ting.
    case glassTing
    /// Pumpkin spice: a soft thunk and a leafy crunch.
    case leafThunk
    /// Each theme's own sound (the default for the novelty themes).
    case themeSound
    case off

    /// The Pro pop sounds belong to the Pro themes.
    var isPro: Bool { !(self == .pop || self == .sparkle || self == .off || self == .themeSound) }
    var fileName: String? {
        switch self {
        case .pop: "pop"
        case .sparkle: "unicorn_pop"
        case .star: "fortune_pop"
        case .bloop: "moon_pop"
        case .pinPull: "grenade_pop"
        case .crunch: "snow_pop"
        case .glassTing: "ornament_pop"
        case .leafThunk: "pumpkin_pop"
        case .themeSound: GumPalette.current.popFile
        case .off: nil
        }
    }
    static var available: [PopChoice] {
        allCases.filter { c in
            let theme: GumPalette? = [.bloop: .moon, .pinPull: .grenade, .crunch: .snowball, .glassTing: .ornament, .leafThunk: .pumpkin][c]
            return GumPalette.seasonsReady || !(theme?.isHeld ?? false)
        }
    }

    var label: String {
        switch self {
        case .pop: "Pop"
        case .sparkle: "Sparkle"
        case .star: "Star"
        case .bloop: "Bloop"
        case .pinPull: "Pull the pin"
        case .crunch: "Snow crunch"
        case .glassTing: "Glass ting"
        case .leafThunk: "Leaf thunk"
        case .themeSound: "Match the theme"
        case .off: "Off"
        }
    }
}

enum BallStyle: String, CaseIterable, Sendable {
    /// Inflates as the meeting nears and pops when cleared. The owner may roll this back to `.steady`.
    case bubble
    /// A still ball that never grows or pops.
    case steady
}

/// Settings and small state, kept in the shared App Group so the widget (next sprint) can read them.
final class Prefs: @unchecked Sendable {
    static let suite = SettingsSuite.real
    let defaults: UserDefaults

    init(defaults: UserDefaults = UserDefaults(suiteName: Prefs.suite) ?? .standard) {
        self.defaults = defaults
    }

    /// The suite demo mode uses instead of the real one (item 11).
    static let demoSuite = SettingsSuite.demo

    /// The settings every part of the app uses: the real store, or in demo mode the throwaway one, emptied once at
    /// launch. Code reads and writes settings only through this (the CI guard checks it).
    static let current: Prefs = SettingsSuite.isDemo ? demo() : Prefs()

    /// Demo mode's settings (item 11: demo mode saves nothing). A separate store, emptied at every demo launch, so a
    /// demo never reads the owner's settings and never changes them, the theme and Surprise me included.
    static func demo(suiteName: String = demoSuite) -> Prefs {
        let store = UserDefaults(suiteName: suiteName) ?? UserDefaults()
        store.removePersistentDomain(forName: suiteName)
        return Prefs(defaults: store)
    }

    var onboarded: Bool {
        get { defaults.bool(forKey: "onboarded") }
        set { defaults.set(newValue, forKey: "onboarded") }
    }

    /// Minutes before the start that the alarm rings: 1, 2 or 5. Default 1.
    var leadMinutes: Int {
        get { let v = defaults.integer(forKey: "leadMinutes"); return v == 0 ? 1 : v }
        set { defaults.set(newValue, forKey: "leadMinutes") }
    }

    var ballStyle: BallStyle {
        get { BallStyle(rawValue: defaults.string(forKey: "ballStyle") ?? "") ?? .bubble }
        set { defaults.set(newValue.rawValue, forKey: "ballStyle") }
    }

    /// Countdown card on the Lock Screen and in the Dynamic Island for ten minutes before the alarm. Default on.
    var countdownCard: Bool {
        get { defaults.object(forKey: "countdownCard") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "countdownCard") }
    }

    /// Buzz that builds while Promptly is open in the last ten minutes. Default on.
    var buzz: Bool {
        get { defaults.object(forKey: "buzz") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "buzz") }
    }

    /// The gum pop sound when the bubble pops. Default on.
    /// Older on/off switch for the pop sound; only read to work out the default below.
    var popSound: Bool {
        get { defaults.object(forKey: "popSound") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "popSound") }
    }

    /// The one-day theme trial for free users.
    var trialTheme: String? {
        get { defaults.string(forKey: "trialTheme") }
        set { defaults.set(newValue, forKey: "trialTheme") }
    }
    var trialDay: String? {
        get { defaults.string(forKey: "trialDay") }
        set { defaults.set(newValue, forKey: "trialDay") }
    }
    var triedThemes: Set<String> {
        get { Set(defaults.stringArray(forKey: "triedThemes") ?? []) }
        set { defaults.set(Array(newValue), forKey: "triedThemes") }
    }
    /// The monthly "New this month" card.
    var whatsNewSeen: Set<String> {
        get { Set(defaults.stringArray(forKey: "whatsNewSeen") ?? []) }
        set { defaults.set(Array(newValue), forKey: "whatsNewSeen") }
    }
    var whatsNewIgnored: Int {
        get { defaults.integer(forKey: "whatsNewIgnored") }
        set { defaults.set(newValue, forKey: "whatsNewIgnored") }
    }
    var whatsNewLastShown: Date? {
        get { defaults.object(forKey: "whatsNewLastShown") as? Date }
        set { defaults.set(newValue, forKey: "whatsNewLastShown") }
    }

    /// Ring for Apple Reminders that have a time.
    var appleReminders: Bool {
        get { defaults.bool(forKey: "appleReminders") }
        set { defaults.set(newValue, forKey: "appleReminders") }
    }

    /// Reminders made inside Pop In.
    var ownReminders: [OwnReminder] {
        get { (defaults.data(forKey: "ownReminders")).flatMap { try? JSONDecoder().decode([OwnReminder].self, from: $0) } ?? [] }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "ownReminders") }
    }

    /// An extra, earlier alarm before the main one (minutes before the start); 0 for none.
    var earlyMinutes: Int {
        get { defaults.integer(forKey: "earlyMinutes") }
        set { defaults.set(newValue, forKey: "earlyMinutes") }
    }

    /// Skip meetings not yet accepted (tentative or unanswered). Declined ones are always skipped.
    var acceptedOnly: Bool {
        get { defaults.bool(forKey: "acceptedOnly") }
        set { defaults.set(newValue, forKey: "acceptedOnly") }
    }

    var workHours: WorkHours {
        get {
            let d = WorkHours.standard
            return WorkHours(on: defaults.bool(forKey: "workHoursOn"),
                             start: defaults.object(forKey: "workStart") as? Int ?? d.start,
                             end: defaults.object(forKey: "workEnd") as? Int ?? d.end,
                             days: Set(defaults.array(forKey: "workDays") as? [Int] ?? Array(d.days)))
        }
        set {
            defaults.set(newValue.on, forKey: "workHoursOn")
            defaults.set(newValue.start, forKey: "workStart")
            defaults.set(newValue.end, forKey: "workEnd")
            defaults.set(Array(newValue.days), forKey: "workDays")
        }
    }

    /// Alerts paused until this time, if any.
    var pausedUntil: Date? {
        get { defaults.object(forKey: "pausedUntil") as? Date }
        set { defaults.set(newValue, forKey: "pausedUntil") }
    }

    /// Surprise me: a different theme each day.
    var surprise: Bool {
        get { defaults.bool(forKey: "surprise") }
        set { defaults.set(newValue, forKey: "surprise") }
    }
    var lastSurpriseDay: String {
        get { defaults.string(forKey: "lastSurpriseDay") ?? "" }
        set { defaults.set(newValue, forKey: "lastSurpriseDay") }
    }

    /// Fortune theme: show a light meeting fortune on the card in the last ten minutes.
    /// Meetings joined from the bubble (counts toward the one-time rating prompt).
    var joins: Int {
        get { defaults.integer(forKey: "joins") }
        set { defaults.set(newValue, forKey: "joins") }
    }
    var askedForReview: Bool {
        get { defaults.bool(forKey: "askedForReview") }
        set { defaults.set(newValue, forKey: "askedForReview") }
    }
    var fortunes: Bool {
        get { defaults.object(forKey: "fortunes") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "fortunes") }
    }

    /// The pop sound the owner picked, or nil if they never picked one.
    var popChoiceSaved: PopChoice? {
        get { defaults.string(forKey: "popChoice").flatMap(PopChoice.init(rawValue:)) }
        set { defaults.set(newValue?.rawValue, forKey: "popChoice") }
    }

    /// The pop sound in use: the owner's pick, else Sparkle in Unicorn mode and Pop otherwise.
    var popChoice: PopChoice {
        if let saved = popChoiceSaved { return saved }
        if !popSound { return .off }
        switch gumColor {
        case .unicorn: return .sparkle
        case .fortune: return .star
        case .moon: return .bloop
        case .grenade: return .pinPull
        case .snowball: return .crunch
        case .ornament: return .glassTing
        case .pumpkin: return .leafThunk
        case .bubblegum, .coral: return .pop
        default: return .themeSound
        }
    }

    /// One-buzz nudges at 5 and 2 minutes before. Default off.
    var nudges: Bool {
        get { defaults.bool(forKey: "nudges") }
        set { defaults.set(newValue, forKey: "nudges") }
    }

    /// True after the first pop, so the one-time "Tap the bubble" line stops showing.
    var taughtPop: Bool {
        get { defaults.bool(forKey: "taughtPop") }
        set { defaults.set(newValue, forKey: "taughtPop") }
    }

    var gumColor: GumPalette {
        get { GumPalette(rawValue: defaults.string(forKey: GumPalette.key) ?? "") ?? .bubblegum }
        set { defaults.set(newValue.rawValue, forKey: GumPalette.key) }
    }

    /// System, Light, or Dark. Default System. An unknown saved value falls back to System.
    var appearance: AppearanceMode {
        get { AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system }
        set { defaults.set(newValue.rawValue, forKey: "appearance") }
    }

    var alarmSound: AlarmSoundChoice {
        get { AlarmSoundChoice(rawValue: defaults.string(forKey: "alarmSound") ?? "") ?? .recorded }
        set { defaults.set(newValue.rawValue, forKey: "alarmSound") }
    }

    /// Calendars that always get a full alarm, even for events without a video link.
    var alarmCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "alarmCalendarIDs") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "alarmCalendarIDs") }
    }

    /// Calendars that get a gentle notification instead of a full alarm.
    var gentleCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "gentleCalendarIDs") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "gentleCalendarIDs") }
    }

    /// Keep the screen on while Pop In is open (handy on an iPad left on the desk). Default off.
    var keepAwake: Bool {
        get { defaults.bool(forKey: "keepAwake") }
        set { defaults.set(newValue, forKey: "keepAwake") }
    }

    /// Calendars switched off. Everything else rings, so a newly added calendar is on by default.
    var disabledCalendarIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "disabledCalendarIDs") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "disabledCalendarIDs") }
    }

    /// Meetings joined or cleared: no alarm, and Home moves on to the next one.
    var clearedMeetingIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "clearedMeetingIDs") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "clearedMeetingIDs") }
    }

    /// The cleared meetings that were skipped with Not going (not popped), so they can be brought back until they
    /// start (item 7.2). Always a subset of `clearedMeetingIDs`. Added in 1.1; older versions ignore it.
    var skippedMeetingIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "skippedMeetingIDs") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "skippedMeetingIDs") }
    }

    /// Meetings the owner popped themselves (story 1.4): the only ones that count as "in a meeting". Not the same as
    /// cleared, which also holds Not going and meetings cleared along with another. Added in 1.1.
    var poppedMeetingIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "poppedMeetingIDs") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "poppedMeetingIDs") }
    }

    /// Meetings whose alarm was dismissed on the Lock Screen: no more repeats for them (story 1.2). Not the same as
    /// cleared: the meeting stays on Home. Added in 1.1; older versions ignore it.
    var dismissedMeetingIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "dismissedMeetingIDs") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "dismissedMeetingIDs") }
    }

    /// When each snoozed meeting's snooze rang (or will), kept after it fires so its repeats stay anchored there
    /// (story 1.2). Pruned when the meeting is cleared, over or gone.
    var snoozeRings: [String: Date] {
        get { ((defaults.dictionary(forKey: "snoozeRings") as? [String: Double]) ?? [:]).mapValues { Date(timeIntervalSince1970: $0) } }
        set { defaults.set(newValue.mapValues(\.timeIntervalSince1970), forKey: "snoozeRings") }
    }

    /// The repeat alarms scheduled for each meeting, so Dismiss can cancel them even when Pop In isn't running.
    var repeatAlarmIDs: [String: [String]] {
        get { (defaults.dictionary(forKey: "repeatAlarmIDs") as? [String: [String]]) ?? [:] }
        set { defaults.set(newValue, forKey: "repeatAlarmIDs") }
    }

    /// Meetings dropped by picking another at the same minute (story 1.1): no alarm, a quiet line with Join. Added in
    /// 1.1; older versions ignore it.
    var clashDroppedIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "clashDroppedIDs") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "clashDroppedIDs") }
    }

    /// Meetings the owner chose to keep ringing together after a same-minute clash.
    var clashKeptBothIDs: Set<String> {
        get { Set(defaults.stringArray(forKey: "clashKeptBothIDs") ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: "clashKeptBothIDs") }
    }
}

/// Written by the alarm's Join button (OpenMeetingIntent) and read when the app opens.
struct PendingJoin: Codable, Sendable {
    let meetingID: String
    let joinURL: String
    let date: Date

    private static let key = "pendingJoin"

    static func save(meetingID: String, joinURL: String, defaults: UserDefaults = Prefs.current.defaults) {
        let value = PendingJoin(meetingID: meetingID, joinURL: joinURL, date: .now)
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    /// Returns and removes the pending join if it is less than ten minutes old.
    static func take(now: Date = .now, defaults: UserDefaults = Prefs.current.defaults) -> PendingJoin? {
        guard let data = defaults.data(forKey: key) else { return nil }
        defaults.removeObject(forKey: key)
        guard let value = try? JSONDecoder().decode(PendingJoin.self, from: data),
              now.timeIntervalSince(value.date) < 600 else { return nil }
        return value
    }
}
