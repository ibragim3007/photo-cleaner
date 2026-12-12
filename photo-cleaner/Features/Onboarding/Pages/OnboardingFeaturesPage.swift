import SwiftUI

/// Step 2: the tools as playable demos on sample pictures — swipe photos, similar, video compression.
struct OnboardingFeaturesPage: View {
    let onContinue: () -> Void

    var body: some View {
        FeatureStoriesView(onContinue: onContinue)
            .dsAppear(index: 0)
    }
}

#Preview {
    OnboardingFeaturesPage(onContinue: {})
        .background(OnboardingBackground(swatch: .ocean))
        .preferredColorScheme(.dark)
}
