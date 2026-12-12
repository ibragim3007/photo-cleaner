import SwiftUI

/// Step 5: pick the first mode to try. It opens as a short try-out
/// (`OnboardingTour`); the rest waits on the home screen.
struct OnboardingChoosePage: View {
    @Binding var picked: AppMode
    let onStart: () -> Void

    private struct Option: Identifiable {
        let mode: AppMode
        let title: String
        let line: String
        /// The button: says exactly what happens next.
        let start: String
        var id: AppMode { mode }
    }

    private let options: [Option] = [
        Option(mode: .swipePhotos, title: "Свайп фото", line: "Быстро разобрать галерею", start: "Разобрать \(OnboardingTour.cardCount) фото"),
        Option(mode: .swipeVideos, title: "Большие видео", line: "Сначала самые тяжёлые", start: "Разобрать \(OnboardingTour.cardCount) видео"),
        Option(mode: .similarPhotos, title: "Дубликаты", line: "Оставим лучший кадр", start: "Найти дубликаты"),
    ]

    private var startTitle: String {
        options.first { $0.mode == picked }?.start ?? "Начать"
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                    OnboardingTitle(title: "Что почистим первым?", subtitle: "Попробуем на минутку, потом — главный экран")
                        .dsAppear(index: 0)

                    VStack(spacing: DS.Spacing.m) {
                        ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                            card(option, index: index)
                                .dsAppear(index: index + 1)
                        }
                    }
                }
                .padding(.horizontal, DS.Spacing.screen)
                // The title starts where the demo titles do, right under the progress.
                .padding(.top, DS.Spacing.l)
                .padding(.bottom, DS.Spacing.l)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            OnboardingFooter(title: startTitle, swatch: picked.swatch, action: onStart)
                .dsAppear(index: options.count + 1)
        }
        .sensoryFeedback(.selection, trigger: picked)
    }

    private func card(_ option: Option, index: Int) -> some View {
        let isOn = option.mode == picked
        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) { picked = option.mode }
        } label: {
            ZStack(alignment: .bottomLeading) {
                ModeIllustration(mode: option.mode, size: 108, showsSparkles: isOn)
                    .onboardingFloat(amplitude: 4, tilt: -2, period: 4, delay: Double(index) * 0.6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.trailing, DS.Spacing.s)

                DSSelectionCheck(isOn: isOn, swatch: option.mode.swatch, size: 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(DS.Spacing.m)

                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text(option.title)
                        .dsFont(DS.Typography.title)
                    Text(option.line)
                        .dsFont(DS.Typography.callout)
                        .opacity(0.92)
                }
                .foregroundStyle(DS.Palette.textOnColor)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                .padding(DS.Spacing.m)
            }
            .frame(height: 136)
            .frame(maxWidth: .infinity)
            .dsGlossy(option.mode.swatch, radius: DS.Radius.xl)
            .overlay {
                RoundedRectangle(cornerRadius: DS.Radius.xl + 5, style: .continuous)
                    .strokeBorder(option.mode.swatch.gradient, lineWidth: 3)
                    .padding(-5)
                    .opacity(isOn ? 1 : 0)
                    .scaleEffect(isOn ? 1 : 1.04)
            }
            .scaleEffect(isOn ? 1 : 0.97)
            .saturation(isOn ? 1 : 0.85)
        }
        .buttonStyle(DSPressableButtonStyle(pressedScale: 0.96))
        .accessibilityLabel(option.title)
        .accessibilityHint(option.line)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

#Preview {
    @Previewable @State var picked: AppMode = .swipePhotos
    OnboardingChoosePage(picked: $picked) {}
        .background(OnboardingBackground(swatch: picked.swatch))
}
