import SwiftUI

/// Kept only for this onboarding session, including a return from the permission page.
struct OnboardingDemo {
    enum Step: Int, CaseIterable {
        case photos, videos, cleanup, compression

        var title: String {
            switch self {
            case .photos: "Свайп фото"
            case .videos: "Свайп видео"
            case .cleanup: "Лишние снимки"
            case .compression: "Сжатие"
            }
        }
    }

    var step = Step.photos
    var photos: [SwipeDirection] = []
    var videos: [SwipeDirection] = []
    var cleanup = DemoCleanup()
    var compression = DemoCompression()

    var mode: AppMode {
        switch step {
        case .photos: .swipePhotos
        case .videos: .swipeVideos
        case .cleanup: cleanup.mode
        case .compression: compression.mode
        }
    }

    var instruction: String {
        switch step {
        case .photos where photos.count == DemoSwipeDeck.photos.count,
             .videos where videos.count == DemoSwipeDeck.videos.count:
            "В медиатеке удаление и сжатие нужно будет подтвердить отдельно."
        case .photos where photos.isEmpty:
            "Смахните влево, чтобы удалить,\nвправо — чтобы оставить."
        case .photos:
            "Попробуйте ещё два жеста. Вверх — в альбом, вниз — сжать."
        case .videos:
            "Сначала самые большие видео. Коснитесь для паузы или смахните карточку."
        case .cleanup where cleanup.reviewed.contains(cleanup.mode):
            "Это пример. Ваша медиатека не изменилась."
        case .cleanup:
            "Лишние кадры уже отмечены. Снимите галочки с тех, что хотите оставить."
        case .compression: compression.mode == .compressPhotos
            ? "Настройте сжатие и двигайте разделитель, чтобы сравнить детали."
            : "Передвиньте ползунок и посмотрите, как изменится размер видео."
        }
    }
}

struct OnboardingFeaturesPage: View {
    @Binding var demo: OnboardingDemo
    let onBack: () -> Void
    let onContinue: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias Step = OnboardingDemo.Step
    private var step: Step { demo.step }
    private var next: Step? { Step(rawValue: step.rawValue + 1) }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height && geo.size.height < 550 {
                HStack(spacing: 0) {
                    VStack(spacing: DS.Spacing.xs) {
                        topBar
                        Spacer(minLength: 0)
                        heading
                        Spacer(minLength: 0)
                        footer
                    }
                    .frame(width: geo.size.width * 0.46)
                    exercise
                }
            } else {
                VStack(spacing: DS.Spacing.xs) {
                    topBar
                    heading
                    exercise
                    footer
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityAction(.escape, back)
    }

    private var topBar: some View {
        HStack(spacing: DS.Spacing.s) {
            Button(action: back) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .contentShape(.circle)
            }
            .accessibilityLabel("Назад")

            OnboardingProgressBar(current: step.rawValue, count: Step.allCases.count)

            Button(action: onContinue) {
                Text("Пропустить")
                    .dsFont(DS.Typography.callout)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .accessibilityHint("Перейти к экрану доступа к фото")
        }
        .buttonStyle(.plain)
        .foregroundStyle(DS.Palette.textPrimary)
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.top, DS.Spacing.xs)
    }

    private var heading: some View {
        VStack(spacing: DS.Spacing.xxs) {
            Text(step.title)
                .dsFont(DS.Typography.display)
                .foregroundStyle(DS.Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(demo.instruction)
                .dsFont(DS.Typography.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, DS.Spacing.screen)
    }

    private var exercise: some View {
        Group {
            switch step {
            case .photos: DemoSwipeDeck(isVideo: false, history: $demo.photos)
            case .videos: DemoSwipeDeck(isVideo: true, history: $demo.videos)
            case .cleanup: DemoCleanupView(cleanup: $demo.cleanup)
            case .compression: DemoCompressionView(compression: $demo.compression)
            }
        }
        .id(step)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }

    private var footer: some View {
        VStack(spacing: DS.Spacing.s) {
            Label("Демо на тестовых файлах", systemImage: "checkmark.shield.fill")
                .dsFont(DS.Typography.caption)
                .foregroundStyle(DS.Palette.textSecondary)

            Button(next.map { "Далее · \($0.title)" } ?? "Продолжить") {
                if let next { go(to: next) } else { onContinue() }
            }
            .buttonStyle(DSPrimaryButtonStyle(swatch: demo.mode.swatch))
        }
        .padding(.horizontal, DS.Spacing.screen)
        .padding(.bottom, DS.Spacing.xs)
    }

    private func back() {
        if let previous = Step(rawValue: step.rawValue - 1) {
            go(to: previous)
        } else {
            onBack()
        }
    }

    private func go(to step: Step) {
        DSHaptics.shared.play(.tap)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            demo.step = step
        }
    }
}

#Preview {
    @Previewable @State var demo = OnboardingDemo()
    OnboardingFeaturesPage(demo: $demo, onBack: {}, onContinue: {})
        .background(OnboardingBackground(swatch: demo.mode.swatch))
        .preferredColorScheme(.dark)
}
