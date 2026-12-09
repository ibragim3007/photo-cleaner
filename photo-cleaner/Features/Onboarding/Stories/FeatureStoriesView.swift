import SwiftUI

/// One short story: a mode, its headline and a scripted scene.
struct FeatureStory: Identifiable {
    let mode: AppMode
    let title: String
    let line: String
    /// Seconds before the next story starts.
    let duration: Double
    /// Scene moment shown as a still with Reduce Motion on.
    let stillTime: Double

    var id: AppMode { mode }

    static let all: [FeatureStory] = [
        FeatureStory(
            mode: .swipePhotos, title: "Свайп фото",
            line: "Влево\u{00A0}— удалить, вправо\u{00A0}— оставить",
            duration: 4.2, stillTime: 0.95
        ),
        FeatureStory(
            mode: .swipeVideos, title: "Свайп видео",
            line: "Сначала самые тяжёлые",
            duration: 4.2, stillTime: 1.6
        ),
        FeatureStory(
            mode: .similarPhotos, title: "Похожие",
            line: "Оставим лучший кадр",
            duration: 4.4, stillTime: 2.2
        ),
        FeatureStory(
            mode: .compressPhotos, title: "Сжатие",
            line: "В\u{00A0}разы легче, та\u{00A0}же картинка",
            duration: 4.4, stillTime: 3.6
        ),
    ]
}

/// Full-screen stories, one per feature. The segments sit where the onboarding progress
/// usually is, next to the back button. Tap the right side for the next story, the left
/// third for the previous one, press and hold to pause. Loops after the last story.
struct FeatureStoriesView: View {
    let onBack: () -> Void
    let onContinue: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var index = 0
    @State private var storyStart = Date.now
    @State private var pausedAt: Date?
    @State private var pressBegan: Date?
    @State private var stageWidth: CGFloat = 1

    private let stories = FeatureStory.all
    private var story: FeatureStory { stories[index] }

    var body: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xs)

            stage
                .frame(maxHeight: .infinity)

            OnboardingFooter(title: "Продолжить", action: onContinue)
        }
        .background { glow }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: DS.Spacing.s) {
            Button(action: onBack) {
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

            TimelineView(.animation(paused: pausedAt != nil)) { context in
                segments(elapsed: elapsed(at: context.date))
            }
        }
    }

    private func segments(elapsed: Double) -> some View {
        HStack(spacing: 6) {
            ForEach(stories.indices, id: \.self) { offset in
                let fill: CGFloat = offset < index ? 1 : offset > index ? 0 : CGFloat(min(1, max(0, elapsed / story.duration)))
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("История \(index + 1) из \(stories.count)")
    }

    // MARK: Stage

    /// Scene on top, short caption under it. The whole area is the tap / hold target.
    private var stage: some View {
        VStack(spacing: DS.Spacing.m) {
            TimelineView(.animation(paused: pausedAt != nil)) { context in
                let time = elapsed(at: context.date)
                GeometryReader { geo in
                    FeatureStoryScene(mode: story.mode, t: reduceMotion ? story.stillTime : time, size: geo.size)
                }
                .id(index)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
                .onChange(of: context.date) { _, date in
                    guard pausedAt == nil, elapsed(at: date) >= story.duration else { return }
                    go(by: 1, manual: false)
                }
            }

            caption
                .padding(.horizontal, DS.Spacing.screen + DS.Spacing.xxs)
        }
        .padding(.top, DS.Spacing.m)
        .padding(.bottom, DS.Spacing.l)
        // Outside the timelines: pausing them rebuilds their content, which would drop a gesture in progress.
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stageWidth = $0 }
        .gesture(pressGesture)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(story.title). \(story.line)")
        .accessibilityHint("Смахните вверх или вниз, чтобы листать возможности")
        .accessibilityAdjustableAction { direction in
            go(by: direction == .increment ? 1 : -1, manual: true)
        }
    }

    /// All captions are stacked; the hidden ones keep the height steady between stories.
    private var caption: some View {
        ZStack {
            ForEach(Array(stories.enumerated()), id: \.element.id) { offset, item in
                let isCurrent = offset == index
                VStack(spacing: DS.Spacing.xxs) {
                    Text(item.title)
                        .dsFont(DS.Typography.display)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(item.line)
                        .dsFont(DS.Typography.body)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                .multilineTextAlignment(.center)
                .opacity(isCurrent ? 1 : 0)
                .offset(y: isCurrent ? 0 : 10)
                .blur(radius: isCurrent ? 0 : 6)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: index)
    }

    /// Soft glow in the current mode's color behind the scene.
    private var glow: some View {
        RadialGradient(
            colors: [story.mode.swatch.glow.opacity(0.35), .clear],
            center: UnitPoint(x: 0.5, y: 0.45),
            startRadius: 10,
            endRadius: 380
        )
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: index)
        .allowsHitTesting(false)
    }

    // MARK: Control

    private func elapsed(at date: Date) -> Double {
        (pausedAt ?? date).timeIntervalSince(storyStart)
    }

    /// Tap: left third goes back, the rest goes forward. Hold: pause while pressed.
    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard pressBegan == nil else { return }
                pressBegan = .now
                pausedAt = .now
            }
            .onEnded { value in
                let held = Date.now.timeIntervalSince(pressBegan ?? .now)
                pressBegan = nil
                resume()
                guard held < 0.25, abs(value.translation.width) < 20, abs(value.translation.height) < 20 else { return }
                go(by: value.location.x < stageWidth / 3 ? -1 : 1, manual: true)
            }
    }

    private func resume() {
        guard let pausedAt else { return }
        storyStart += Date.now.timeIntervalSince(pausedAt)
        self.pausedAt = nil
    }

    private func go(by delta: Int, manual: Bool) {
        if manual { DSHaptics.shared.play(.tap) }
        let next = (index + delta + stories.count) % stories.count
        withAnimation(.easeInOut(duration: 0.35)) {
            index = next
            storyStart = .now
        }
    }
}

#Preview {
    FeatureStoriesView(onBack: {}, onContinue: {})
        .background(OnboardingBackground(swatch: .ocean))
        .preferredColorScheme(.dark)
}
