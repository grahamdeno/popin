import SwiftUI

/// Settings › Theme: new dated themes first, then the twelve editions, then "All themes" for the rest. Tapping a tile picks it and plays that theme's pop, and Settings stays
/// open so other pops can be tried; the pick lands when Settings closes or on "See it on Home". Pro themes open
/// Pop In Pro for free users. "Surprise me" picks a different theme each day.
struct ThemeGalleryPage: View {
    @Environment(\.dynamicTypeSize) private var galleryTypeSize
    @Environment(AppModel.self) private var model
    @State private var bounced: GumPalette?
    @State private var offer: GumPalette?
    /// "All themes" opens in place, so the try-it dialog and the pick bar keep working.
    @State private var showAll = false

    var body: some View {
        SettingsPage {
            if GumPalette.previewUpcoming {
                Text("Testing: showing upcoming themes too. Press and hold Pop In Pro to hide them, or relaunch.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.accentText)
                    .padding(.horizontal, 18)
            }
            iconGroup
            SettingsGroup(nil) {
                SettingsToggle("Surprise me", detail: "Fresh theme each morning",
                               pro: !model.store.isPro && model.store.ownedPacks.isEmpty,
                               isOn: Binding(get: { model.surprise }, set: { on in
                                   if on && !model.store.isPro && model.store.ownedPacks.isEmpty { model.showPro = true } else { model.surprise = on }
                               }))
            }
            let fresh = GumPalette.newThisSeason(at: .now)
            if !fresh.isEmpty {
                editionGroup("New this season", themes: fresh)
            }
            editionGroup("Classic · Free", themes: GumPalette.classicEditions.filter { GumPalette.seasonsReady || !$0.isHeld })
            editionGroup("Pro editions", themes: proThemes)
            if let extra = currentOutsideGallery, !fresh.contains(extra) {
                editionGroup("Your theme", themes: [extra])
            }
            allThemesToggle
            if showAll {
                ForEach(ThemeGroup.allCases, id: \.self) { group in
                    let themes = GumPalette.allThemesOffered.filter { $0.group == group }
                    if !themes.isEmpty { editionGroup(group.title, themes: themes) }
                }
            }
        }
        .confirmationDialog(offer.map { "Try \($0.label)" } ?? "", isPresented: Binding(get: { offer != nil }, set: { if !$0 { offer = nil } }),
                            titleVisibility: .visible, presenting: offer) { palette in
            Button("Try it for today") { model.tryTheme(palette, apply: false); PopSound.play(file: palette.popFile) }
            Button("Get Pop In Pro") { model.showPro = true }
        } message: { _ in
            Text("Use it for the rest of today, free. Each theme can be tried once. Pro keeps every theme, now and later.")
        }
        .navigationTitle("Theme")
        .safeAreaInset(edge: .bottom) {
            if let message = model.store.message {
                Text(message).font(.footnote).foregroundStyle(Brand.ink).padding(12)
                    .glassEffect(.regular, in: .capsule).padding(.bottom, 8)
            } else if let picked = model.pendingTheme {
                HStack(spacing: 12) {
                    Text("\(picked.label) picked. Tap others to hear them.")
                        .font(.footnote).foregroundStyle(Brand.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("See it on Home") {
                        model.applyPendingTheme()
                        model.closeSettings = true
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.onInk)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Capsule().fill(Brand.ink))
                }
                .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .followingAppearance()
    }

    /// Every released theme, grouped, so Pro owners can reach everything they paid for.
    private var allThemesToggle: some View {
        Button {
            withAnimation(.snappy) { showAll.toggle() }
        } label: {
            HStack {
                Text(showAll ? "Hide all themes" : "All themes (\(GumPalette.allThemesOffered.count))")
                    .font(.body)
                    .foregroundStyle(Brand.ink)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.secondary)
                    .rotationEffect(.degrees(showAll ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 20).fill(Brand.card))
        }
        .buttonStyle(.plain)
        .accessibilityValue(showAll ? "Shown" : "Hidden")
        .accessibilityIdentifier("all-themes")
    }

    private var proThemes: [GumPalette] {
        GumPalette.proEditions.filter { GumPalette.seasonsReady || !$0.isHeld }
    }

    /// If the saved theme isn't one of the twelve editions, keep it reachable so nobody is stuck.
    private var currentOutsideGallery: GumPalette? {
        let shown = Set(GumPalette.classicEditions + GumPalette.proEditions)
        let current = model.pendingTheme ?? model.gumColor
        return shown.contains(current) ? nil : current
    }

    private func editionGroup(_ title: String, themes: [GumPalette]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Brand.secondary)
                .padding(.horizontal, 18)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: galleryTypeSize.isAccessibilitySize ? 2 : 3), spacing: 14) {
                ForEach(themes, id: \.self) { tile($0) }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 20).fill(Brand.card))
        }
    }

    /// App icon: stacks at accessibility sizes so "Home Screen" never breaks mid-word.
    private var iconGroup: some View {
        let showing = AppModel.theme(forIcon: model.currentIcon)
        let wanted = AppModel.theme(forIcon: model.wantedIcon)
        let matches = model.currentIcon == model.wantedIcon
        let note: String = model.iconError.map { "iOS didn't change the icon: \($0)" }
            ?? (model.surprise ? "Surprise me keeps the icon as it is, so iOS doesn't ask every morning." : "The icon follows your theme. iOS shows a short notice each time it changes.")
        return SettingsGroup("App icon", note: note) {
            Group {
                if galleryTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Home Screen").font(.body).foregroundStyle(Brand.ink)
                        Text(showing.label).font(.body).foregroundStyle(Brand.secondary)
                    }
                } else {
                    HStack(spacing: 12) {
                        Text("Home Screen").font(.body).foregroundStyle(Brand.ink)
                        Spacer()
                        Text(showing.label).font(.body).foregroundStyle(Brand.secondary)
                    }
                }
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 18)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Home Screen icon, \(showing.label)")
            if !matches && !model.surprise {
                Button("Use the \(wanted.label) icon") { model.setIconNow() }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Brand.accentText)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 18)
            }
        }
        .onAppear { model.currentIcon = UIApplication.shared.alternateIconName }
    }

    private func tile(_ palette: GumPalette) -> some View {
        let selected = model.pendingTheme.map { $0 == palette } ?? (model.gumColor == palette && !model.surprise)
        let locked = !model.canUse(palette)
        return Button {
            if locked {
                if model.canTry(palette) { offer = palette } else { model.showPro = true }
                return
            }
            model.pendingTheme = (palette == model.gumColor && !model.surprise) ? nil : palette
            Feedback.pick()
            PopSound.play(file: palette.popFile)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.45)) { bounced = palette }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { if bounced == palette { bounced = nil } }
            }
        } label: {
            VStack(spacing: 6) {
                SwatchBall(palette: palette)
                    .frame(width: 64, height: 64)
                    .padding(4)
                    .overlay(
                        Circle().stroke(Brand.coral, lineWidth: 2.5).opacity(selected ? 1 : 0)
                    )
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Brand.coralDark)
                                .background(Circle().fill(Brand.card))
                                .accessibilityHidden(true)
                        }
                    }
                    .scaleEffect(bounced == palette ? 1.12 : 1)
                    .padding(.top, 6)
                Text(palette.label)
                    .font(.footnote.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Brand.accentText : Brand.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(Brand.secondary)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(locked ? "\(palette.label), Pro" : palette.label)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityValue(selected ? "Selected" : "")
    }
}

