import SwiftUI

/// One feature to try: its mode, headline, what to do and what it shows once done.
struct FeatureStory: Identifiable {
    let mode: AppMode
    let title: String
    /// What to try, shown until the demo is done.
    let task: String
    /// Shown once the demo is done.
    let done: String

    var id: AppMode { mode }

    static let all: [FeatureStory] = [
        FeatureStory(
            mode: .swipePhotos, title: "Свайп фото",
            task: "Смахните влево\u{00A0}— удалить, вправо\u{00A0}— оставить",
            done: "Так разбирается вся галерея"
        ),
        FeatureStory(
            mode: .similarPhotos, title: "Похожие",
            task: "Лучший кадр уже выбран\u{00A0}— можно взять другой",
            done: "Копии ушли, остался один кадр"
        ),
        FeatureStory(
            mode: .compressVideos, title: "Сжатие видео",
            task: "Нажмите «Сжать»",
            done: "Потяните разделитель\u{00A0}— качество то\u{00A0}же"
        ),
    ]
}

/// The features as playable demos on sample pictures, one per segment. The segments sit
/// where the onboarding progress usually is, next to the back button; the current one
/// fills as the user plays. A finished demo shows its result for a moment and hands over
/// to the next one by itself; only the last one ends with «Продолжить». «Пропустить» skips them all.
struct FeatureStoriesView: View {
    let onBack: () -> Void
    let onContinue: () -> Void

    @State private var index = 0
    /// How far the current demo got, 0…1.
    @State private var progress: CGFloat = 0

    private let stories = FeatureStory.all
    private var story: FeatureStory { stories[index] }
    private var isLast: Bool { index == stories.count - 1 }
    private var isDone: Bool { progress >= 1 }
    /// «Продолжить» shows up once the last demo is done; until then the demos lead the way.
    private var showsFooter: Bool { isLast && isDone }

    /// How long a finished demo's result stays up before the next demo comes in.
    private let resultPause: Duration = .seconds(2)

    var body: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xs)

            caption
                .padding(.horizontal, DS.Spacing.screen + DS.Spacing.xxs)
                .padding(.top, DS.Spacing.l)

            ZStack {
                FeatureDemo(mode: story.mode, progress: $progress)
                    .id(index)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96)),
                        removal: .opacity
                    ))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.l)
            .padding(.bottom, DS.Spacing.l)

            // Keeps its space while hidden, so the demo doesn't resize when it appears.
            OnboardingFooter(title: "Продолжить", action: onContinue)
                .opacity(showsFooter ? 1 : 0)
                .offset(y: showsFooter ? 0 : 12)
                .allowsHitTesting(showsFooter)
                .accessibilityHidden(!showsFooter)
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: showsFooter)
        }
        .background { glow }
        .task(id: AdvanceKey(index: index, isDone: isDone)) { await advanceWhenDone() }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: DS.Spacing.s) {
            Button(action: back) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                    // The whole circle takes the tap, not just the icon's strokes.
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Назад")

            segments

            Button("Пропустить", action: onContinue)
                .dsFont(DS.Typography.callout)
                .fontWeight(.semibold)
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
                // Until «Продолжить» takes over, this is the way out of a demo left unplayed.
                .opacity(showsFooter ? 0 : 1)
                .disabled(showsFooter)
                .animation(DS.Motion.standard, value: showsFooter)
        }
    }

    private var segments: some View {
        HStack(spacing: 6) {
            ForEach(stories.indices, id: \.self) { offset in
                let fill: CGFloat = offset < index ? 1 : offset > index ? 0 : min(1, max(0, progress))
                Capsule()
                    .fill(DS.Palette.textTertiary.opacity(0.28))
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(DS.Palette.accent).frame(width: geo.size.width * fill)
                        }
                    }
                    .frame(height: 5)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: progress)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Возможность \(index + 1) из \(stories.count)")
    }

    // MARK: Caption

    /// Every title / line pair is stacked; the hidden ones keep the height steady.
    private var caption: some View {
        // Top-aligned: the title stays put while the line under it changes length.
        return ZStack(alignment: .top) {
            ForEach(Array(stories.enumerated()), id: \.element.id) { offset, item in
                let isCurrent = offset == index
                VStack(spacing: DS.Spacing.xxs) {
                    Text(item.title)
                        .dsFont(DS.Typography.display)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    ZStack {
                        line(item.task, isShown: isCurrent && !isDone)
                        line(item.done, isShown: isCurrent && isDone)
                    }
                }
                .multilineTextAlignment(.center)
                .opacity(isCurrent ? 1 : 0)
                .offset(y: isCurrent ? 0 : 10)
                .blur(radius: isCurrent ? 0 : 6)
                .accessibilityHidden(!isCurrent)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: index)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: isDone)
    }

    private func line(_ text: String, isShown: Bool) -> some View {
        Text(text)
            .dsFont(DS.Typography.body)
            .foregroundStyle(DS.Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .opacity(isShown ? 1 : 0)
            .blur(radius: isShown ? 0 : 4)
            .accessibilityHidden(!isShown)
    }

    /// Soft glow in the current mode's color behind the demo.
    private var glow: some View {
        RadialGradient(
            colors: [story.mode.swatch.glow.opacity(0.35), .clear],
            center: UnitPoint(x: 0.5, y: 0.5),
            startRadius: 10,
            endRadius: 380
        )
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: index)
        .allowsHitTesting(false)
    }

    // MARK: Navigation

    private struct AdvanceKey: Equatable {
        let index: Int
        let isDone: Bool
    }

    /// After a demo is done, lets its result sink in, then moves on. Going back or
    /// skipping in the meantime cancels it.
    private func advanceWhenDone() async {
        guard isDone, !isLast else { return }
        try? await Task.sleep(for: resultPause)
        guard !Task.isCancelled else { return }
        go(to: index + 1, haptic: false)
    }

    private func back() {
        if index == 0 {
            onBack()
        } else {
            go(to: index - 1)
        }
    }

    private func go(to next: Int, haptic: Bool = true) {
        if haptic { DSHaptics.shared.play(.tap) }
        withAnimation(.easeInOut(duration: 0.35)) {
            index = next
            progress = 0
        }
    }
}

#Preview {
    FeatureStoriesView(onBack: {}, onContinue: {})
        .background(OnboardingBackground(swatch: .ocean))
        .preferredColorScheme(.dark)
}
