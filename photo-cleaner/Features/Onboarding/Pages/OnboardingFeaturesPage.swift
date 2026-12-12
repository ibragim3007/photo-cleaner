import SwiftUI

/// Step 2: the tools as playable demos on sample pictures — swipe photos, similar, video compression.
struct OnboardingFeaturesPage: View {
    let onBack: () -> Void
    let onContinue: () -> Void

    var body: some View {
        FeatureStoriesView(onBack: onBack, onContinue: onContinue)
            .dsAppear(index: 0)
    }
}

#Preview {
    OnboardingFeaturesPage(onBack: {}, onContinue: {})
        .background(OnboardingBackground(swatch: .ocean))
        .preferredColorScheme(.dark)
}
