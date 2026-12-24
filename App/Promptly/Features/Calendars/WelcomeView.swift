import SwiftUI

/// First run: hello and the calendar reason on one screen (story 8.14), then the alarm reason (which also shows how
/// the alarm looks locked and unlocked, so nobody expects a takeover mid-app) with the quiet notifications, each before
/// iOS asks, then the calendar choices, then what will happen for the next meeting (or a demo pop when nothing is
/// coming up). If something was refused, the last screen says so and opens Settings.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var step: Step = .hello
    @State private var asking = false
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 34
    @ScaledMetric(relativeTo: .body) private var bodySize: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Step { case hello, alarms, choose, covered }

    var body: some View {
        switch step {
        case .choose:
            // Story 8.9: the calendar choices keep first run's 640 pt column on a wide iPad.
            CalendarsView(onDone: { step = .covered })
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .background(Brand.canvas.ignoresSafeArea())
                .followingAppearance()
        default:
            ZStack {
                Brand.canvas.ignoresSafeArea()
                // The words scroll if they're large (big text sizes); the button always stays on screen.
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Wordmark().padding(.top, 8)
                        VStack(alignment: .leading, spacing: 12) {
                            Text(title)
                                .font(Brand.display(titleSize))
                                .tracking(-0.4)
                                .foregroundStyle(Brand.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(message)
                                .font(.system(size: bodySize))
                                .foregroundStyle(Brand.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if step == .hello {
                                Text("Read-only · Stays on this iPhone")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(Brand.secondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(Brand.quietFill))
                            }
                            if step == .alarms { AlarmLooksPreview().padding(.top, 6) }
                        }
                        .glassCard()
                        .padding(.top, 12)
                        // Practice pop on the first screen; Step 2 hides the bubble so the alarm sketches stay the hero.
                        if step != .alarms {
                            Button {
                                PopHaptics.pop()
                                PopSound.play()
                            } label: {
                                GumBall()
                                    .frame(width: ballSide, height: ballSide)
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .accessibilityLabel("Try it — pop the bubble")
                            .animation(reduceMotion ? nil : .timingCurve(0.2, 0.7, 0.3, 1, duration: 0.9), value: step)
                            if step == .hello {
                                Text("Try it — pop the bubble")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Brand.accentText)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    // Story 8.9: on a wide iPad the column is at most 640 pt, centred.
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 10) {
                        Button(asking ? "One moment…" : buttonTitle) { advance() }
                            .buttonStyle(PrimaryButtonStyle(height: 56))
                            .disabled(asking)
                        if step == .covered && summary.needsPermission {
                            // iOS asks once; after a refusal only Settings can turn it on.
                            let canAsk = model.calendarAuthorized && model.alarmsAuthorized && model.notifications == .notAsked
                            Button(canAsk ? "Allow notifications" : "Open Settings") {
                                if canAsk {
                                    Task { await model.requestNotificationAccess() }
                                } else if let url = URL(string: UIApplication.openSettingsURLString) {
                                    openURL(url)
                                }
                            }
                            .buttonStyle(SecondaryButtonStyle(height: 48, fill: true))
                        } else if step == .covered && model.upcoming(at: .now).isEmpty {
                            Button("Try a pop") {
                                model.finishOnboarding()
                                model.startDemo()
                            }
                            .buttonStyle(SecondaryButtonStyle(height: 48, fill: true))
                        }
                    }
                    .padding(14)
                    .glassEffect(.regular, in: .rect(cornerRadius: 28))
                    .padding(.horizontal, 24)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 16)
                    .padding(.top, 8)
                    // 8.18 (GR-9): a solid backing to the bottom edge, so large words don't show behind the button.
                    .background(Brand.canvas.ignoresSafeArea(edges: .bottom))
                }
            }
        }
    }

    /// The bubble grows a little with each step, as it inflates before a meeting.
    private var ballSide: CGFloat {
        switch step {
        case .hello: 120
        case .alarms: 150
        default: 180
        }
    }

    private var title: String {
        switch step {
        case .hello: "Never miss the start of a meeting"
        case .alarms: "Let Pop In ring through Silent"
        default: summary.title
        }
    }

    private var message: String {
        switch step {
        case .hello:
            return "A real alarm before every call—even in Silent and Focus. Pop the bubble to jump right in."
        case .alarms:
            return "Meetings with a video link ring like an alarm, even in Silent and Focus. Other events get a quiet notification, so your iPhone will ask about both. Here is how the alarm looks:"
        default:
            return summary.message
        }
    }

    /// What will really happen, from the permissions given and the next event.
    private var summary: SetupSummary {
        SetupSummary.make(calendar: model.calendarAuthorized, alarms: model.alarmsAuthorized, notifications: model.notifications,
                          next: model.upcoming(at: .now).first.map {
                              SetupSummary.Next(title: $0.title, time: Countdown.time($0.start), rings: model.ringsFully($0))
                          },
                          leadMinutes: model.leadMinutes)
    }

    private var buttonTitle: String {
        switch step {
        case .hello: "Allow calendar access"
        case .alarms: "Allow alarms"
        default: "Done"
        }
    }

    private func advance() {
        switch step {
        case .hello:
            asking = true
            Task {
                await model.requestCalendarAccess()
                asking = false
                step = .alarms
            }
        case .alarms:
            asking = true
            Task {
                await model.requestAlarmAccess()
                asking = false
                // Without the calendar there is nothing to choose.
                step = model.calendarAuthorized ? .choose : .covered
            }
        case .choose:
            step = .covered
        case .covered:
            model.finishOnboarding()
        }
    }
}

/// Sketches of Apple's alarm in its two looks: full screen when locked, a banner when the phone is in use.
/// AlarmKit decides this, not Pop In, so showing both up front keeps the first unlocked alarm from feeling broken.
struct AlarmLooksPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            look("Phone locked", "Full screen. Tap Join to join the call.") { LockedAlarmPreview() }
            look("Using your phone", "A banner at the top. Tap it for the bubble.") { UnlockedBannerPreview() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("When your phone is locked, the alarm fills the screen with Join and Dismiss. When you're using your phone, it shows as a banner at the top; tap it for the bubble.")
    }

    private func look<Content: View>(_ label: String, _ caption: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Brand.ink)
            content()
            Text(caption).font(.footnote).foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A sketch of the AlarmKit banner over another app: a dark pill at the top with the meeting and two round buttons.
struct UnlockedBannerPreview: View {
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                GumBall().frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Design review").font(.caption.weight(.semibold)).foregroundStyle(.white)
                    Text("Pop In").font(.caption2).foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength: 4)
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(Circle().fill(.white.opacity(0.2)))
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(Circle().fill(Brand.coralDark))
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Capsule().fill(Color(white: 0.12)))
            // Faint lines stand in for whatever app is open underneath.
            VStack(alignment: .leading, spacing: 7) {
                ForEach([0.9, 0.7, 0.8], id: \.self) { w in
                    GeometryReader { g in
                        Capsule().fill(Color.black.opacity(0.07)).frame(width: g.size.width * w, height: 8)
                    }
                    .frame(height: 8)
                }
            }
            .padding(.horizontal, 8)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color.black.opacity(0.04)))
    }
}

/// A sketch of Apple's alarm as it appears on the Lock Screen, so the first real one isn't a surprise.
struct LockedAlarmPreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                GumBall().frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Design review · in 1 min").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Text("Pop In").font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }
            HStack(spacing: 10) {
                Text("Join Zoom")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Capsule().fill(Brand.coralDark))
                Text("Dismiss")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(Capsule().fill(.white.opacity(0.2)))
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22).fill(Color(white: 0.12)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example: the locked alarm shows the meeting, a Join button and a Dismiss button.")
    }
}
