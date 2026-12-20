import SwiftUI

/// Compact tiles size to their labels. The dark bento uses fixed regular and hero tiles.
struct ModeTile: View {
    enum Style { case regular, hero, compact }

    let mode: AppMode
    var style: Style = .regular
    /// Scan results or availability for this mode.
    var figure: Figure? = nil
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

    /// From «still measuring» to «found 312 photos».
    enum Figure: Equatable {
        /// The numbers aren't in yet: a skeleton pill.
        case loading
        /// The mode's first scan is running.
        case searching
        /// «312 фото · 1,1 ГБ».
        case found(count: String, bytes: Int64)
        /// Scanned, nothing there: «Мусора нет».
        case clean(String)
        /// Never scanned: an invitation, not a blank.
        case unchecked
        case unlimited
    }

    struct SwipeBalance: Equatable {
        let remaining: Int
        let streak: Int
    }

    var body: some View {
        Button(action: action) {
            if style == .compact {
                compactTile
            } else {
                bentoTile
            }
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mode.title)
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(mode.accessibilityHint)
        .accessibilityAddTraits(.isButton)
    }

    private var compactTile: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        return VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            ModeIllustration(mode: mode, size: DS.Size.iconBadgeLarge - DS.Spacing.xs, ground: .muted)
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(mode.title)
                    .dsFont(DS.Typography.button)
                    .foregroundStyle(DS.Palette.textPrimary)
                compactDetail
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .contentTransition(.numericText())
            }
            .minimumScaleFactor(0.9)
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(shape.fill(DS.Palette.surfaceMuted))
        .contentShape(shape)
    }

    @ViewBuilder
    private var compactDetail: some View {
        if let swipeBalance {
            HStack(spacing: DS.Spacing.xxs) {
                if swipeBalance.remaining > 0 {
                    Text("\(swipeBalance.remaining) \(DS.Format.plural(swipeBalance.remaining, "свайп", "свайпа", "свайпов"))")
                    if swipeBalance.streak > 0 {
                        Image(systemName: "flame.fill")
                        Text("\(swipeBalance.streak)")
                    }
                } else {
                    Text("Новые завтра")
                }
            }
        } else {
            switch figure {
            case .found(let count, let bytes):
                Text("\(count) · \(DS.Format.bytes(bytes))")
            case .searching:
                HStack {
                    SearchingDots(color: mode.tint)
                    Text("Ищем…")
                }
            case .loading:
                Text("000 фото · 0,0 ГБ").redacted(reason: .placeholder)
            case .clean(let text):
                Text(text)
            case .unlimited:
                Text("Без лимита")
            case .unchecked:
                Text("Проверить")
            case nil:
                EmptyView()
            }
        }
    }

    private var bentoTile: some View {
        GeometryReader { geo in
            if isHero {
                ZStack(alignment: .bottomLeading) {
                    heroIllustration(in: geo.size)
                    labels
                        .padding(DS.Spacing.m)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            } else {
                // The picture gets only the room above the chip and the title, so they never overlap.
                VStack(alignment: .leading, spacing: 0) {
                    GeometryReader { slot in
                        let side = min(geo.size.width * 0.62, geo.size.height * 0.72, slot.size.height)
                        ModeIllustration(mode: mode, size: side, ground: .surface)
                            .frame(width: side, height: side)
                            .frame(width: slot.size.width, height: slot.size.height, alignment: .topTrailing)
                    }
                    .padding([.top, .trailing], DS.Spacing.xs)

                    labels
                        .padding([.horizontal, .bottom], DS.Spacing.m)
                        .padding(.top, DS.Spacing.xxs)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
            }
        }
        .modifier(TileGround(isSolid: isSolid, swatch: mode.swatch))
        .animation(DS.Motion.standard, value: isMuted)
    }

    private var accessibilityValue: String {
        if let swipeBalance {
            return swipeBalance.remaining > 0
                ? "Осталось \(swipeBalance.remaining) \(DS.Format.plural(swipeBalance.remaining, "свайп", "свайпа", "свайпов"))"
                : "Новые свайпы завтра"
        }
        switch figure {
        case .found(let count, let bytes): return "\(count), \(DS.Format.bytes(bytes))"
        case .searching: return "Ищем"
        case .clean(let text): return text
        case .unlimited: return "Без лимита"
        case .unchecked: return "Ещё не проверяли"
        case .loading, nil: return ""
        }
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

    /// "312 фото · 1,1 ГБ" — the count carries it, the size stays soft.
    @ViewBuilder
    private func figurePill(_ figure: Figure) -> some View {
        switch figure {
        case .loading:
            pill {
                Text("000 фото · 0,0 ГБ")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .redacted(reason: .placeholder)
            }
            .modifier(SkeletonPulse())
        case .searching:
            pill {
                SearchingDots(color: mode.tint)
                Text("Ищем…")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        case .found(let count, let bytes):
            pill {
                Text(count)
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .contentTransition(.numericText())
                Text("· \(DS.Format.bytes(bytes))")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .contentTransition(.numericText())
            }
        case .clean(let text):
            pill {
                DSGlyphView(glyph: .sparkle, size: 13, weight: 0.11, color: DS.Palette.Tint.keep)
                Text(text)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        case .unlimited:
            pill { Text("Без лимита").dsFont(DS.Typography.caption) }
        case .unchecked:
            pill {
                Text("Проверить")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(mode.tint)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(mode.tint)
            }
        }
    }

    private func pill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 5, content: content)
            .foregroundStyle(DS.Palette.textPrimary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, DS.Spacing.xs + 2)
            .padding(.vertical, 5)
            .background(Capsule().fill(pillFill))
    }

    /// Pills, then the title — bottom-left on every tile.
    private var labels: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            if let swipeBalance {
                balancePill(swipeBalance)
                    .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .bottomLeading)))
            }
            if let figure {
                figurePill(figure)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottomLeading)))
            }
            Text(mode.title)
                .dsFont(style == .hero ? DS.Typography.title : DS.Typography.cardTitle)
                .foregroundStyle(isSolid ? mode.swatch.onFill : DS.Palette.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .animation(DS.Motion.standard, value: figure)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: swipeBalance)
    }

    private func heroIllustration(in size: CGSize) -> some View {
        let side = min(size.width * 0.95, size.height * 0.62)
        return ModeIllustration(mode: mode, size: side, ground: isMuted ? .surface : .fill)
            .position(x: size.width / 2, y: size.height * 0.4)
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

/// Three dots in the mode's color, lighting up in turn — a scan at work.
private struct SearchingDots: View {
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.3)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.3) % 3
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(color)
                        .frame(width: 4.5, height: 4.5)
                        .opacity(index == step ? 1 : 0.3)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: step)
        }
        .accessibilityHidden(true)
    }
}

/// A placeholder that breathes while the numbers load.
private struct SkeletonPulse: ViewModifier {
    @State private var isDim = false

    func body(content: Content) -> some View {
        content
            .opacity(isDim ? 0.45 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { isDim = true }
            }
    }
}
