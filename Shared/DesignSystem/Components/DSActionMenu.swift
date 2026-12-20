import SwiftUI

// MARK: - Dismiss

extension EnvironmentValues {
    /// Closes the open action menu. Menu rows call it before their own action runs.
    @Entry var dsMenuDismiss: @MainActor () -> Void = {}
}

// MARK: - Toolbar button

/// The «…» toolbar button: three hand-drawn dots that turn upright while the menu is open.
struct DSMoreButton: View {
    let isOpen: Bool
    /// Shows a spinner in place of the dots (an action from the menu is still running).
    var isBusy = false
    let action: () -> Void

    var body: some View {
        Button {
            DSHaptics.shared.play(.tap)
            action()
        } label: {
            ZStack {
                if isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    DSGlyphView(glyph: .more, size: 20, weight: 0.13, color: DS.Palette.textPrimary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
            }
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
            .animation(DS.Motion.press, value: isOpen)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
        .accessibilityLabel("More")
        .accessibilityValue(isOpen ? "Expanded" : "")
    }
}

// MARK: - Panel

/// Drop-down list of actions, the small twin of the period panel:
/// surface fill, a stronger edge and no shadow. Rows are `DSMenuLabel` buttons.
struct DSActionMenuPanel<Content: View>: View {
    var width: CGFloat = 264
    @ViewBuilder let content: Content

    private let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)

    var body: some View {
        VStack(spacing: 2) { content }
            .padding(DS.Spacing.xs)
            .frame(width: width)
            .background(shape.fill(DS.Palette.surface))
            .clipShape(shape)
            .overlay { shape.strokeBorder(DS.Palette.stroke, lineWidth: 1) }
            .buttonStyle(DSMenuRowButtonStyle())
    }
}

/// A row's look: the glyph on its swatch's soft ground, then the title.
/// The title takes its color from the row (red for a destructive one).
struct DSMenuLabel: View {
    let title: String
    let glyph: DSGlyph
    var swatch: DS.Swatch = .ocean

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            DSGlyphView(glyph: glyph, size: 18, weight: 0.1, color: swatch.ink)
                .frame(width: 34, height: 34)
                .background {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(swatch.soft)
                }
            Text(title)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
    }
}

/// Thin rule between groups of rows.
struct DSMenuDivider: View {
    var body: some View {
        Rectangle()
            .fill(DS.Palette.hairline)
            .frame(height: DS.Line.hairline)
            .padding(.horizontal, DS.Spacing.xs)
            .padding(.vertical, DS.Spacing.xxs)
            .accessibilityHidden(true)
    }
}

/// Full-width row with a soft pressed ground. Closes the menu, then runs the action.
/// A primitive style, so it covers `ShareLink` rows as well as plain buttons.
struct DSMenuRowButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: Configuration
        @Environment(\.dsMenuDismiss) private var dismiss

        var body: some View {
            Button(role: configuration.role) {
                dismiss()
                configuration.trigger()
            } label: {
                configuration.label
            }
            .buttonStyle(Press(isDestructive: configuration.role == .destructive))
        }
    }

    private struct Press: ButtonStyle {
        let isDestructive: Bool
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
            configuration.label
                .foregroundStyle(isDestructive ? DS.Palette.Tint.delete : DS.Palette.textPrimary)
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(shape.fill(configuration.isPressed ? DS.Palette.surfacePressed : .clear))
                .contentShape(shape)
                .opacity(isEnabled ? 1 : DS.Opacity.disabled)
                .animation(DS.Motion.press, value: configuration.isPressed)
        }
    }
}

#Preview {
    VStack(alignment: .trailing, spacing: DS.Spacing.m) {
        DSMoreButton(isOpen: true) {}
        DSActionMenuPanel {
            Button {} label: { DSMenuLabel(title: String(localized: "Hide in Vault"), glyph: .lock, swatch: .vault) }
            Button {} label: { DSMenuLabel(title: String(localized: "Share"), glyph: .share) }
            Button {} label: { DSMenuLabel(title: "Compress 3 photos", glyph: .squeeze, swatch: .grape) }
            DSMenuDivider()
            Button(role: .destructive) {} label: { DSMenuLabel(title: String(localized: "Start over"), glyph: .restart, swatch: .delete) }
        }
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(DS.Palette.surfaceMuted)
}
