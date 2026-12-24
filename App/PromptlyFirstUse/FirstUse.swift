import XCTest

/// The first-use audit (playbook standards/first-use-audit.md): Pop In as a brand-new person meets it. No demo mode:
/// real permission prompts, the simulator's real calendar, real alarms. One test per run, on a fresh install.
@MainActor
final class FirstUse: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = true }

    private func seed(_ a: Audit, _ events: [String]) {
        let s = XCUIApplication(bundleIdentifier: "com.grahamdeno.audit.seeder")
        s.launchArguments = ["-seed"] + events
        s.launch()
        answer(["Allow Full Access", "OK", "Allow"], timeout: 4)
        let ok = s.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Seeded")).firstMatch.waitForExistence(timeout: 15)
        a.check("calendar seeded", ok, severity: 1, detail: s.staticTexts.firstMatch.label)
        s.terminate()
    }

    @discardableResult
    private func answer(_ names: [String], timeout: Double = 8) -> String? {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            for n in names {
                let b = springboard.buttons[n].firstMatch
                if b.exists && b.isHittable { b.tap(); return n }
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        return nil
    }

    private func setUpApp(_ a: Audit, calendar: Bool, alarms: Bool, notifications: Bool = true) {
        a.app.launchArguments = []
        a.app.launch()
        a.pause(2)
        a.shot("hello")
        a.labels("hello")
        a.tap("Allow calendar access", a.button(startingWith: "Allow calendar"), severity: 4)
        a.pause(1.5)
        a.shot("ios-asks-calendar")
        let c = answer(calendar ? ["Allow Full Access", "Allow"] : ["Don’t Allow", "Don't Allow"])
        a.check("answered the calendar prompt", c != nil, severity: 1, detail: c ?? "no prompt")
        a.pause(1.5)
        a.shot("alarms-why")
        a.tap("Allow alarms", a.button(startingWith: "Allow alarms"), severity: 4)
        a.pause(1.5)
        a.shot("ios-asks-alarms")
        let r = answer(alarms ? ["Allow"] : ["Don’t Allow", "Don't Allow"])
        a.check("answered the alarm prompt", r != nil, severity: 1, detail: r ?? "no prompt")
        if alarms {
            a.pause(1.5)
            a.shot("ios-asks-notifications")
            let n = answer(notifications ? ["Allow"] : ["Don’t Allow", "Don't Allow"])
            a.check("answered the notification prompt", n != nil, severity: 4, detail: n ?? "no prompt")
        }
        a.pause(2)
        if calendar {
            a.shot("which-calendars")
            a.labels("which-calendars")
            a.tap("Done", a.app.buttons["Done"], severity: 4)
            a.pause(1.5)
        }
        a.shot("covered")
        a.labels("covered")
    }

    private func finishSetup(_ a: Audit) {
        a.tap("Done (covered)", a.app.buttons["Done"], severity: 4)
        a.pause(2)
        a.shot("home")
        a.labels("home")
    }

    /// Pictures from now until `seconds` have passed.
    private func watch(_ a: Audit, _ name: String, seconds: Double, every: Double = 10) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            a.shot(name, note: Date().formatted(date: .omitted, time: .standard))
            a.pause(every)
        }
    }

    private func press(lock: Bool) {
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        Thread.sleep(forTimeInterval: 1)
        if !lock { XCUIDevice.shared.press(.home) }
    }

    /// Both permissions refused: what does a person see, and is there a way back?
    func testDeniedBoth() {
        let a = Audit("N1-denied-both"); defer { a.finish() }
        seed(a, ["Design review|30|30|https://zoom.us/j/5550100200"])
        setUpApp(a, calendar: false, alarms: false)
        finishSetup(a)
        a.tapAt(0.5, 0.85)
        a.pause(1.5)
        a.shot("bubble-tapped")
        a.tap("Open Settings", a.app.buttons["Open Settings"], severity: 4)
        a.pause(3)
        a.shot("ios-settings")
    }

    /// Calendar allowed, alarms refused, with a meeting coming up: does setup still promise a ring?
    func testDeniedAlarms() {
        let a = Audit("N2-denied-alarms"); defer { a.finish() }
        seed(a, ["Design review|30|30|https://zoom.us/j/5550100200"])
        setUpApp(a, calendar: true, alarms: false)
        finishSetup(a)
    }

    /// Everything allowed, nothing on the calendar.
    func testEmpty() {
        let a = Audit("N3-empty-calendar"); defer { a.finish() }
        seed(a, [])
        setUpApp(a, calendar: true, alarms: true)
        a.tap("Try a pop", a.app.buttons["Try a pop"], severity: 2)
        a.pause(2)
        a.shot("practice")
        a.tapAt(0.5, 0.85)
        a.pause(0.5)
        a.shot("practice-popped")
        a.pause(6)
        a.shot("home-empty")
        a.labels("home-empty")
        a.tapAt(0.5, 0.85)
        a.pause(2)
        a.shot("empty-bubble-tapped")
        a.app.terminate(); a.app.launch(); a.pause(2)
        a.tap("Settings", a.app.buttons["home-settings"], severity: 3)
        a.pause(1.5)
        a.shot("settings")
        a.app.swipeUp(); a.pause(1)
        a.shot("settings-2")
        a.app.swipeDown(); a.pause(1)
        a.tap("Pop In Pro", a.button(startingWith: "Pop In Pro"), severity: 2)
        a.pause(2)
        a.shot("pro")
    }

    /// The commonest calendar of all: an appointment with no video link, minutes away. Setup done, phone put down.
    func testNoLink() {
        let a = Audit("N4-no-video-link"); defer { a.finish() }
        seed(a, ["Dentist|5|30|12 Main Street", "Parent-teacher meeting|90|30|Lincoln School"])
        let start = Date().addingTimeInterval(5 * 60)
        setUpApp(a, calendar: true, alarms: true)
        finishSetup(a)
        XCUIDevice.shared.press(.home)
        a.pause(1)
        a.pause(max(0, start.timeIntervalSinceNow - 75))
        watch(a, "home-screen-around-ring-time", seconds: 150, every: 6)
        a.check("a notification reached the person", springboard.otherElements["NotificationShortLookView"].exists, severity: 4)
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        a.pause(1.5)
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        a.pause(1.5)
        a.shot("lock-screen-after")
        XCUIDevice.shared.press(.home)
        a.app.launch(); a.pause(2)
        a.shot("back-in-pop-in")
    }

    /// Notifications refused: setup and Home must say the appointment stays silent.
    func testNotificationsRefused() {
        let a = Audit("N9-notifications-refused"); defer { a.finish() }
        seed(a, ["Dentist|30|30|12 Main Street"])
        setUpApp(a, calendar: true, alarms: true, notifications: false)
        a.check("setup doesn't say covered", !a.text(containing: "You're covered").exists, severity: 4)
        finishSetup(a)
        a.check("Home says notifications are off", a.button(startingWith: "Notifications are off").exists, severity: 3)
    }

    /// Pop In stays open while an appointment without a link comes up.
    func testNoLinkOpen() {
        let a = Audit("N10-no-link-app-open"); defer { a.finish() }
        seed(a, ["Dentist|5|30|12 Main Street"])
        let start = Date().addingTimeInterval(5 * 60)
        setUpApp(a, calendar: true, alarms: true)
        finishSetup(a)
        a.pause(max(0, start.timeIntervalSinceNow - 75))
        watch(a, "pop-in-open-around-ring-time", seconds: 100, every: 4)
    }

    /// Only a meeting three days away: its alarm is already set.
    func testThreeDaysAhead() {
        let a = Audit("N11-three-days-ahead"); defer { a.finish() }
        seed(a, ["Monday review|4320|30|https://zoom.us/j/5550100200"])
        setUpApp(a, calendar: true, alarms: true)
        finishSetup(a)
        a.tap("Settings", a.app.buttons["home-settings"], severity: 3)
        a.pause(1.5)
        a.app.swipeUp(); a.app.swipeUp(); a.app.swipeUp()
        let version = a.text(containing: "Version")
        for _ in 0..<5 where version.exists { version.tap() }
        a.pause(1)
        a.app.swipeUp(); a.pause(1)
        a.shot("alarm-check")
        a.labels("alarm-check")
        a.check("one alarm is set", a.text(containing: "1 alarm set").exists, severity: 4)
    }

    /// A video meeting with the phone locked, then dismissed.
    func testVideoLocked() {
        let a = Audit("N5-video-locked"); defer { a.finish() }
        seed(a, ["Design review|5|30|https://zoom.us/j/5550100200"])
        let start = Date().addingTimeInterval(5 * 60)
        setUpApp(a, calendar: true, alarms: true)
        finishSetup(a)
        XCUIDevice.shared.press(.home)
        a.pause(2)
        a.shot("home-screen")
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        a.pause(max(0, start.timeIntervalSinceNow - 80))
        watch(a, "locked-around-ring-time", seconds: 75, every: 6)
        springboard.buttons.allElementsBoundByIndex.prefix(12).forEach { b in a.check("alarm button: \(b.label)", true) }
        let join = springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Join")).firstMatch
        if a.tap("Join on the alarm", join, severity: 3) { a.pause(5); a.shot("after-join") }
    }

    /// A video meeting while the phone is in use (Home Screen), then while Pop In is open.
    func testVideoInUse() {
        let a = Audit("N6-video-in-use"); defer { a.finish() }
        seed(a, ["Design review|5|30|https://zoom.us/j/5550100200", "Client call|9|30|https://teams.microsoft.com/l/meetup-join/demo"])
        let start = Date().addingTimeInterval(5 * 60)
        setUpApp(a, calendar: true, alarms: true)
        finishSetup(a)
        XCUIDevice.shared.press(.home)
        a.pause(max(0, start.timeIntervalSinceNow - 75))
        watch(a, "in-use-around-ring-time", seconds: 45, every: 5)
        a.app.activate()
        a.pause(3)
        a.shot("opened-while-ringing")
        a.labels("opened-while-ringing")
        a.tapAt(0.5, 0.88)
        a.pause(5)
        a.shot("after-pop")
        a.app.activate()
        a.pause(3)
        a.shot("back-home-next-meeting")
        a.pause(max(0, start.timeIntervalSinceNow + 4 * 60 - 70))
        watch(a, "pop-in-open-around-ring-time", seconds: 40, every: 6)
    }

    /// iPad, free version: the Desk mode button on Home.
    func testDeskMode() {
        let a = Audit("N8-ipad-desk-mode"); defer { a.finish() }
        a.launch("home", free: true)
        a.shot("ipad-home")
        a.tap("Desk mode", a.app.buttons["Desk mode"], severity: 3)
        a.pause(2)
        a.shot("desk-mode-tapped")
        a.check("tapping Desk mode shows something", a.app.buttons["Unlock Pro"].exists, severity: 3)
    }

    /// The bubble below Home's words answers a tap, at this run's text size.
    func testBubbleTap() {
        let a = Audit("N12-bubble-tap"); defer { a.finish() }
        for scene in ["empty", "home"] {
            a.launch(scene, free: true, settle: 2)
            a.shot(scene + "-before")
            a.tapAt(0.5, scene == "empty" ? 0.86 : 0.8)
            a.pause(1)
            a.shot(scene + "-tapped")
            a.labels(scene + "-tapped")
        }
    }

    /// Home's states side by side, in demo mode (free version), light then the run's text size.
    func testScenes() {
        let a = Audit("N7-scenes"); defer { a.finish() }
        for scene in ["home", "far", "now", "late", "clash", "missed", "paused", "outside", "reminder", "empty", "settings", "pro"] {
            a.launch(scene, free: true, settle: 2)
            a.shot(scene)
        }
    }
}
