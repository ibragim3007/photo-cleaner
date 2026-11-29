import SwiftUI

/// Glossy bento tile. `.hero` spans two rows and centers a larger illustration.
struct ModeTile: View {
    enum Style { case regular, hero }

    let mode: AppMode
    var style: Style = .regular
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    illustration(in: geo.size)

                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        if style == .hero {
                            swipeHint
                        }
                        Text(mode.title)
                            .dsFont(style == .hero ? DS.Typography.title : DS.Typography.cardTitle)
                            .foregroundStyle(DS.Palette.textOnColor)
                            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(DS.Spacing.m)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .dsGlossy(mode.swatch)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mode.title)
        .accessibilityHint(mode.accessibilityHint)
        .accessibilityAddTraits(.isButton)
    }

    /// "← ✕   ♥ →" — shows the swipe directions without words.
    private var swipeHint: some View {
        HStack(spacing: DS.Spacing.xs) {
            hintPill(symbols: ["arrow.left", "xmark"])
            hintPill(symbols: ["heart.fill", "arrow.right"])
        }
    }

    private func hintPill(symbols: [String]) -> some View {
        HStack(spacing: DS.Spacing.xxs) {
            ForEach(symbols, id: \.self) { Image(systemName: $0) }
        }
        .font(.system(size: 11, weight: .heavy, design: .rounded))
        .foregroundStyle(.white)
        .padding(.horizontal, DS.Spacing.xs)
        .padding(.vertical, 5)
        .background(Capsule().fill(.white.opacity(0.2)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1))
    }

    @ViewBuilder
    private func illustration(in size: CGSize) -> some View {
        switch style {
        case .hero:
            let side = min(size.width * 0.95, size.height * 0.62)
            ModeIllustration(mode: mode, size: side, showsSparkles: true)
                .position(x: size.width / 2, y: size.height * 0.4)
        case .regular:
            let side = min(size.width * 0.62, size.height * 0.72)
            ModeIllustration(mode: mode, size: side)
                .position(x: size.width - side / 2 - DS.Spacing.xs, y: side / 2 + DS.Spacing.xs)
        }
    }
}
