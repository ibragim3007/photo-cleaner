import SwiftUI

/// Step 2: the four tools, one short line each.
struct OnboardingFeaturesPage: View {
    let onContinue: () -> Void

    private struct Feature: Identifiable {
        let mode: AppMode
        let title: String
        let line: String
        var id: AppMode { mode }
    }

    private let features: [Feature] = [
        Feature(mode: .swipePhotos, title: "Свайп фото", line: "Влево\u{00A0}— удалить, вправо\u{00A0}— оставить"),
        Feature(mode: .swipeVideos, title: "Свайп видео", line: "Сначала самые тяжёлые ролики"),
        Feature(mode: .similarPhotos, title: "Похожие", line: "Лучший кадр из серий и копий"),
        Feature(mode: .compressPhotos, title: "Сжатие", line: "Меньше места, та же картинка"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                    OnboardingTitle(title: "Что умеет\nPhoto Cleaner")
                        .dsAppear(index: 0)

                    VStack(spacing: DS.Spacing.s) {
                        ForEach(Array(features.enumerated()), id: \.element.id) { index, feature in
                            row(feature, index: index)
                                .dsAppear(index: index + 1)
                        }
                    }
                }
                .padding(.horizontal, DS.Spacing.screen)
                .padding(.top, DS.Spacing.xl)
                .padding(.bottom, DS.Spacing.l)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            OnboardingFooter(title: "Продолжить", action: onContinue)
                .dsAppear(index: features.count + 1)
        }
    }

    private func row(_ feature: Feature, index: Int) -> some View {
        HStack(spacing: DS.Spacing.m) {
            ModeIllustration(mode: feature.mode, size: 54)
                .frame(width: 64, height: 64)
                .dsGlossy(feature.mode.swatch, radius: 20)
                .onboardingFloat(amplitude: 2.5, tilt: -3, period: 3.4, delay: Double(index) * 0.5)

            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                Text(feature.title)
                    .dsFont(DS.Typography.headline)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(feature.line)
                    .dsFont(DS.Typography.callout)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.s)
        .background { cardBackground(feature.mode.swatch) }
        .accessibilityElement(children: .combine)
    }

    /// The icon's own color washes into the card from the left, with a light top rim:
    /// each card lifts off the dark background and reads as part of its icon.
    private func cardBackground(_ swatch: DS.Swatch) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
        return shape
            .fill(DS.Palette.surface)
            .overlay {
                shape.fill(
                    LinearGradient(
                        colors: [swatch.glow.opacity(0.28), swatch.glow.opacity(0.06)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.22), swatch.glow.opacity(0.18), Color.white.opacity(0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            }
            .shadow(color: swatch.glow.opacity(0.18), radius: 16, x: 0, y: 8)
    }
}

#Preview {
    OnboardingFeaturesPage {}
        .background(OnboardingBackground(swatch: .ocean))
}
