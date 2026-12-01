import SwiftUI

/// «С чего начать»: one quiet card above the bento grid — the mode worth opening now
/// and the figure that says why.
///
///  ┌──────────────────────────────────────┐
///  │ ▣  С ЧЕГО НАЧАТЬ                     │
///  │ ▣  Тяжёлые видео                (→)  │
///  │    4,2 ГБ · 12 роликов               │
///  └──────────────────────────────────────┘
struct RecommendationCard: View {
    let recommendation: HomeRecommendation
    /// Set when space is running out — replaces the eyebrow with how much is left.
    var lowStorage: DeviceStorage?
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var mode: AppMode { recommendation.mode }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.s) {
                thumbnail

                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    eyebrow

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
            .padding(DS.Spacing.s)
            .padding(.trailing, DS.Spacing.xxs)
            .background { darkGlow }
            .dsSurface(radius: DS.Radius.l, fill: colorScheme == .dark ? DS.Palette.surfaceMuted : DS.Palette.surface)
            .overlay { darkRim }
            .shadow(color: colorScheme == .dark ? mode.swatch.glow.opacity(0.22) : .clear, radius: 18, y: 6)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.97))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(mode.accessibilityHint)
        .accessibilityAddTraits(.isButton)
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
                    colors: [mode.swatch.glow.opacity(0.16), mode.swatch.glow.opacity(0)],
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
                    colors: [mode.tint.opacity(0.7), .white.opacity(0.14), .white.opacity(0.06)],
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

    private var accessibilityText: String {
        let lead = lowStorage.map { "Осталось \($0.freeFormatted). " } ?? "С чего начать: "
        return "\(lead)\(recommendation.title), \(recommendation.value), \(recommendation.detail)"
    }
}

#Preview("Recommendation") {
    VStack(spacing: DS.Spacing.m) {
        RecommendationCard(
            recommendation: HomeRecommendation(
                kind: .heavyVideos, mode: .swipeVideos,
                title: "Тяжёлые видео", value: "4,2 ГБ", detail: "12 роликов"
            )
        ) {}
        RecommendationCard(
            recommendation: HomeRecommendation(
                kind: .similar, mode: .similarPhotos,
                title: "Похожие и дубли", value: "1,1 ГБ", detail: "38 групп"
            ),
            lowStorage: DeviceStorage(free: 3_100_000_000, total: 128_000_000_000)
        ) {}
        RecommendationCard(
            recommendation: HomeRecommendation(
                kind: .junk, mode: .junkPhotos,
                title: "Неудачные кадры", value: "640 МБ", detail: "214 снимков"
            )
        ) {}
        RecommendationCard(
            recommendation: HomeRecommendation(
                kind: .dailyPortion, mode: .swipePhotos,
                title: "Порция на сегодня", value: "50 фото", detail: "≈ 3 мин"
            )
        ) {}
    }
    .padding(DS.Spacing.screen)
    .dsScreenBackground()
}
