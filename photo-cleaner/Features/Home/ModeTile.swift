import SwiftUI

/// A cleaning mode with its current scan results or swipe balance.
struct ModeTile: View {
    let mode: AppMode
    /// Scan results or availability for this mode.
    var figure: Figure? = nil
    /// Free swipes left today — «Свайп фото».
    var swipeBalance: SwipeBalance? = nil
    var isHighlighted = false
    let action: () -> Void

    /// From «still measuring» to «found 312 photos».
    enum Figure: Equatable {
        /// Waiting for measurements.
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
        Button(action: action) { tile }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(mode.title)
            .accessibilityValue(accessibilityValue)
            .accessibilityHint(isHighlighted ? "Здесь можно освободить больше всего места. \(mode.accessibilityHint)" : mode.accessibilityHint)
            .accessibilityAddTraits(.isButton)
    }

    private var tile: some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        return VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            ModeIllustration(
                mode: mode, size: DS.Size.iconBadgeLarge - DS.Spacing.xs,
                ground: isHighlighted ? .accent : .muted
            )
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(mode.title)
                    .dsFont(DS.Typography.button)
                    .foregroundStyle(isHighlighted ? DS.Swatch.recommendation.onFill : DS.Palette.textPrimary)
                detail
                    .dsFont(DS.Typography.caption)
                    .foregroundStyle(isHighlighted ? DS.Swatch.recommendation.onFill : DS.Palette.textSecondary)
                    .contentTransition(.numericText())
            }
            .minimumScaleFactor(0.9)
        }
        .padding(DS.Spacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(shape.fill(isHighlighted ? DS.Swatch.recommendation.fill : DS.Palette.surfaceMuted))
        .contentShape(shape)
    }

    @ViewBuilder
    private var detail: some View {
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
