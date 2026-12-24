import EventKit
import XCTest

@MainActor
final class GrokFirstUseAuditTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var shotIndex = 0
    private var outDir: URL!
    private var logLines: [String] = []
    private static let seedMarker = "[GROK_AUDIT_SEED]"

    override func setUp() {
        continueAfterFailure = true
        let env = ProcessInfo.processInfo.environment
        let base = env["GROK_AUDIT_OUT"] ?? (NSTemporaryDirectory() + "grok-audit")
        let cfg = env["GROK_AUDIT_CONFIG"] ?? "local"
        let testName = name.components(separatedBy: " ").last?.replacingOccurrences(of: "]", with: "") ?? "test"
        outDir = URL(fileURLWithPath: base).appending(path: cfg).appending(path: testName)
        try? FileManager.default.removeItem(at: outDir)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        shotIndex = 0
        logLines = []
    }

    override func tearDown() {
        let logText = logLines.joined(separator: "\n") + "\n"
        try? logText.write(to: outDir.appending(path: "log.txt"), atomically: true, encoding: .utf8)
        clearSeededEvents()
    }

    private func log(_ msg: String) {
        let line = String(format: "[%02d] %@", shotIndex, msg)
        logLines.append(line)
        print(line)
    }

    @discardableResult
    private func shot(_ label: String) -> String {
        shotIndex += 1
        let clean = label.replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: "/", with: "-")
        let file = String(format: "%02d-%@.png", shotIndex, clean)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try? png.write(to: outDir.appending(path: file))
        log("SHOT: \(file)")
        return file
    }

    private func launchFresh() {
        app.terminate()
        var args: [String] = []
        if let t = ProcessInfo.processInfo.environment["GROK_AUDIT_TEXT"], !t.isEmpty {
            args += ["-UIPreferredContentSizeCategoryName", t]
        }
        app.launchArguments = args
        app.launch()
        Thread.sleep(forTimeInterval: 2.0)
    }

    @discardableResult
    private func handleSystemAlert(allow: Bool, label: String, timeout: TimeInterval = 5.0) -> Bool {
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: timeout) else {
            log("No system alert for \(label)")
            return false
        }
        let buttons = alert.buttons.allElementsBoundByIndex.map { $0.label }
        log("System alert (\(label)): title='\(alert.label)' buttons=\(buttons)")
        shot("\(label)-system-alert")
        let allowNames = ["Allow Full Access", "Allow", "OK", "Continue"]
        let denyNames = ["Don\u{2019}t Allow", "Don't Allow", "Not Now", "Deny"]
        let wanted = allow ? allowNames : denyNames
        for name in wanted {
            let btn = alert.buttons[name]
            if btn.exists {
                btn.tap()
                Thread.sleep(forTimeInterval: 1.5)
                log("Tapped system alert button: \(name)")
                return true
            }
        }
        let fallback = allow ? alert.buttons.element(boundBy: alert.buttons.count - 1) : alert.buttons.element(boundBy: 0)
        if fallback.exists {
            log("Fallback tapping system alert button: \(fallback.label)")
            fallback.tap()
            Thread.sleep(forTimeInterval: 1.5)
            return true
        }
        return false
    }

    @discardableResult
    private func tapButton(_ title: String, timeout: TimeInterval = 5.0) -> Bool {
        let btn = app.buttons[title].firstMatch
        if btn.waitForExistence(timeout: timeout) {
            if !btn.isHittable {
                app.swipeUp()
                Thread.sleep(forTimeInterval: 0.5)
            }
            log("Tap button '\(title)' hittable=\(btn.isHittable) frame=\(NSCoder.string(for: btn.frame))")
            btn.tap()
            Thread.sleep(forTimeInterval: 1.5)
            return true
        }
        log("MISSING button '\(title)'")
        return false
    }

    private func ensureSeedCalendar(_ store: EKEventStore) -> EKCalendar? {
        if let cal = store.defaultCalendarForNewEvents, cal.allowsContentModifications {
            return cal
        }
        if let cal = store.calendars(for: .event).first(where: { $0.allowsContentModifications }) {
            return cal
        }
        guard let local = store.sources.first(where: { $0.sourceType == .local }) ?? store.sources.first else {
            return nil
        }
        let cal = EKCalendar(for: .event, eventStore: store)
        cal.title = "Work"
        cal.source = local
        do {
            try store.saveCalendar(cal, commit: true)
            log("Created local Work calendar for seeding")
            return cal
        } catch {
            log("Failed creating Work calendar: \(error)")
            return nil
        }
    }

    private func clearSeededEvents() {
        let store = EKEventStore()
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        let start = Date().addingTimeInterval(-24 * 3600)
        let end = Date().addingTimeInterval(72 * 3600)
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        for ev in store.events(matching: pred) {
            if (ev.notes ?? "").contains(Self.seedMarker) {
                try? store.remove(ev, span: .thisEvent, commit: false)
            }
        }
        try? store.commit()
    }

    private func seedEvent(title: String, startsInSeconds: TimeInterval, durationMinutes: Double = 30, url: String? = nil, isAllDay: Bool = false) {
        let store = EKEventStore()
        let status = EKEventStore.authorizationStatus(for: .event)
        guard status == .fullAccess else {
            log("WARNING: test runner calendar status = \(status.rawValue), cannot seed '\(title)'")
            return
        }
        guard let cal = ensureSeedCalendar(store) else {
            log("WARNING: no writable calendar found for '\(title)'")
            return
        }
        let ev = EKEvent(eventStore: store)
        ev.calendar = cal
        ev.title = title
        let start = Date().addingTimeInterval(startsInSeconds)
        ev.startDate = start
        ev.endDate = start.addingTimeInterval(durationMinutes * 60)
        ev.isAllDay = isAllDay
        if let url, let u = URL(string: url) {
            ev.url = u
            ev.notes = "\(Self.seedMarker)\nJoin: \(url)"
        } else {
            ev.notes = Self.seedMarker
        }
        do {
            try store.save(ev, span: .thisEvent, commit: true)
            log("Seeded event '\(title)' on calendar '\(cal.title)' in \(Int(startsInSeconds))s url=\(url ?? "none")")
        } catch {
            log("Failed to seed '\(title)': \(error)")
        }
    }

    private func dumpVisibleTexts(_ tag: String) {
        let texts = app.staticTexts.allElementsBoundByIndex.prefix(25).map { $0.label }.filter { !$0.isEmpty }
        let btns = app.buttons.allElementsBoundByIndex.prefix(20).map { "\($0.label)(h=\($0.isHittable))" }.filter { !$0.isEmpty }
        log("VISIBLE[\(tag)] texts=\(texts)")
        log("VISIBLE[\(tag)] buttons=\(btns)")
    }

    // MARK: Journey 1 + 2a + 3a: Fresh install, all permissions allowed, empty calendar
    func test01_J1_J2a_J3a_AllAllowed_Empty() {
        clearSeededEvents()
        launchFresh()
        shot("j1-first-screen")
        dumpVisibleTexts("j1-first-screen")

        tapButton("Allow calendar access")
        handleSystemAlert(allow: true, label: "j2a-calendar")
        shot("j2a-alarms-screen")
        dumpVisibleTexts("j2a-alarms-screen")

        tapButton("Allow alarms")
        handleSystemAlert(allow: true, label: "j2a-alarms")
        shot("j2a-calendars-choose")
        dumpVisibleTexts("j2a-calendars-choose")

        tapButton("Done")
        shot("j3a-covered-empty")
        dumpVisibleTexts("j3a-covered-empty")

        tapButton("Done")
        shot("j3a-home-empty")
        dumpVisibleTexts("j3a-home-empty")
    }

    // MARK: Journey 2b: All permissions refused
    func test02_J2b_AllRefused() {
        clearSeededEvents()
        launchFresh()
        shot("j2b-first-screen")

        tapButton("Allow calendar access")
        handleSystemAlert(allow: false, label: "j2b-calendar-deny")
        shot("j2b-alarms-screen")

        tapButton("Allow alarms")
        handleSystemAlert(allow: false, label: "j2b-alarms-deny")
        shot("j2b-calendars-choose")
        dumpVisibleTexts("j2b-calendars-choose")

        tapButton("Done")
        shot("j2b-covered-after-deny")
        dumpVisibleTexts("j2b-covered-after-deny")

        // Also test what happens if they tap "Try a pop" or "Done"
        tapButton("Done")
        shot("j2b-home-after-deny")
        dumpVisibleTexts("j2b-home-after-deny")
    }

    // MARK: Journey 2c: Calendar allowed, Alarms refused (with a real video meeting)
    func test03_J2c_CalAllowed_AlarmsRefused() {
        clearSeededEvents()
        seedEvent(title: "Team standup", startsInSeconds: 15 * 60, url: "https://zoom.us/j/123456789")
        launchFresh()

        tapButton("Allow calendar access")
        handleSystemAlert(allow: true, label: "j2c-calendar-allow")
        tapButton("Allow alarms")
        handleSystemAlert(allow: false, label: "j2c-alarms-deny")
        shot("j2c-calendars-choose")

        tapButton("Done")
        shot("j2c-covered-alarms-refused")
        dumpVisibleTexts("j2c-covered-alarms-refused")

        tapButton("Done")
        shot("j2c-home-alarms-refused")
        dumpVisibleTexts("j2c-home-alarms-refused")
    }

    // MARK: Journey 2d: Calendar refused, Alarms allowed
    func test04_J2d_CalRefused_AlarmsAllowed() {
        clearSeededEvents()
        launchFresh()

        tapButton("Allow calendar access")
        handleSystemAlert(allow: false, label: "j2d-calendar-deny")
        tapButton("Allow alarms")
        handleSystemAlert(allow: true, label: "j2d-alarms-allow")
        shot("j2d-calendars-choose")

        tapButton("Done")
        shot("j2d-covered-cal-refused")
        dumpVisibleTexts("j2d-covered-cal-refused")

        tapButton("Done")
        shot("j2d-home-cal-refused")
        dumpVisibleTexts("j2d-home-cal-refused")
    }

    // MARK: Journey 3b: Normal working day (ordinary non-video event first + video meeting second + all-day)
    func test05_J3b_NormalWorkingDay() {
        clearSeededEvents()
        seedEvent(title: "All-day offsite", startsInSeconds: 0, durationMinutes: 60, isAllDay: true)
        seedEvent(title: "Dentist appointment", startsInSeconds: 20 * 60, durationMinutes: 45, url: nil)
        seedEvent(title: "Design review", startsInSeconds: 60 * 60, durationMinutes: 30, url: "https://meet.google.com/abc-defg-hij")
        launchFresh()

        tapButton("Allow calendar access")
        handleSystemAlert(allow: true, label: "j3b-calendar")
        tapButton("Allow alarms")
        handleSystemAlert(allow: true, label: "j3b-alarms")
        shot("j3b-calendars-choose")

        tapButton("Done")
        shot("j3b-covered-nonvideo-next")
        dumpVisibleTexts("j3b-covered-nonvideo-next")

        tapButton("Done")
        shot("j3b-home-nonvideo-next")
        dumpVisibleTexts("j3b-home-nonvideo-next")

        if tapButton("Not going") {
            Thread.sleep(forTimeInterval: 1.0)
            shot("j3b-home-video-next-with-toast")
            dumpVisibleTexts("j3b-home-video-next")
        }
    }

    // MARK: Journeys 4, 5, 6, 7: Live event ring, Not going & Undo, Calendars & Lead time, Pop In Pro (Release)
    func test06_J4_J5_J6_J7_FullWalk() {
        clearSeededEvents()
        // Video meeting starting in 80s -> with 1 min lead, rings in ~20s while Pop In is open!
        seedEvent(title: "Quick sync", startsInSeconds: 80, durationMinutes: 15, url: "https://zoom.us/j/987654321")
        // Ordinary non-video event starting in 130s -> to test background quiet notification
        seedEvent(title: "Dentist check-in", startsInSeconds: 130, durationMinutes: 15, url: nil)
        // Later video meeting for Journey 5 (Join / Not going / Undo)
        seedEvent(title: "Product review", startsInSeconds: 45 * 60, durationMinutes: 30, url: "https://meet.google.com/xyz-uvwx-yz")
        launchFresh()

        tapButton("Allow calendar access")
        handleSystemAlert(allow: true, label: "j4-calendar")
        tapButton("Allow alarms")
        handleSystemAlert(allow: true, label: "j4-alarms")
        tapButton("Done") // Calendars
        tapButton("Done") // Covered
        shot("j4-home-before-ring")
        dumpVisibleTexts("j4-home-before-ring")

        // Journey 4a: Pop In open — wait up to 40s for NowView (alarm-card) to take over
        let alarmCard = app.descendants(matching: .any).matching(identifier: "alarm-card").firstMatch
        let rang = alarmCard.waitForExistence(timeout: 40)
        log("Journey 4a Pop In open ring appeared: \(rang)")
        shot("j4a-popin-open-ring")
        dumpVisibleTexts("j4a-popin-open-ring")

        if rang {
            tapButton("Not going")
            Thread.sleep(forTimeInterval: 1.0)
        }

        // Journey 4b: Background Pop In (phone in use) before Dentist check-in (ordinary non-video event)
        // Wait until ~5s past Dentist check-in's quiet notification time (1 min before start)
        shot("j4b-home-dentist-next")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 30.0)
        shot("j4b-background-nonvideo-check")
        let notifAlert = springboard.otherElements.matching(NSPredicate(format: "label CONTAINS[c] 'Dentist'")).firstMatch
        log("Journey 4b non-video quiet notification visible on SpringBoard: \(notifAlert.exists)")
        app.activate()
        Thread.sleep(forTimeInterval: 2.0)

        // Clear Dentist check-in so Product review is next
        if app.staticTexts["Dentist check-in"].exists {
            tapButton("Not going")
            Thread.sleep(forTimeInterval: 1.0)
        }

        // Journey 5: Not going + 5s undo toast + post-5s quiet strip Undo + restore + pop bubble
        shot("j5-before-not-going")
        if tapButton("Not going") {
            shot("j5-not-going-toast")
            Thread.sleep(forTimeInterval: 6.0)
            shot("j5-after-toast-quiet-strip")
            dumpVisibleTexts("j5-after-toast-quiet-strip")
            let undoBtn = app.buttons["undo-skip"].firstMatch
            if undoBtn.waitForExistence(timeout: 3) {
                undoBtn.tap()
                Thread.sleep(forTimeInterval: 1.0)
                shot("j5-after-undo-restored")
            } else {
                log("MISSING undo-skip button after 5s toast")
            }
        }

        // Journey 6: Settings -> Calendars & Ring before
        let gear = app.buttons["home-settings"].firstMatch
        if gear.waitForExistence(timeout: 5) {
            gear.tap()
            Thread.sleep(forTimeInterval: 1.5)
            shot("j6-settings-main")
            dumpVisibleTexts("j6-settings-main")

            // Open Calendars
            let cals = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Calendars'")).firstMatch
            if cals.waitForExistence(timeout: 3) {
                cals.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("j6-calendars-page")
                dumpVisibleTexts("j6-calendars-page")
                // Tap Smart menu to see Pro-locked choices
                let smart = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Smart'")).firstMatch
                if smart.exists {
                    smart.tap()
                    Thread.sleep(forTimeInterval: 1.0)
                    shot("j6-calendars-smart-menu")
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()
                    Thread.sleep(forTimeInterval: 0.5)
                }
                let back = app.navigationBars.buttons.element(boundBy: 0)
                if back.exists { back.tap(); Thread.sleep(forTimeInterval: 1.0) }
            }

            // Open Ring before
            let ringBefore = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Ring before'")).firstMatch
            if ringBefore.waitForExistence(timeout: 3) {
                ringBefore.tap()
                Thread.sleep(forTimeInterval: 1.5)
                shot("j6-ring-before-page")
                dumpVisibleTexts("j6-ring-before-page")
                let twoMin = app.buttons.matching(NSPredicate(format: "label CONTAINS '2 minutes'")).firstMatch
                if twoMin.exists { twoMin.tap(); Thread.sleep(forTimeInterval: 1.0) }
                shot("j6-ring-before-changed-2min")
                let tenMin = app.buttons.matching(NSPredicate(format: "label CONTAINS '10 minutes'")).firstMatch
                if tenMin.exists {
                    tenMin.tap()
                    Thread.sleep(forTimeInterval: 1.5)
                    shot("j7-pro-sheet-release")
                    dumpVisibleTexts("j7-pro-sheet-release")
                    app.swipeUp()
                    Thread.sleep(forTimeInterval: 0.8)
                    shot("j7-pro-sheet-scrolled")
                }
            }
        }
    }
}
