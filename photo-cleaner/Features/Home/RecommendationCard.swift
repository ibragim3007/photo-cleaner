import SwiftUI

/// «Рекомендуем»: one suggestion — the mode worth opening and the figure that says why.
/// Lives on top of `RecommendationDeck`.
struct RecommendationCard: View {
    let recommendation: HomeRecommendation
    /// Set when space is running out — replaces the eyebrow with how much is left.
    var lowStorage: DeviceStorage?
    /// Place in the deck, for the dots. A lone card shows none.
    var page = 0
    var pageCount = 1
    /// Use the quiet card while a daily gift has the spotlight.
    var isFeatured = true
    let onOpen: () -> Void
    /// «Не сейчас». No chip without it.
    var onSkip: (() -> Void)?
    /// VoiceOver's swipe up / down: the next or previous suggestion.
    var onStep: ((Int) -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isPressed = false

    private var mode: AppMode { recommendation.mode }

    var body: some View {
        Button(action: onOpen) {
            if isFeatured {
                featuredCard
            } else {
                standardCard
            }
        }
        .buttonStyle(PressTrackingButtonStyle(isPressed: $isPressed))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityValue(pageCount > 1 ? String(localized: "\(page + 1) of \(pageCount)") : "")
        .accessibilityHint(mode.accessibilityHint)
        .accessibilityAddTraits(.isButton)
        .modifier(StepAction(onStep: pageCount > 1 ? onStep : nil))
        .accessibilityAction(named: "Not Now") { onSkip?() }
        // Outside the card's button, so it takes its own taps — but it shrinks with the card.
        .overlay(alignment: .topTrailing) { skipChip }
        .scaleEffect(isPressed ? 0.97 : 1)
        .opacity(isPressed ? 0.9 : 1)
        .animation(DS.Motion.press, value: isPressed)
    }

    private var featuredCard: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                if let lowStorage {
                    Label("Only \(lowStorage.freeFormatted) left", systemImage: "exclamationmark.triangle.fill")
                } else {
                    Text("Recommended")
                }
                if pageCount > 1 {
                    DSPageDots(
                        count: pageCount, index: page,
                        tint: DS.Palette.onAccent, inactiveTint: DS.Palette.onAccent.opacity(0.4)
                    )
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.bottom] + DS.Spacing.xxs }
                }
                Spacer(minLength: 0)
                // Room for the close button, which floats over this corner.
                if onSkip != nil {
                    Color.clear.frame(width: RecommendationCardMetrics.closeSize, height: 1)
                }
            }
            .dsFont(DS.Typography.caption)

            // The size is the hero — it's the reason to tap; the action sits under it.
            HStack(alignment: .bottom, spacing: DS.Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(recommendation.value)
                        .dsFont(DS.Typography.display)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                    HStack(spacing: DS.Spacing.xxs) {
                        Text(recommendation.title)
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .opacity(0.85)
                    }
                    .dsFont(DS.Typography.headline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize {
                    ModeIllustration(mode: mode, size: DS.Size.iconBadgeLarge, ground: .accent)
                }
            }
        }
        .foregroundStyle(DS.Palette.onAccent)
        .padding(.horizontal, DS.Spacing.l)
        .padding(.vertical, DS.Spacing.m)
        .dsTile(.recommendation)
        .dsShimmer(in: RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
    }

    private var standardCard: some View {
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
        .recommendationCardPadding()
        .dsSurface(radius: DS.Radius.l)
    }

    // MARK: Parts

    /// The mode's own illustration on its solid swatch.
    private var thumbnail: some View {
        ModeIllustration(mode: mode, size: 46)
            .frame(width: 60, height: 60)
            .dsTile(mode.swatch, radius: DS.Radius.m)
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
                Text("Only \(lowStorage.freeFormatted) left")
            }
            .dsFont(DS.Typography.overline)
            .foregroundStyle(DS.Palette.Tint.delete)
        } else {
            Text("Recommended")
                .dsFont(DS.Typography.overline)
                .foregroundStyle(DS.Palette.textSecondary)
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
            .foregroundStyle(mode.swatch.ink)
            .frame(width: 34, height: 34)
            .background(Circle().fill(mode.swatch.soft))
            .accessibilityHidden(true)
    }

    /// A small round ✕; VoiceOver still reads it as «Не сейчас».
    @ViewBuilder
    private var skipChip: some View {
        if let onSkip {
            Button(action: onSkip) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(isFeatured ? DS.Palette.onAccent : DS.Palette.textSecondary)
                    .frame(width: RecommendationCardMetrics.closeSize, height: RecommendationCardMetrics.closeSize)
                    .background(Circle().fill(isFeatured ? DS.Palette.onAccent.opacity(0.2) : DS.Palette.surfaceMuted))
                    .contentShape(Rectangle().inset(by: -10))
            }
            .buttonStyle(DSPressableButtonStyle(pressedScale: 0.9))
            .padding(.top, isFeatured ? DS.Spacing.m - 4 : RecommendationCardMetrics.verticalInset)
            .padding(.trailing, isFeatured ? DS.Spacing.l : RecommendationCardMetrics.trailingInset)
            .accessibilityLabel("Not Now")
            .accessibilityHint("Hides this tip for a while")
        }
    }

    private var accessibilityText: String {
        let lead = lowStorage.map { String(localized: "Only \($0.freeFormatted) left.") + " " } ?? String(localized: "Recommended:") + " "
        let reason = recommendation.reason.isEmpty ? "" : ". \(recommendation.reason)"
        return "\(lead)\(recommendation.title), \(recommendation.value), \(recommendation.detail)\(reason)"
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
        .dsSurface(radius: DS.Radius.l)
    }

    /// The suggestion's own picture, asleep: faded, with a moon on it.
    private var sleepingThumbnail: some View {
        ModeIllustration(mode: mode, size: 46)
            .frame(width: 60, height: 60)
            .dsTile(mode.swatch, radius: DS.Radius.m)
            .saturation(0.2)
            .opacity(0.5)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(mode.swatch.ink)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(DS.Palette.surface))
                    .overlay(Circle().strokeBorder(DS.Palette.hairline, lineWidth: DS.Line.hairline))
                    .offset(x: 5, y: 5)
            }
            .accessibilityHidden(true)
    }

    private var undoButton: some View {
        Button(action: onUndo) {
            HStack(spacing: 5) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .bold))
                Text("Bring Back")
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(mode.swatch.ink)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(mode.swatch.soft))
            .contentShape(Capsule())
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.92))
        .accessibilityLabel("Bring back the tip")
    }

    /// Drains from full to nothing over the undo window.
    private var countdown: some View {
        GeometryReader { geo in
            Capsule()
                .fill(mode.swatch.ink)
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
        if !skipped.hasNext { return String(localized: "No other tips for now") }
        if skipped.snooze.level > 1 { return String(localized: "You've skipped this before") }
        return String(localized: "The section is still below")
    }
}

// MARK: - Shared

enum RecommendationCardMetrics {
    static let verticalInset = DS.Spacing.s - 2
    static let trailingInset: CGFloat = 14
    static let eyebrowHeight: CGFloat = 24
    /// The round close button in the card's top-trailing corner.
    static let closeSize: CGFloat = 24
    /// Width kept free in the eyebrow row for the close button.
    static let chipReserve: CGFloat = closeSize + 8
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
                kind: .heavyVideos, title: "Review large videos", value: "4.2 GB", detail: "12 videos",
                reason: "A few long clips take the most space"
            ),
            page: 0, pageCount: 3,
            onOpen: {}, onSkip: {}
        )
        RecommendationCard(
            recommendation: HomeRecommendation(
                kind: .similar, title: "Clear out duplicates", value: "1.1 GB", detail: "38 groups",
                reason: "Keep the best shot of each series"
            ),
            lowStorage: DeviceStorage(free: 3_100_000_000, total: 128_000_000_000),
            onOpen: {}, onSkip: {}
        )
        RecommendationSkippedCard(
            skipped: SkippedRecommendation(
                recommendation: HomeRecommendation(
                    kind: .junk, title: "Remove bad shots", value: "640 MB", detail: "214 photos"
                ),
                snooze: .init(until: .now, level: 1, previous: .init(), headline: "Hidden until tomorrow"),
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
