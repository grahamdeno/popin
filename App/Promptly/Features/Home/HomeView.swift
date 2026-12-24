import SwiftUI
import UIKit

/// Home: the next meeting and how long until it. The gum bubble inflates underneath; tap it to pop it and join.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var addingReminder = false
    @State private var playing = false
    /// True when Home opened Pop for fun straight into the waiting room.
    @State private var playWaitingRoom = false
    @State private var showGallery = false
    @State private var showCalendars = ScreenshotMode.scene.map { [ScreenshotScene.settings, .pro, .manycals].contains($0) } ?? false

    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 32
    /// "Clear skies": 22 pt at the default size, growing with text size (story 8.7).
    @ScaledMetric(relativeTo: .title2) private var emptyTitleSize: CGFloat = 22
    /// "Pop In can't see your calendar" grows with text size (story 8.8).
    @ScaledMetric(relativeTo: .title) private var noticeTitleSize: CGFloat = 30
    /// The countdown: 88 pt at the default size, growing with text size up to `countdownCap`.
    @ScaledMetric(relativeTo: .largeTitle) private var countSize: CGFloat = 88
    /// 8.9: on a regular-width iPad the countdown starts at 110 pt, under the same one-line cap.
    @ScaledMetric(relativeTo: .largeTitle) private var padCountSize: CGFloat = 110
    @ScaledMetric(relativeTo: .title2) private var unitSize: CGFloat = 22

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The column's own height, so its scroll area is only as tall as its content (the bubble stays tappable below).
    @State private var columnContentHeight: CGFloat = .infinity

    /// The largest the countdown grows. "23 h 59" has to stay on one line on the smallest supported iPhone (375 pt
    /// wide, a 303 pt card): at about 0.6 em a digit that is room for roughly 125 pt, so 112 keeps a margin. Checked
    /// by the small-phone big-text picture and Apple's textClipped audit.
    private static let countdownCap: CGFloat = 112
    /// On iPhone the column's bottom stops at this share of the screen height; the bottom quarter stays for the bubble.
    /// At accessibility sizes the card may use more of the screen and scroll, with a Join bar kept for the bubble.
    private static let columnReach: CGFloat = 0.75
    private static let accessibilityReach: CGFloat = 0.88

    @State private var lastTouch = Date()
    @Environment(\.scenePhase) private var scenePhase
    @State private var quiet = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let upcoming = model.upcoming(at: now)
            let next = model.calendarAuthorized && model.alarmsAuthorized ? upcoming.first : nil
            let progress = next.map { Countdown.progress(now: now, start: $0.start) } ?? 0
            let overdue = next.map { model.sinceRing($0, now: now) } ?? 0
            let quietNow = QuietMode.isQuiet(now: now, lastTouch: lastTouch, nextStart: next?.start)

            Group {
            if sizeClass == .regular {
                // iPad: the header spans the full width; the agenda on the left, the bubble centred on the right.
                ZStack {
                    Brand.canvas.ignoresSafeArea()
                    VStack(spacing: 0) {
                        header
                        HStack(spacing: 0) {
                            scrollColumn(now: now, upcoming: upcoming, next: next, onPhone: false)
                                .frame(maxWidth: 480, alignment: .leading)
                                .padding(.horizontal, 32)
                            bubble(next: next, progress: progress, overdue: overdue, maxSize: 760)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
            } else {
                // iPhone: the bubble keeps its size underneath. The header is fixed; the column scrolls over the bubble.
                GeometryReader { geo in
                    let full = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
                    let reach = typeSize.isAccessibilitySize ? Self.accessibilityReach : Self.columnReach
                    let columnHeight = max(0, full * reach - geo.safeAreaInsets.top)
                    ZStack(alignment: .top) {
                        Brand.canvas.ignoresSafeArea()
                        bubble(next: next, progress: progress, overdue: overdue, maxSize: 880)
                            .ignoresSafeArea()
                        VStack(spacing: 0) {
                            header
                            scrollColumn(now: now, upcoming: upcoming, next: next, onPhone: true)
                        }
                        .frame(height: columnHeight, alignment: .top)
                        if typeSize.isAccessibilitySize, let next {
                            accessibilityJoinBar(next)
                        }
                    }
                }
            }
            }
            .onChange(of: quietNow, initial: true) { _, q in quiet = q }
        }
        .environment(\.themeStill, quiet || PowerWatch.shared.strained)
        // Coming back to Pop In counts as a touch, so it never opens already in quiet mode.
        .onChange(of: scenePhase) { _, p in if p == .active { lastTouch = .now; quiet = false } }
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in
            lastTouch = .now
            quiet = false
        })
        .hapticRamp(until: model.upcoming(at: .now).first?.start, enabled: model.buzz && model.arrived == nil)
        .overlay { DiscoLights().ignoresSafeArea().environment(\.themeStill, quiet || PowerWatch.shared.strained) }
        // 8.16: the toast rises from the bottom edge with a quick, firm spring; with Reduce Motion it simply appears.
        // The animation is scoped to the toast, so the card and bubble don't animate with it.
        .overlay(alignment: .bottom) {
            ZStack { undoToast }
                .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: model.lastCleared?.id)
        }
        // A theme picked here applies when the sheet closes, as from Settings (8.15).
        .sheet(isPresented: $showGallery, onDismiss: { model.applyPendingTheme() }) {
            NavigationStack { ThemeGalleryPage() }
                .environment(model)
                .sheet(isPresented: Binding(get: { model.showPro }, set: { model.showPro = $0 })) {
                    ProView().environment(model)
                }
        }
        .fullScreenCover(isPresented: $playing) {
            PopPlayground(startInWaitingRoom: playWaitingRoom).environment(model)
        }
        // If a meeting's alarm arrived while Pop for fun was up, show its screen once the game steps aside.
        .onChange(of: playing) { _, open in
            if !open { playWaitingRoom = false }
            guard !open, let m = model.arrived else { return }
            model.arrived = nil
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                model.arrived = m
            }
        }
        .onAppear { if ScreenshotMode.scene == .playground { playing = true } }
        .sheet(isPresented: $addingReminder) {
            AddReminderSheet().environment(model)
        }
        .sheet(isPresented: $showCalendars, onDismiss: { model.applyPendingTheme() }) {
            SettingsView()
                .environment(model)
                .onAppear { model.settingsOpen = true }
                .onDisappear { model.settingsOpen = false }
        }
        .onChange(of: model.closeSettings) { _, close in
            if close { showCalendars = false; showGallery = false; model.closeSettings = false }
        }
    }

    /// The Fortune ball's words: in the last fifteen minutes before a real meeting, and always on the Practice demo.
    private func fortune(for next: Meeting?, now: Date) -> String? {
        guard model.gumColor == .fortune, model.fortunes, let next else { return nil }
        guard isDemo(next) || Fortunes.shows(start: next.start, now: now) else { return nil }
        return Fortunes.fortune(for: next.id)
    }

    private func bubble(next: Meeting?, progress: Double, overdue: TimeInterval, maxSize: CGFloat) -> some View {
        let words = fortune(for: next, now: .now)
        return BubbleView(
            progress: progress,
            overdue: overdue,
            style: model.ballStyle,
            popCount: model.popCount,
            skipCount: model.skipCount,
            accessibilityTitle: next.map { ($0.joinURL == nil ? "Pop the bubble to clear " : "Pop the bubble to join ") + $0.title
                + (words.map { ". Fortune: " + $0 } ?? "") } ?? (model.calendarAuthorized ? "Pop for fun" : ""),
            maxSize: maxSize,
            onPop: next.map { meeting -> () -> Void in
                { if let url = model.join(meeting), !ScreenshotMode.isOn { openURL(url) } }
            } ?? (model.calendarAuthorized && model.alarmsAuthorized ? {
                playWaitingRoom = false
                playing = true
            } : nil)
        )
        .environment(\.fortuneText, words)
    }

    /// The column scrolls under the fixed header. On iPhone it is only as tall as its content (up to the space the
    /// header leaves), so the bubble below it can still be tapped.
    private func scrollColumn(now: Date, upcoming: [Meeting], next: Meeting?, onPhone: Bool) -> some View {
        GeometryReader { geo in
            ScrollView {
                textColumn(now: now, upcoming: upcoming, next: next, showThen: onPhone, later: onPhone ? [] : Array(upcoming.dropFirst().prefix(5)))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { columnContentHeight = $0 }
                    // 8.9: on iPad the card sits centred beside the bubble; a taller column scrolls from the top.
                    .frame(minHeight: onPhone ? 0 : geo.size.height, alignment: onPhone ? .top : .center)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: onPhone ? columnContentHeight : .infinity)
    }

    /// Everything the column holds, top to bottom: the paused line, the card, the clash card, the new themes card.
    private func textColumn(now: Date, upcoming: [Meeting], next: Meeting?, showThen: Bool, later: [Meeting]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let until = model.pausedUntil, until > now { pausedLine(until) }
            if model.calendarAuthorized && model.alarmsAuthorized && model.offersNotifications(upcoming, now: now) { notificationsLine }
            Group {
                if !model.calendarAuthorized || !model.alarmsAuthorized {
                    permissionNotice.glassCard()
                } else if let next {
                    meetingBlock(next, now: now, then: showThen ? upcoming.dropFirst().first : nil)
                } else {
                    emptyBlock.glassCard()
                }
            }
            if model.calendarAuthorized && model.alarmsAuthorized {
                quietStrip(then: nil,
                           skipped: model.skippedLines(at: now), dropped: model.droppedLines(at: now), now: now)
            }
            whatsNewCard
            if next != nil, !later.isEmpty { todayList(later, now: now) }
        }
    }

    /// Words and their button in one row; at accessibility sizes the button goes underneath, so no word breaks.
    private func sideBySide<Content: View>(spacing: CGFloat = 8, stacked: HorizontalAlignment = .leading,
                                           @ViewBuilder _ content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: stacked, spacing: spacing))
                                                  : AnyLayout(HStackLayout(spacing: spacing))
        return layout { content() }
    }

    /// "Notifications are off · Turn on": see `offersNotifications` for when. iOS asks once; after a refusal only
    /// Settings can turn them on.
    private var notificationsLine: some View {
        Button {
            if model.notifications == .notAsked {
                Task { await model.requestNotificationAccess() }
            } else if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        } label: {
            sideBySide {
                Label("Notifications are off, so events that don't ring stay silent", systemImage: "bell.slash")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Brand.accentText)
                    .fixedSize(horizontal: false, vertical: true)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text("Turn on")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(Capsule().fill(Brand.quietFill))
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .plate(cornerRadius: 22)
    }

    /// "Paused until 3:00 PM · Resume": the first row of the column, at least 44 pt. The card does not repeat it.
    private func pausedLine(_ until: Date) -> some View {
        Button { model.resume() } label: {
            sideBySide {
                Label("Paused until \(until.formatted(date: .omitted, time: .shortened))", systemImage: "pause.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Brand.accentText)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text("Resume")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(Capsule().fill(Brand.quietFill))
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, typeSize.isAccessibilitySize ? 10 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .plate(cornerRadius: 22)
        .accessibilityLabel("Paused until \(until.formatted(date: .omitted, time: .shortened)), Resume")
    }

    /// At most once a month: the themes that just arrived. Opening it or waving it away both count as seen.
    @ViewBuilder
    private var whatsNewCard: some View {
        let _ = model.whatsNewTick
        let fresh = model.whatsNew
        if !fresh.isEmpty {
            HStack(spacing: 12) {
                HStack(spacing: -10) {
                    ForEach(fresh.prefix(3), id: \.self) { SwatchBall(palette: $0).frame(width: 30, height: 30) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("New this month").font(.footnote.weight(.medium)).foregroundStyle(Brand.secondary)
                    Text(fresh.map(\.label).formatted(.list(type: .and)))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink).lineLimit(2)
                    Text(model.store.isPro ? "Included with Pro" : "Try one free for a day")
                        .font(.footnote).foregroundStyle(Brand.accentText)
                }
                Spacer(minLength: 4)
                Button { model.whatsNewDismissed(fresh) } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(Brand.secondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, 16)
            .contentShape(Rectangle())
            .onTapGesture { model.whatsNewOpened(fresh); showGallery = true }
            .plate(cornerRadius: 22)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
        }
    }

    private func todayList(_ items: [Meeting], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !items.isEmpty {
                Text("LATER TODAY")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.secondary)
                    .padding(.top, 24)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(items) { item in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(Countdown.time(item.start, now: now))
                        .lineLimit(1)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.accentText)
                        .fixedSize()
                        .frame(minWidth: 72, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.body)
                            .foregroundStyle(Brand.ink)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let service = item.service {
                            Text(service.rawValue).font(.caption).foregroundStyle(Brand.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(model.ringsFully(item) ? "Rings" : "Quiet")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Brand.secondary)
                }
            }
        }
    }

    /// Fixed at the top, with a dedicated + for a quick reminder. ⋯ holds the other actions; the gear opens Settings.
    private var header: some View {
        HStack(spacing: 8) {
            Wordmark()
            Spacer()
            GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
            Button { addingReminder = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(GumPalette.current.accentText))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a reminder")
            .accessibilityIdentifier("home-plus")
            .accessibilityShowsLargeContentViewer()
            Menu {
                Button("Pop for fun", systemImage: "circle.hexagongrid") {
                    playWaitingRoom = false
                    playing = true
                }
                Button("Theme", systemImage: "paintpalette") { showGallery = true }
                if let until = model.pausedUntil, until > .now {
                    Button("Resume alerts", systemImage: "bell") { model.resume() }
                } else {
                    Menu("Pause alerts", systemImage: "pause") {
                        Button("For 1 hour") { model.pause(until: .now.addingTimeInterval(3600)) }
                        Button("For 2 hours") { model.pause(until: .now.addingTimeInterval(7200)) }
                        Button("For the rest of today") { model.pause(until: PauseRule.endOfDay(from: .now)) }
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Brand.ink)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .contentShape(Circle())
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("home-more")
            .accessibilityShowsLargeContentViewer()
            Button { showCalendars = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(Brand.ink)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("home-settings")
            .accessibilityShowsLargeContentViewer()
            }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Brand.canvas, ignoresSafeAreaEdges: .top)
        .overlay(alignment: .bottomTrailing) {
            if sizeClass == .regular {
                Button {
                    if !model.store.isPro { model.showPro = true } else { model.keepAwake.toggle() }
                } label: {
                    Label("Desk mode", systemImage: "moon")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Brand.secondary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(Brand.card))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 24)
                .offset(y: 36)
                .accessibilityLabel(model.keepAwake ? "Desk mode on" : "Desk mode")
            }
        }
    }

    /// One card holds the meeting and its countdown: the meta row, the title, the countdown, the time
    /// span, the clash card, the bubble hint and Not going, then the Then row docked in the footer.
    private func meetingBlock(_ meeting: Meeting, now: Date, then: Meeting?) -> some View {
        let parts = Countdown.parts(now: now, start: meeting.start)
        let started = meeting.start <= now
        let demo = isDemo(meeting)
        let nextWord = model.gumColor == .moon ? "Next transmission" : "Next"
        let label = demo ? "Practice" : meeting.calendarID == OwnReminder.calendarID || meeting.calendarID == CalendarService.remindersCalendarID ? "Reminder" : [started ? "Happening now" : nextWord, meeting.service?.rawValue].compactMap { $0 }.joined(separator: " · ")
        let paused = model.isPaused(meeting, now: now)
        let rings = model.ringsFully(meeting) && !paused
        let how: String = paused ? (meeting.service?.rawValue ?? "")
            : rings ? (model.earlyMinutes > model.leadMinutes ? "Rings \(model.earlyMinutes) and \(model.leadMinutes) min before" : "Rings \(model.leadMinutes) min before")
            : model.notifications != .allowed ? "No alert, notifications are off"
            : model.workHours.contains(meeting.start) ? "Quiet notification only" : "Outside work hours, quiet notification"
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                metaRow(label: label, how: how, rings: rings, showsHow: !demo && !started && !paused)
                Text(meeting.title)
                    .font(Brand.display(titleSize))
                    .tracking(-0.4)
                    .foregroundStyle(Brand.ink)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: meeting.joinURL == nil ? "Clear" : "Join") {
                if let url = model.join(meeting) { openURL(url) }
            }
            .accessibilityAction(named: Text(SkipRule.skipWord(reminder: SkipRule.isReminder(meeting)))) { model.clear(meeting) }
            if !demo { countdown(parts) }
            Text(demo ? "Practice: pop the bubble below." : Countdown.span(meeting, now: now))
                .font(.callout)
                .foregroundStyle(Brand.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, demo ? 12 : 4)
            if let group = model.clash(for: meeting, now: now) {
                clashCard(group, now: now)
                    .padding(.top, 14)
            }
            footer(meeting, now: now, demo: demo)
                .padding(.top, 18)
            if PopGame.showsHomeWaitingRoom(start: meeting.start, now: now, demo: demo) {
                Button {
                    playWaitingRoom = true
                    playing = true
                } label: {
                    Text("Pop while you wait")
                        .font(.system(.callout, design: .rounded).weight(.medium))
                        .foregroundStyle(Brand.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Capsule().fill(Brand.quietFill))
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
                .accessibilityLabel("Pop while you wait")
                .accessibilityHint("Opens the waiting room until this meeting starts")
            }
            if let then {
                Divider().overlay(Brand.hairline).padding(.top, 16)
                thenRow(then, now: now).padding(.top, 12)
            }
        }
        .glassCard()
    }

    /// "Next · service" on the leading side and "Rings…" on the trailing side. At accessibility sizes they stack.
    @ViewBuilder
    private func metaRow(label: String, how: String, rings: Bool, showsHow: Bool) -> some View {
        let left = HStack(spacing: 6) {
            Circle().fill(Brand.coral).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Brand.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        let right = Label {
            Text(how)
        } icon: {
            Image(systemName: rings ? "bell.fill" : "bell.slash")
                .symbolEffect(.wiggle, options: .nonRepeating, isActive: rings && !reduceMotion)
                .accessibilityHidden(true)
        }
            .font(.footnote.weight(.medium))
            .foregroundStyle(rings ? Brand.accentText : Brand.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                left
                if showsHow { right }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                left
                Spacer(minLength: 8)
                if showsHow && !how.isEmpty { right.multilineTextAlignment(.trailing) }
            }
        }
    }

    /// The big countdown. It never shrinks to fit (no `minimumScaleFactor`), so it keeps its size when the hint
    /// line appears; the title wraps instead.
    private func countdown(_ parts: (big: String, unit: String)) -> some View {
        CountdownFace(parts: parts,
                      bigSize: min(sizeClass == .regular ? padCountSize : countSize, Self.countdownCap),
                      unitSize: unitSize,
                      reduceMotion: reduceMotion)
            .padding(.top, 14)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("countdown")
    }

    /// Join (or Pop) and Not going, each at least 44 pt. At accessibility sizes they stack, full width.
    @ViewBuilder
    private func footer(_ meeting: Meeting, now: Date, demo: Bool) -> some View {
        let hint = hintText(meeting, now: now, demo: demo)
        let notGoing = Button { model.clear(meeting) } label: {
            Text(demo ? "Skip" : SkipRule.skipWord(reminder: SkipRule.isReminder(meeting)))
        }
        .buttonStyle(SecondaryButtonStyle(height: 44, fill: typeSize.isAccessibilitySize))
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                if let hint { hintLabel(hint) }
                notGoing
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                if let hint { hintLabel(hint) }
                Spacer(minLength: 8)
                notGoing
            }
        }
    }

    /// The bubble is the main button. This line teaches it: before the first pop, how to pop; after it, a reminder
    /// in the last ten minutes of a meeting with a link.
    private func hintText(_ meeting: Meeting, now: Date, demo: Bool) -> (words: String, accent: Bool)? {
        if !model.taughtPop { return ("Tap the bubble to pop it and join.", false) }
        if !demo, meeting.joinURL != nil, meeting.start.timeIntervalSince(now) < 10 * 60 {
            return ("Pop the bubble to join", true)
        }
        return nil
    }

    private func hintLabel(_ hint: (words: String, accent: Bool)) -> some View {
        Label(hint.words, systemImage: "hand.tap")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(hint.accent ? Brand.accentText : Brand.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func joinTitle(_ meeting: Meeting, demo: Bool) -> String {
        if demo { return "Pop" }
        if SkipRule.isReminder(meeting) || meeting.joinURL == nil { return "Pop" }
        if let service = meeting.service { return "Join \(service.rawValue)" }
        return "Join"
    }

    private func joinMeeting(_ meeting: Meeting) {
        if let url = model.join(meeting), !ScreenshotMode.isOn { openURL(url) }
    }

    /// A Join bar kept on screen at accessibility sizes, so the meeting can still be joined when the card scrolls.
    private func accessibilityJoinBar(_ meeting: Meeting) -> some View {
        VStack {
            Spacer()
            Button { joinMeeting(meeting) } label: {
                Text(joinTitle(meeting, demo: isDemo(meeting)))
            }
            .buttonStyle(AccentButtonStyle(height: 50))
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .allowsHitTesting(true)
    }

    /// "Then 10:30 AM · Title", docked in the card footer so the bubble never peeks between two plates.
    private func thenRow(_ then: Meeting, now: Date) -> some View {
        let time = Countdown.time(then.start, now: now)
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Then \(time)").fixedSize(horizontal: false, vertical: true)
                    Text(then.title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Then \(time) ·").foregroundStyle(Brand.secondary).fixedSize()
                    Text(then.title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Brand.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Same-minute meetings: pick one to ring, or keep both.
    private func clashCard(_ group: [Meeting], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Double-booked · \(Countdown.time(group[0].start, now: now))")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.accentText)
                Spacer()
                Text("Ring only for")
                    .font(.caption)
                    .foregroundStyle(Brand.secondary)
            }
            ForEach(group) { m in
                Button {
                    Feedback.pick()
                    model.pick(m, from: group)
                } label: {
                    HStack(spacing: 10) {
                        Circle().fill(Brand.coral).frame(width: 8, height: 8).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.ink)
                            Text([m.service?.rawValue, Countdown.span(m, now: now)].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Brand.secondary)
                        }
                        Spacer()
                        Image(systemName: "circle")
                            .foregroundStyle(Brand.secondary)
                    }
                    .padding(12)
                    .frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Brand.quietFill))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.title)
                .accessibilityHint("Ring only for this meeting")
            }
            Button {
                Feedback.pick()
                model.ringForBoth(group)
            } label: {
                Text("Ring for both")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.accentText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("clash-pick")
    }

    /// The quiet strip under the card: skipped and dropped meetings that can still come back.
    @ViewBuilder
    private func quietStrip(then: Meeting?, skipped: [Meeting], dropped: [Meeting] = [], now: Date) -> some View {
        if then != nil || !skipped.isEmpty || !dropped.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                if let then { thenRow(then, now: now).padding(.vertical, 12) }
                ForEach(skipped) { skippedRow($0, now: now) }
                ForEach(dropped) { droppedRow($0, now: now) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .plate(cornerRadius: 18)
        }
    }

    /// Story 1.1: "Not ringing: 1:00 PM Design review · Join · Undo" for a meeting dropped by a pick. Stacks at
    /// accessibility sizes, like the skipped row.
    private func droppedRow(_ meeting: Meeting, now: Date) -> some View {
        let words = Text(ClashRule.droppedLine(title: meeting.title, time: Countdown.time(meeting.start, now: now)))
            .font(.subheadline)
            .foregroundStyle(Brand.secondary)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
        let actions = HStack(spacing: 4) {
            if let url = meeting.joinURL {
                Button { openURL(url) } label: {
                    Text("Join")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.ink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Join \(meeting.title)")
            }
            if meeting.start > now {
                Button { Feedback.undo(); model.unpick(meeting) } label: {
                    Text("Undo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.ink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Undo the pick, ring for \(meeting.title)")
            }
        }
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) { words.padding(.top, 8); actions }
            } else {
                HStack(alignment: .center, spacing: 10) { words; Spacer(minLength: 4); actions }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    /// "Not going: 3:00 PM Design review · Undo" until the meeting starts. Undo brings it back with its alarm.
    private func skippedRow(_ meeting: Meeting, now: Date) -> some View {
        let words = Text(SkipRule.line(title: meeting.title, time: Countdown.time(meeting.start, now: now),
                                       reminder: SkipRule.isReminder(meeting)))
            .font(.subheadline)
            .foregroundStyle(Brand.secondary)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
        let undo = Button { Feedback.undo(); model.restore(meeting) } label: {
            Text("Undo")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Brand.ink)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Undo \(SkipRule.skipWord(reminder: SkipRule.isReminder(meeting))), \(meeting.title)")
        .accessibilityIdentifier("undo-skip")
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) { words.padding(.top, 8); undo }
            } else {
                HStack(alignment: .center, spacing: 12) { words; Spacer(minLength: 4); undo }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The "Try a pop" practice meeting: no countdown to wait for, just pop it.
    private func isDemo(_ meeting: Meeting) -> Bool { meeting.eventID == "demo" }

    /// A calm empty state: Clear skies, a practice pop, and a quick reminder.
    private var emptyBlock: some View {
        VStack(spacing: 8) {
            Text("Next 48 hours")
                .font(.caption.weight(.medium))
                .foregroundStyle(Brand.secondary)
            Text("Clear skies")
                .font(Brand.display(emptyTitleSize))
                .foregroundStyle(Brand.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text("No meetings in the next 48 hours.")
                .font(.callout)
                .foregroundStyle(Brand.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            sideBySide(spacing: 10, stacked: .center) {
                Button { model.startDemo() } label: {
                    Text("Try a pop")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Brand.accentText)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                Button { addingReminder = true } label: {
                    Text("Add a reminder")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Brand.ink)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(Brand.quietFill))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            Text("Your bubble rises again before the next one.")
                .font(.footnote)
                .foregroundStyle(Brand.secondary)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    /// Five seconds to take back a pop or a "Not going", on the plate, low on the screen.
    @ViewBuilder
    private var undoToast: some View {
        if let last = model.lastCleared {
            let words = Text(SkipRule.toast(title: last.title, skipped: model.lastClearedSkipped, reminder: SkipRule.isReminder(last)))
                .font(.subheadline)
                .foregroundStyle(Brand.ink)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            let undo = Button { Feedback.undo(); model.undoClear() } label: {
                Text("Undo")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.ink)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 0) { words.padding(.top, 10); undo }
                } else {
                    HStack(spacing: 12) { words; undo }
                }
            }
            .padding(.horizontal, 18)
            .plate(cornerRadius: 22)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: last.id) {
                try? await Task.sleep(for: .seconds(5))
                if model.lastCleared?.id == last.id { model.lastCleared = nil }
            }
        }
    }

    private var permissionNotice: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.calendarAuthorized ? "Alarms are off" : "Pop In can't see your calendar")
                .font(Brand.display(noticeTitleSize))
                .tracking(-0.6)
                .foregroundStyle(Brand.ink)
            Text(model.calendarAuthorized
                 ? "Turn on Alarms for Pop In in Settings so it can ring before your meetings."
                 : "Allow Full Access to Calendars for Pop In in Settings. It only reads, and nothing leaves this iPhone.")
                .font(.callout)
                .foregroundStyle(Brand.secondary)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }
}
