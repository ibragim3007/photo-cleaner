import SwiftUI

/// Step 2: the four tools as auto-playing stories — swipe photos, swipe videos, similar, compression.
struct OnboardingFeaturesPage: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: DS.Spacing.s) {
                Text("Что умеет Photo Cleaner")
                    .dsFont(DS.Typography.overline)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                    .dsAppear(index: 0)

                FeatureStoriesView()
                    .dsAppear(index: 1)
            }
            .padding(.horizontal, DS.Spacing.screen)
            .padding(.top, DS.Spacing.l)
            .padding(.bottom, DS.Spacing.l)
            .frame(maxHeight: .infinity)

            OnboardingFooter(title: "Продолжить", action: onContinue)
                .dsAppear(index: 2)
        }
    }
}

#Preview {
    OnboardingFeaturesPage {}
        .background(OnboardingBackground(swatch: .ocean))
        .preferredColorScheme(.dark)
}
