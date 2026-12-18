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

/// Full-width glossy gradient capsule. One per screen.
/// Always the brand gradient (the app icon's blue); `.dsDestructive` (red) for irreversible actions.
struct DSPrimaryButtonStyle: ButtonStyle {
    var swatch: DS.Swatch = .ocean
    /// A light sweep runs across the button now and then — for hero calls to action.
    var shines = false
    /// One flat color instead of the gradient — for quiet confirm sheets.
    var solid = false
    @Environment(\.isEnabled) private var isEnabled

    private var fill: AnyShapeStyle {
        solid ? AnyShapeStyle(swatch.colors[swatch.colors.count / 2]) : AnyShapeStyle(swatch.gradient)
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .dsFont(DS.Typography.button)
            .foregroundStyle(swatch.onFill)
            .frame(maxWidth: .infinity, minHeight: DS.Size.buttonHeight)
            .padding(.horizontal, DS.Spacing.l)
            .background {
                Capsule()
                    .fill(fill)
                    .overlay {
                        if shines && isEnabled {
                            DSShine().clipShape(Capsule())
                        }
                    }
                    .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                    .shadow(color: swatch.glow.opacity(0.35), radius: 14, y: 8)
                    .animation(DS.Motion.standard, value: swatch)
            }
            .opacity(isEnabled ? 1 : 0.35)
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
            .opacity(isEnabled ? (configuration.isPressed && !filled ? 0.6 : 1) : 0.35)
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
    static var dsDestructiveSolid: DSPrimaryButtonStyle { .init(swatch: .delete, solid: true) }
}

extension ButtonStyle where Self == DSSecondaryButtonStyle {
    static var dsSecondary: DSSecondaryButtonStyle { .init() }
    static var dsPlain: DSSecondaryButtonStyle { .init(filled: false) }
}
