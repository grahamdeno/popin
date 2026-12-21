import SwiftUI

/// The Pop In Pro sheet: what it adds, one price, buy or restore. No timers, no tricks.
struct ProView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 32

    private let features: [(String, String)] = [
        ("sparkles", "Unicorn and Fortune: rainbow confetti, black glass and a meeting fortune"),
        ("circle.hexagongrid", "Every theme and its own pop sound, plus new themes through the year"),
        ("bell.and.waves.left.and.right", "More alarm sounds, including Tick-tock and Groove"),
        ("calendar.badge.clock", "Per calendar: always ring, link or not, or keep it quiet"),
        ("clock", "Ring up to 10 minutes early"),
        ("ipad.landscape", "Desk mode: keep the screen on while Pop In is open"),
    ]

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let store = model.store
        NavigationStack {
            ZStack {
                Brand.canvas.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 20) {
                        trio
                        VStack(spacing: 8) {
                            Text(store.isPro ? "You have Pop In Pro" : "Pop In Pro")
                                .font(Brand.display(titleSize))
                                .tracking(-0.4)
                                .foregroundStyle(Brand.ink)
                            Text(store.betaAccess && !store.purchased
                                 ? "Unlocked for TestFlight testing. In the App Store version this is a one-time\(store.hasPrice ? " " + store.price : "") purchase."
                                 : store.isPro ? "Thanks for supporting Pop In. Everything below is unlocked, and new themes arrive on their own. There's a tip jar at the bottom of Settings if you ever want to give more."
                                               : "Pay once, yours forever. Core alarms, the bubble, and widgets are always free.")
                                .font(.callout)
                                .foregroundStyle(Brand.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .multilineTextAlignment(.center)
                        featureList
                        if store.isPro, let message = store.message {
                            Text(message).font(.subheadline).foregroundStyle(Brand.ink)
                        }
                        if typeSize.isAccessibilitySize, !store.isPro {
                            buyBar(store)
                                .padding(.top, 8)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Pop In Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Brand.ink)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Brand.card))
                    }
                    .accessibilityLabel("Close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !store.isPro && !typeSize.isAccessibilitySize { buyBar(store) }
            }
        }
        .task { await store.load() }
        .onChange(of: store.isPro) { _, isPro in if isPro { Feedback.unlocked() } }
        .onChange(of: store.ownedPacks) { old, new in if new.count > old.count { Feedback.unlocked() } }
        .followingAppearance()
    }

    private var trio: some View {
        HStack(spacing: -18) {
            ForEach([GumPalette.bubblegum, .unicorn, .fortune], id: \.self) { palette in
                SwatchBall(palette: palette).frame(width: 64, height: 64)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var featureList: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(features, id: \.1) { item in featureRow(icon: item.0, words: item.1) }
            }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 2),
                      alignment: .leading, spacing: 16) {
                ForEach(features, id: \.1) { item in feature(icon: item.0, words: item.1) }
            }
        }
    }

    private func feature(icon: String, words: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.accentText)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Brand.coralLight.opacity(0.45)))
                .accessibilityHidden(true)
            Text(words)
                .font(.subheadline)
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func featureRow(icon: String, words: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.accentText)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Brand.coralLight.opacity(0.45)))
                .accessibilityHidden(true)
            Text(words)
                .font(.body)
                .foregroundStyle(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Live StoreKit price, Unlock Pro and Restore purchase. Opaque so it never collides with the list.
    private func buyBar(_ store: ProStore) -> some View {
        VStack(spacing: 10) {
            if let message = store.message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Brand.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Never a lone dash: say the price is loading. Unlock stays tappable; buy() loads the product itself.
            Text(store.hasPrice ? store.price : "Loading price…")
                .font(store.hasPrice ? Brand.display(28) : Brand.display(20))
                .foregroundStyle(store.hasPrice ? Brand.ink : Brand.secondary)
                .accessibilityLabel(store.hasPrice ? "\(store.price), one time" : "Price loading")
            Text("One time. No subscription.")
                .font(.subheadline)
                .foregroundStyle(Brand.secondary)
            Button(store.purchasing ? "One moment…" : store.betaAccess ? "Test the purchase (free in TestFlight)" : "Unlock Pro") {
                Task { await store.buy() }
            }
            .buttonStyle(PrimaryButtonStyle(height: 56))
            .disabled(store.purchasing)
            Button { Task { await store.restore() } } label: {
                Text("Restore purchase")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.accentText)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background(Brand.card)
        .overlay(alignment: .top) { Divider().overlay(Brand.hairline) }
    }
}
