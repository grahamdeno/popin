import SwiftUI
import UIKit

enum Brand {
    /// Accent colors follow the bubble color (violet for Fortune).
    static var coral: Color { GumColors.accent }
    static var coralLight: Color { GumPalette.current.accentLight }
    static var coralDark: Color { GumPalette.current.accentDark }
    static let ink = Tokens.ink
    /// Readable second lines on the card, in Light and Dark.
    static let secondary = Tokens.secondary
    /// Small words in the theme color: dark enough on the light card, light enough on the dark card.
    static var accentText: Color { GumColors.accentText }
    static let hairline = Tokens.hairline
    static let canvas = Tokens.canvas
    static let card = Tokens.card
    static let grouped = Tokens.grouped
    static let quietFill = Tokens.quietFill
    /// Words on a `Brand.ink` fill. Canvas flips with ink, so this stays dark-on-light in Dark Mode.
    static let onInk = Tokens.canvas

    /// SF Pro Rounded: wordmark, titles, countdowns, pills.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// SF Pro: metadata, timestamps, Settings.
    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    /// New York italic: Fortune only.
    static func fortune(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .serif).italic()
    }

    static func color(hex: String) -> Color {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return .gray }
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                     blue: Double(v & 0xFF) / 255)
    }
}

/// How opaque the plate is. Never below 0.90: ink, secondary and every accent text measure 4.5:1 on it over any
/// bubble color, the darkest theme art included (HomeLayoutTests).
extension Brand {
    static let plateOpacity: Double = 0.92
}

/// An elevated card for any words the bubble can pass behind. Used by every card on Home and by `GlassCard`.
struct Plate: ViewModifier {
    var cornerRadius: CGFloat = 24
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Brand.card.opacity(reduceTransparency ? 1 : Brand.plateOpacity))
                .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.06), radius: 18, y: 8)
                .overlay(alignment: .top) {
                    if scheme == .dark {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                    }
                }
        )
    }
}

/// A card: keeps text readable when the bubble rises behind it.
struct GlassCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 20)
            .plate(cornerRadius: 28)
    }
}

extension View {
    func glassCard() -> some View { modifier(GlassCard()) }
    /// The elevated plate behind words the bubble can pass behind.
    func plate(cornerRadius: CGFloat = 24) -> some View { modifier(Plate(cornerRadius: cornerRadius)) }
}

/// The lowercase wordmark with its coral bubble, raised off the baseline.
struct Wordmark: View {
    @ScaledMetric(relativeTo: .title3) private var size: CGFloat = 22

    var body: some View {
        let capped = min(max(size, 22), 28)
        HStack(alignment: .center, spacing: 3) {
            Text("pop in")
                .font(Brand.display(capped))
                .tracking(-0.4)
                .foregroundStyle(Brand.ink)
            Circle()
                .fill(
                    RadialGradient(colors: [Brand.coralLight, Brand.coral, Brand.coralDark],
                                   center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 6)
                )
                .frame(width: 8, height: 8)
                .offset(y: -3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pop In")
    }
}

/// How a pressed button looks (story 8.6): slightly smaller and dimmer. With Reduce Motion it only dims.
enum PressedLook {
    static func scale(pressed: Bool, reduceMotion: Bool) -> CGFloat { pressed && !reduceMotion ? 0.97 : 1 }
    static func opacity(pressed: Bool) -> Double { pressed ? 0.9 : 1 }
}

/// Applies the pressed look. A view (not the ButtonStyle) reads Reduce Motion, so it always gets the live value.
private struct PressedLookView<Content: View>: View {
    let isPressed: Bool
    let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .scaleEffect(PressedLook.scale(pressed: isPressed, reduceMotion: reduceMotion))
            .opacity(PressedLook.opacity(pressed: isPressed))
            .animation(.snappy(duration: 0.2), value: isPressed)
    }
}

extension View {
    /// The pressed look for button styles (story 8.6).
    func pressedLook(_ isPressed: Bool) -> some View { PressedLookView(isPressed: isPressed, content: self) }
}

/// Taps you can feel (story 8.6). They follow the iPhone's own System Haptics setting; the alarm's buzz is separate.
enum Feedback {
    @MainActor static func undo() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    @MainActor static func pick() { UISelectionFeedbackGenerator().selectionChanged() }
    @MainActor static func unlocked() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}

/// Black (or light, in Dark Mode) pill, the main action.
struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 50
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.callout, design: .rounded).weight(.semibold))
            .foregroundStyle(Brand.onInk)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .frame(minHeight: height)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(Brand.ink))
            .pressedLook(configuration.isPressed)
    }
}

/// Theme-accent pill: Join, Unlock on the late card. Fill is the darkened accent text color so white words pass 4.5:1.
struct AccentButtonStyle: ButtonStyle {
    var height: CGFloat = 50
    func makeBody(configuration: Configuration) -> some View {
        AccentButtonBody(configuration: configuration, height: height)
    }
}

private struct AccentButtonBody: View {
    let configuration: ButtonStyleConfiguration
    var height: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        configuration.label
            .font(.system(.callout, design: .rounded).weight(.semibold))
            .foregroundStyle(scheme == .dark ? Brand.card : Color.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .frame(minHeight: height)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(scheme == .dark ? GumPalette.current.accentOnDark : GumPalette.current.accentText))
            .pressedLook(configuration.isPressed)
    }
}

/// Quiet pill, the second action.
struct SecondaryButtonStyle: ButtonStyle {
    var height: CGFloat = 50
    var fill = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.callout, design: .rounded).weight(.medium))
            .foregroundStyle(Brand.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .padding(.vertical, 8)
            .frame(minHeight: height)
            .frame(maxWidth: fill ? .infinity : nil)
            .background(Capsule().fill(Brand.quietFill))
            .pressedLook(configuration.isPressed)
    }
}

/// Sheets and full-screen covers do not always inherit the root color scheme, so each presented screen applies it.
private struct FollowingAppearance: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.preferredColorScheme(model.appearance.colorScheme)
    }
}

extension View {
    func followingAppearance() -> some View {
        modifier(FollowingAppearance())
    }
}

/// The big countdown: "8 min", or "1h 03m" with tabular numerals.
struct CountdownFace: View {
    let parts: (big: String, unit: String)
    var bigSize: CGFloat
    var unitSize: CGFloat
    var reduceMotion: Bool = false

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            Text(parts.big)
                .font(Brand.display(bigSize, .medium))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText())
                .lineLimit(1)
            if !parts.unit.isEmpty {
                Text(parts.unit)
                    .font(Brand.display(unitSize, .medium))
                    .foregroundStyle(Brand.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .foregroundStyle(Brand.ink)
    }
}
