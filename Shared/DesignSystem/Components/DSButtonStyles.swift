import SwiftUI

// MARK: - Pressable (cards, tiles)

/// Subtle scale-down on press. Use for tappable cards and tiles.
struct DSPressableButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(DS.Motion.press, value: configuration.isPressed)
    }
}

// MARK: - Primary

/// Full-width solid capsule in the brand blue. One per screen.
/// `.dsDestructive` (red) for irreversible actions. Flat: no gradient, rim or glow.
struct DSPrimaryButtonStyle: ButtonStyle {
    var swatch: DS.Swatch = .ocean
    @Environment(\.isEnabled) private var isEnabled

    init(swatch: DS.Swatch = .ocean) {
        self.swatch = swatch
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dsFont(DS.Typography.button)
            .foregroundStyle(swatch.onFill)
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
            .padding(.horizontal, DS.Spacing.l)
            .background(Capsule().fill(swatch.fill))
            .contentShape(Capsule())
            .animation(DS.Motion.standard, value: swatch)
            .opacity(isEnabled ? (configuration.isPressed ? DS.Opacity.pressed : 1) : DS.Opacity.disabled)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(DS.Motion.press, value: configuration.isPressed)
    }
}

// MARK: - Secondary

/// Full-width capsule, muted fill. `filled: false` drops the fill — a quiet «Отмена»
/// under a primary button; the whole width still takes the tap.
struct DSSecondaryButtonStyle: ButtonStyle {
    var filled = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dsFont(DS.Typography.button)
            .foregroundStyle(DS.Palette.textPrimary)
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
            .padding(.horizontal, DS.Spacing.l)
            .background(Capsule().fill(filled ? DS.Palette.surfaceMuted : .clear))
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? (filled ? DS.Opacity.pressed : 0.6) : 1) : DS.Opacity.disabled)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(DS.Motion.press, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == DSPressableButtonStyle {
    static var dsPressable: DSPressableButtonStyle { .init() }
}

extension ButtonStyle where Self == DSPrimaryButtonStyle {
    static var dsPrimary: DSPrimaryButtonStyle { .init() }
    static var dsDestructive: DSPrimaryButtonStyle { .init(swatch: .delete) }
    static var dsDestructiveSolid: DSPrimaryButtonStyle { .init(swatch: .delete) }
}

extension ButtonStyle where Self == DSSecondaryButtonStyle {
    static var dsSecondary: DSSecondaryButtonStyle { .init() }
    static var dsPlain: DSSecondaryButtonStyle { .init(filled: false) }
}
