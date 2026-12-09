import SwiftUI

/// «С чего начать»: one suggestion — the mode worth opening and the figure that says why.
/// Lives on top of `RecommendationDeck`.
///
///  ┌──────────────────────────────────────┐
///  │ ▣  С ЧЕГО НАЧАТЬ ━ • •   [Не сейчас] │
///  │ ▣  Тяжёлые видео                (→)  │
///  │    4,2 ГБ · 12 роликов               │
///  └──────────────────────────────────────┘
struct RecommendationCard: View {
    let recommendation: HomeRecommendation
    /// Set when space is running out — replaces the eyebrow with how much is left.
    var lowStorage: DeviceStorage?
    /// Place in the deck, for the dots. A lone card shows none.
    var page = 0
    var pageCount = 1
    /// 1 on top. Cards waiting behind fade their content and keep only the surface.
    var contentOpacity: Double = 1
    let onOpen: () -> Void
    /// «Не сейчас». No chip without it.
    var onSkip: (() -> Void)?
    /// VoiceOver's swipe up / down: the next or previous suggestion.
    var onStep: ((Int) -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @State private var isPressed = false

    private var mode: AppMode { recommendation.mode }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous) }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: DS.Spacing.s) {
                thumbnail

                VStack(alignment: .leading, spacing: 2) {
                    eyebrowRow

                    HStack(spacing: DS.Spacing.xs) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(recommendation.title)
                                .dsFont(DS.Typography.headline)
                                .foregroundStyle(DS.Palette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)

                            figure
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        arrow
                    }
                }
            }
            .opacity(contentOpacity)
            .recommendationCardPadding()
            .background { darkGlow }
            .dsSurface(radius: DS.Radius.l, fill: colorScheme == .dark ? DS.Palette.surfaceMuted : DS.Palette.surface)
            .overlay { darkRim }
            .shadow(color: colorScheme == .dark ? mode.swatch.glow.opacity(0.22 * contentOpacity) : .clear, radius: 18, y: 6)
        }
        .buttonStyle(PressTrackingButtonStyle(isPressed: $isPressed))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityValue(pageCount > 1 ? "\(page + 1) из \(pageCount)" : "")
        .accessibilityHint(mode.accessibilityHint)
        .accessibilityAddTraits(.isButton)
        .modifier(StepAction(onStep: pageCount > 1 ? onStep : nil))
        .accessibilityAction(named: "Не сейчас") { onSkip?() }
        // Outside the card's button, so it takes its own taps — but it shrinks with the card.
        .overlay(alignment: .topTrailing) { skipChip }
        .scaleEffect(isPressed ? 0.97 : 1)
        .opacity(isPressed ? 0.9 : 1)
        .animation(DS.Motion.press, value: isPressed)
    }

    // MARK: Dark theme lift
    //
    // On the near-black background a neutral card sinks. In dark mode it gets
    // a rim lit in the mode's color from the leading edge, and the same color
    // washing in softly behind the thumbnail — so it reads as the first step.

    @ViewBuilder
    private var darkGlow: some View {
        if colorScheme == .dark {
            shape.fill(
                LinearGradient(
                    colors: [mode.swatch.glow.opacity(0.16 * contentOpacity), mode.swatch.glow.opacity(0)],
                    startPoint: .leading,
                    endPoint: UnitPoint(x: 0.7, y: 0.5)
                )
            )
        }
    }

    @ViewBuilder
    private var darkRim: some View {
        if colorScheme == .dark {
            shape.strokeBorder(
                LinearGradient(
                    colors: [mode.tint.opacity(0.25 + 0.45 * contentOpacity), .white.opacity(0.14), .white.opacity(0.06)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
            .allowsHitTesting(false)
        }
    }

    // MARK: Parts

    /// The mode's own illustration on its glossy swatch — the same picture as its tile below.
    private var thumbnail: some View {
        ModeIllustration(mode: mode, size: 46)
            .frame(width: 60, height: 60)
            .dsGlossy(mode.swatch, radius: DS.Radius.m + 2)
    }

    private var eyebrowRow: some View {
        HStack(spacing: DS.Spacing.xs) {
            eyebrow
                .lineLimit(1)
                .layoutPriority(1)
            if pageCount > 1 {
                DSPageDots(count: pageCount, index: page, tint: mode.tint)
            }
        }
        .frame(minHeight: RecommendationCardMetrics.eyebrowHeight, alignment: .leading)
        // Room for «Не сейчас», which floats over the card's top-trailing corner.
        .padding(.trailing, onSkip == nil ? 0 : RecommendationCardMetrics.chipReserve)
    }

    @ViewBuilder
    private var eyebrow: some View {
        if let lowStorage {
            HStack(spacing: DS.Spacing.xxs) {
                Circle()
                    .fill(DS.Palette.Tint.delete)
                    .frame(width: 6, height: 6)
                Text("Осталось \(lowStorage.freeFormatted)")
            }
            .dsFont(DS.Typography.overline)
            .foregroundStyle(DS.Palette.Tint.delete)
        } else {
            Text("С чего начать")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(colorScheme == .dark ? DS.Palette.textSecondary : DS.Palette.textTertiary)
        }
    }

    private var figure: some View {
        let value = Text(recommendation.value)
            .fontWeight(.semibold)
            .foregroundStyle(mode.tint)
        return Text("\(value)  ·  \(recommendation.detail)")
            .foregroundStyle(DS.Palette.textSecondary)
            .dsFont(DS.Typography.callout)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .contentTransition(.numericText())
    }

    private var arrow: some View {
        Image(systemName: "arrow.right")
            .font(.system(size: 14, weight: .bold, design: .rounded))
            .foregroundStyle(mode.tint)
            .frame(width: 34, height: 34)
            .background(Circle().fill(mode.tint.opacity(0.12)))
            .accessibilityHidden(true)
    }

    /// Quiet, but in words: what it does is plain before it's tapped.
    @ViewBuilder
    private var skipChip: some View {
        if let onSkip {
            Button(action: onSkip) {
                Text("Не сейчас")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: RecommendationCardMetrics.eyebrowHeight)
                    .background(
                        Capsule().fill(DS.Palette.textPrimary.opacity(colorScheme == .dark ? 0.08 : 0.05))
                    )
                    .contentShape(Rectangle().inset(by: -10))
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
            .padding(.top, RecommendationCardMetrics.verticalInset)
            .padding(.trailing, RecommendationCardMetrics.trailingInset)
            .opacity(contentOpacity)
            .allowsHitTesting(contentOpacity > 0.99)
            .accessibilityLabel("Не сейчас")
            .accessibilityHint("Скрывает эту подсказку на время")
        }
    }

    private var accessibilityText: String {
        let lead = lowStorage.map { "Осталось \($0.freeFormatted). " } ?? "С чего начать: "
        return "\(lead)\(recommendation.title), \(recommendation.value), \(recommendation.detail)"
    }
}

// MARK: - Put off

/// The card right after «Не сейчас»: what was hidden, for how long, and «Вернуть».
/// A thin line drains while the undo is still possible, then the next suggestion takes over.
///
///  ┌──────────────────────────────────────┐
///  │ ▣ᶻ ☾ СКРЫЛИ ДО ЗАВТРА                │
///  │ ▣  Похожие и дубли       [↶ Вернуть] │
///  │    Раздел остаётся ниже              │
///  │    ━━━━━━━━━━━━━━━━━━━━━             │
///  └──────────────────────────────────────┘
struct RecommendationSkippedCard: View {
    let skipped: SkippedRecommendation
    /// How long «Вернуть» stays — the line drains over it.
    let window: Duration
    let onUndo: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var drained = false

    private var mode: AppMode { skipped.recommendation.mode }

    var body: some View {
        HStack(spacing: DS.Spacing.s) {
            sleepingThumbnail

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(skipped.snooze.headline)
                        .dsFont(DS.Typography.overline)
                        .lineLimit(1)
                }
                .foregroundStyle(mode.tint)
                .frame(minHeight: RecommendationCardMetrics.eyebrowHeight, alignment: .leading)

                HStack(spacing: DS.Spacing.xs) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(skipped.recommendation.title)
                            .dsFont(DS.Typography.headline)
                            .foregroundStyle(DS.Palette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        Text(note)
                            .dsFont(DS.Typography.callout)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)

                    undoButton
                }
            }
        }
        .recommendationCardPadding()
        .overlay(alignment: .bottom) { countdown }
        .dsSurface(radius: DS.Radius.l, fill: colorScheme == .dark ? DS.Palette.surfaceMuted : DS.Palette.surface)
    }

    /// The suggestion's own picture, asleep: faded, with a moon on it.
    private var sleepingThumbnail: some View {
        ModeIllustration(mode: mode, size: 46)
            .frame(width: 60, height: 60)
            .dsGlossy(mode.swatch, radius: DS.Radius.m + 2)
            .saturation(0.2)
            .opacity(0.5)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(mode.tint)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(colorScheme == .dark ? DS.Palette.surfaceMuted : DS.Palette.surface))
                    .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: 1))
                    .offset(x: 5, y: 5)
            }
            .accessibilityHidden(true)
    }

    private var undoButton: some View {
        Button(action: onUndo) {
            HStack(spacing: 5) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .bold))
                Text("Вернуть")
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(mode.tint)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(mode.tint.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.92))
        .accessibilityLabel("Вернуть подсказку")
    }

    /// Drains from full to nothing over the undo window.
    private var countdown: some View {
        GeometryReader { geo in
            Capsule()
                .fill(mode.tint.opacity(0.5))
                .frame(width: geo.size.width * (drained ? 0 : 1), height: 2)
        }
        .frame(height: 2)
        .padding(.horizontal, DS.Radius.l)
        .padding(.bottom, 5)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.linear(duration: window.seconds)) { drained = true }
        }
    }

    private var note: String {
        if !skipped.hasNext { return "Других подсказок пока нет" }
        if skipped.snooze.level > 1 { return "Пропускаете не впервые" }
        return "Раздел остаётся ниже"
    }
}

// MARK: - Shared

enum RecommendationCardMetrics {
    static let verticalInset = DS.Spacing.s - 2
    static let trailingInset: CGFloat = 14
    static let eyebrowHeight: CGFloat = 24
    /// Width kept free in the eyebrow row for «Не сейчас».
    static let chipReserve: CGFloat = 76
}

private extension View {
    /// The same insets for the card and its «Скрыли» state, so they swap without a jump.
    func recommendationCardPadding() -> some View {
        padding(.vertical, RecommendationCardMetrics.verticalInset)
            .padding(.leading, DS.Spacing.s)
            .padding(.trailing, RecommendationCardMetrics.trailingInset)
    }
}

/// Reports the press so the card and its «Не сейчас» chip shrink together.
private struct PressTrackingButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in isPressed = pressed }
    }
}

/// VoiceOver swipe up / down flips through the deck.
private struct StepAction: ViewModifier {
    let onStep: ((Int) -> Void)?

    func body(content: Content) -> some View {
        if let onStep {
            content.accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onStep(1)
                case .decrement: onStep(-1)
                @unknown default: break
                }
            }
        } else {
            content
        }
    }
}

private extension Duration {
    var seconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

#Preview("Cards") {
    VStack(spacing: DS.Spacing.m) {
        RecommendationCard(
            recommendation: HomeRecommendation(
                kind: .heavyVideos, title: "Тяжёлые видео", value: "4,2 ГБ", detail: "12 роликов"
            ),
            page: 0, pageCount: 3,
            onOpen: {}, onSkip: {}
        )
        RecommendationCard(
            recommendation: HomeRecommendation(
                kind: .similar, title: "Похожие и дубли", value: "1,1 ГБ", detail: "38 групп"
            ),
            lowStorage: DeviceStorage(free: 3_100_000_000, total: 128_000_000_000),
            onOpen: {}, onSkip: {}
        )
        RecommendationSkippedCard(
            skipped: SkippedRecommendation(
                recommendation: HomeRecommendation(
                    kind: .junk, title: "Неудачные кадры", value: "640 МБ", detail: "214 снимков"
                ),
                snooze: .init(until: .now, level: 1, previous: .init(), headline: "Скрыли до завтра"),
                position: 0,
                hasNext: true
            ),
            window: .seconds(30),
            onUndo: {}
        )
    }
    .padding(DS.Spacing.screen)
    .dsScreenBackground()
}
