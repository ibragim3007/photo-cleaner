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

/// Full-width glossy capsule with the brand gradient. One per screen.
struct DSPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dsFont(DS.Typography.button)
            .foregroundStyle(DS.Palette.onAccent)
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
            .padding(.horizontal, DS.Spacing.l)
            .background {
                Capsule()
                    .fill(DS.Swatch.ocean.gradient)
                    .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .shadow(color: DS.Swatch.ocean.glow.opacity(0.35), radius: 14, y: 8)
            }
            .opacity(isEnabled ? 1 : 0.35)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(DS.Motion.press, value: configuration.isPressed)
    }
}

// MARK: - Secondary

/// Full-width capsule, muted fill.
struct DSSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dsFont(DS.Typography.button)
            .foregroundStyle(DS.Palette.textPrimary)
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
            .padding(.horizontal, DS.Spacing.l)
            .background(Capsule().fill(DS.Palette.surfaceMuted))
            .opacity(isEnabled ? 1 : 0.35)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(DS.Motion.press, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == DSPressableButtonStyle {
    static var dsPressable: DSPressableButtonStyle { .init() }
}

extension ButtonStyle where Self == DSPrimaryButtonStyle {
    static var dsPrimary: DSPrimaryButtonStyle { .init() }
}

extension ButtonStyle where Self == DSSecondaryButtonStyle {
    static var dsSecondary: DSSecondaryButtonStyle { .init() }
}
