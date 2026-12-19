import SwiftUI

/// Flat bento tile. `.hero` is the one solid brand-blue tile (two rows, larger illustration);
/// `.regular` tiles are neutral cards with the illustration in the mode's color.
struct ModeTile: View {
    enum Style { case regular, hero }

    let mode: AppMode
    var style: Style = .regular
    /// Space the mode can free, from its last scan — a quiet pill above the title.
    var savings: Int64? = nil
    /// Free swipes left today — the hero tile of «Свайп фото».
    var swipeBalance: SwipeBalance? = nil
    /// Steps back while something else on Home has the spotlight: the hero keeps
    /// its size and layout, but on a neutral card instead of the solid color.
    var isMuted = false
    let action: () -> Void

    private var isHero: Bool { style == .hero }
    /// The hero in its solid color.
    private var isSolid: Bool { isHero && !isMuted }

    /// Pills: a solid surface chip on the blue hero, a muted chip inside a neutral card.
    private var pillFill: Color {
        isSolid ? DS.Palette.surface : DS.Palette.surfaceMuted
    }

    struct SwipeBalance: Equatable {
        let remaining: Int
        let streak: Int
    }

    var body: some View {
        Button(action: action) {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    illustration(in: geo.size)

                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        if let swipeBalance {
                            balancePill(swipeBalance)
                                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .bottomLeading)))
                        }
                        if let savings {
                            savingsPill(savings)
                                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottomLeading)))
                        }
                        Text(mode.title)
                            .dsFont(style == .hero ? DS.Typography.title : DS.Typography.cardTitle)
                            .foregroundStyle(isSolid ? mode.swatch.onFill : DS.Palette.textPrimary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(DS.Spacing.m)
                    .animation(DS.Motion.standard, value: savings)
                    .animation(.spring(response: 0.5, dampingFraction: 0.7), value: swipeBalance)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .modifier(TileGround(isSolid: isSolid, swatch: mode.swatch))
            .animation(DS.Motion.standard, value: isMuted)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mode.title)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(mode.accessibilityHint)
        .accessibilityAddTraits(.isButton)
    }

    private var accessibilityValue: String {
        if let swipeBalance {
            return swipeBalance.remaining > 0
                ? "Осталось \(swipeBalance.remaining) \(DS.Format.plural(swipeBalance.remaining, "свайп", "свайпа", "свайпов"))"
                : "Новые свайпы завтра"
        }
        return savings.map { "Можно освободить \(DS.Format.bytes($0))" } ?? ""
    }

    /// "150 свайпов  🔥 2" — what's left today, and the streak.
    private func balancePill(_ balance: SwipeBalance) -> some View {
        // The word gives way first when the streak needs the room.
        ViewThatFits(in: .horizontal) {
            balancePill(balance, showsNoun: true)
            balancePill(balance, showsNoun: false)
        }
    }

    private func balancePill(_ balance: SwipeBalance, showsNoun: Bool) -> some View {
        HStack(spacing: 5) {
            if balance.remaining > 0 {
                Text("\(balance.remaining)")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(balance.remaining)))
                if showsNoun {
                    Text(DS.Format.plural(balance.remaining, "свайп", "свайпа", "свайпов"))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            } else {
                Text("Новые завтра")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            if balance.streak > 0, balance.remaining > 0 {
                Capsule().fill(DS.Palette.stroke).frame(width: 1, height: 12)
                Image(systemName: "flame.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(DS.Palette.Tint.sun)
                Text("\(balance.streak)")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(DS.Palette.textPrimary)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, DS.Spacing.xs + 2)
        .padding(.vertical, 5)
        .background(Capsule().fill(pillFill))
    }

    /// "🪶 1,4 ГБ можно освободить" — the figure carries it, the words stay soft.
    private func savingsPill(_ bytes: Int64) -> some View {
        HStack(spacing: 5) {
            DSGlyphView(glyph: .feather, size: 13, weight: 0.11, color: mode.tint)
            Text(DS.Format.bytes(bytes))
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text("можно освободить")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .foregroundStyle(DS.Palette.textPrimary)
        .lineLimit(1)
        .padding(.horizontal, DS.Spacing.xs + 2)
        .padding(.vertical, 5)
        .background(Capsule().fill(pillFill))
    }

    @ViewBuilder
    private func illustration(in size: CGSize) -> some View {
        switch style {
        case .hero:
            let side = min(size.width * 0.95, size.height * 0.62)
            ModeIllustration(mode: mode, size: side, ground: isMuted ? .surface : .fill)
                .position(x: size.width / 2, y: size.height * 0.4)
        case .regular:
            let side = min(size.width * 0.62, size.height * 0.72)
            ModeIllustration(mode: mode, size: side, ground: .surface)
                .position(x: size.width - side / 2 - DS.Spacing.xs, y: side / 2 + DS.Spacing.xs)
        }
    }
}

/// Hero: the solid swatch tile. Regular (or a muted hero): a neutral card with a hairline.
private struct TileGround: ViewModifier {
    let isSolid: Bool
    let swatch: DS.Swatch

    func body(content: Content) -> some View {
        if isSolid {
            content.dsTile(swatch)
        } else {
            content
                .dsSurface(radius: DS.Radius.xl)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
        }
    }
}
