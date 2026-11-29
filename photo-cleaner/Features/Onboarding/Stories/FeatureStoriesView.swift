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
            line: "Влево\u{00A0}— удалить, вправо\u{00A0}— оставить. Как в\u{00A0}дейтинге, только с\u{00A0}галереей",
            duration: 4.2, stillTime: 0.95
        ),
        FeatureStory(
            mode: .swipeVideos, title: "Свайп видео",
            line: "Сначала самые тяжёлые. Пара свайпов\u{00A0}— и\u{00A0}минус гигабайты",
            duration: 4.2, stillTime: 1.6
        ),
        FeatureStory(
            mode: .similarPhotos, title: "Похожие",
            line: "Из\u{00A0}серии одинаковых кадров оставим лучший, копии\u{00A0}— в\u{00A0}корзину",
            duration: 4.4, stillTime: 2.2
        ),
        FeatureStory(
            mode: .compressPhotos, title: "Сжатие",
            line: "Фото весят в\u{00A0}разы меньше, а\u{00A0}выглядят так\u{00A0}же",
            duration: 4.4, stillTime: 3.6
        ),
    ]
}

/// Auto-playing stories, one per feature. Tap the right side for the next one, the left side
/// for the previous one, press and hold to pause. Loops after the last story.
struct FeatureStoriesView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var index = 0
    @State private var storyStart = Date.now
    @State private var pausedAt: Date?
    @State private var pressBegan: Date?
    @State private var stageWidth: CGFloat = 1

    private let stories = FeatureStory.all
    private var story: FeatureStory { stories[index] }
    private let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.l) {
            caption
            TimelineView(.animation(paused: pausedAt != nil)) { context in
                let elapsed = (pausedAt ?? context.date).timeIntervalSince(storyStart)
                stage(elapsed: elapsed)
                    .onChange(of: context.date) { _, date in
                        guard pausedAt == nil, date.timeIntervalSince(storyStart) >= story.duration else { return }
                        go(by: 1, manual: false)
                    }
            }
            // Outside the timeline: pausing it rebuilds its content, which would drop a gesture in progress.
            .contentShape(shape)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stageWidth = $0 }
            .gesture(pressGesture)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(story.title). \(story.line)")
            .accessibilityHint("Смахните вверх или вниз, чтобы листать возможности")
            .accessibilityAdjustableAction { direction in
                go(by: direction == .increment ? 1 : -1, manual: true)
            }
        }
    }

    // MARK: Caption

    /// All captions are stacked; the hidden ones keep the height steady between stories.
    private var caption: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(stories.enumerated()), id: \.element.id) { offset, item in
                let isCurrent = offset == index
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text(item.title)
                        .dsFont(DS.Typography.display)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(item.line)
                        .dsFont(DS.Typography.body)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .opacity(isCurrent ? 1 : 0)
                .offset(y: isCurrent ? 0 : 10)
                .blur(radius: isCurrent ? 0 : 6)
                .accessibilityHidden(!isCurrent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: index)
    }

    // MARK: Stage

    private func stage(elapsed: Double) -> some View {
        let sceneTime = reduceMotion ? story.stillTime : elapsed
        return ZStack(alignment: .top) {
            stageBackground

            GeometryReader { geo in
                FeatureStoryScene(mode: story.mode, t: sceneTime, size: geo.size)
            }
            .id(index)
            .transition(.opacity.combined(with: .scale(scale: 0.97)))

            segments(elapsed: elapsed)
                .padding(.horizontal, DS.Spacing.m)
                .padding(.top, DS.Spacing.s)
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom),
                lineWidth: 1
            )
        }
    }

    /// Dark card with a soft glow in the current mode's color.
    private var stageBackground: some View {
        ZStack {
            DS.Palette.surface
            RadialGradient(
                colors: [story.mode.swatch.glow.opacity(0.42), .clear],
                center: UnitPoint(x: 0.5, y: 0.6),
                startRadius: 10,
                endRadius: 300
            )
            .animation(.easeInOut(duration: 0.6), value: index)
        }
    }

    private func segments(elapsed: Double) -> some View {
        HStack(spacing: 4) {
            ForEach(stories.indices, id: \.self) { offset in
                let fill: CGFloat = offset < index ? 1 : offset > index ? 0 : CGFloat(min(1, max(0, elapsed / story.duration)))
                Capsule()
                    .fill(.white.opacity(0.22))
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(.white).frame(width: geo.size.width * fill)
                        }
                    }
                    .frame(height: 3)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Control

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
    FeatureStoriesView()
        .padding()
        .background(OnboardingBackground(swatch: .ocean))
        .preferredColorScheme(.dark)
}
