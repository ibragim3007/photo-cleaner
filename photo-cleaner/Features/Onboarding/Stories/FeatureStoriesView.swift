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
            mode: .swipePhotos, title: String(localized: "Swipe Photos"),
            task: String(localized: "Try it: swipe left to\u{00A0}delete, right to\u{00A0}keep"),
            done: String(localized: "Your own photos sort the same\u{00A0}way")
        ),
        FeatureStory(
            mode: .similarPhotos, title: String(localized: "Similar"),
            task: String(localized: "The best shot is already picked. You can choose another\u{00A0}one"),
            done: String(localized: "One shot is left instead of\u{00A0}three")
        ),
        FeatureStory(
            mode: .compressVideos, title: String(localized: "Video Compression"),
            task: String(localized: "Tap Compress"),
            done: String(localized: "Drag the divider. Same\u{00A0}quality")
        ),
    ]
}

/// The features as playable demos on sample pictures, one per segment. The segments sit
/// where the onboarding progress usually is, next to the back button; the current one
/// fills as the user plays. A finished demo shows its result for a moment and hands over
/// to the next one by itself; only the last one ends with «Продолжить».
/// A «Демо» tag stays above every title: people took the sample pictures for their own gallery.
struct FeatureStoriesView: View {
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
            segments
                .onboardingTopBar()

            VStack(spacing: DS.Spacing.s) {
                demoTag
                caption
            }
            .onboardingHeading()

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
            // Same bottom inset as the footer: each demo's controls row is the footer's slot,
            // so ✕ / ♥, «Удалить» and «Сжать» sit where «Продолжить» does on every step.
            .padding(.bottom, DS.Spacing.xs)
        }
        .overlay(alignment: .bottom) {
            OnboardingFooter(title: String(localized: "Continue"), action: onContinue)
                .opacity(showsFooter ? 1 : 0)
                .offset(y: showsFooter ? 0 : 12)
                .allowsHitTesting(showsFooter)
                .accessibilityHidden(!showsFooter)
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: showsFooter)
        }
        .onChange(of: isDone) { _, isDone in
            if isDone { OnboardingAnalytics.demoDone(story.mode) }
        }
        .task(id: AdvanceKey(index: index, isDone: isDone)) { await advanceWhenDone() }
    }

    // MARK: Progress

    private var segments: some View {
        HStack(spacing: 6) {
            ForEach(stories.indices, id: \.self) { offset in
                let fill: CGFloat = offset < index ? 1 : offset > index ? 0 : min(1, max(0, progress))
                OnboardingSegment(fill: fill)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: progress)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Feature \(index + 1) of \(stories.count)")
    }

    // MARK: Demo tag

    /// Says outright that none of this is the user's gallery. Outside the demos' transitions,
    /// so it holds still from the first demo to the last.
    private var demoTag: some View {
        HStack(spacing: 6) {
            Image(systemName: "hand.tap.fill")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .accessibilityHidden(true)
            Text("Demo · this isn't your gallery")
                .dsFont(DS.Typography.caption)
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(DS.Swatch.ocean.ink)
        .padding(.horizontal, DS.Spacing.s)
        .padding(.vertical, 6)
        .background(Capsule().fill(DS.Swatch.ocean.soft))
        .accessibilityElement(children: .combine)
    }

    // MARK: Caption

    /// Every title / line pair is stacked; the hidden ones keep the height steady.
    private var caption: some View {
        // Top-aligned: the title stays put while the line under it changes length.
        return ZStack(alignment: .top) {
            ForEach(Array(stories.enumerated()), id: \.element.id) { offset, item in
                let isCurrent = offset == index
                VStack(spacing: DS.Spacing.xs) {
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
            .fontWeight(.medium)
            .foregroundStyle(DS.Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .opacity(isShown ? 1 : 0)
            .accessibilityHidden(!isShown)
    }

    // MARK: Navigation

    private struct AdvanceKey: Equatable {
        let index: Int
        let isDone: Bool
    }

    /// After a demo is done, lets its result sink in, then moves on to the next one.
    private func advanceWhenDone() async {
        guard isDone, !isLast else { return }
        try? await Task.sleep(for: resultPause)
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            index += 1
            progress = 0
        }
    }
}

#Preview {
    FeatureStoriesView(onContinue: {})
        .background(OnboardingBackground())
        .preferredColorScheme(.dark)
}
