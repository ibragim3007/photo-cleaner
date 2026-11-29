import SwiftUI

/// Root navigation: onboarding on first launch, then home menu → selected mode.
struct AppRootView: View {
    @AppStorage(OnboardingView.completedKey) private var onboardingCompleted = false
    @State private var path: [AppMode] = []

    var body: some View {
        ZStack {
            if onboardingCompleted {
                NavigationStack(path: $path) {
                    HomeView { mode in path.append(mode) }
                        .navigationDestination(for: AppMode.self, destination: destination)
                }
                .tint(DS.Palette.accent)
                .sensoryFeedback(.selection, trigger: path.count)
                .transition(.opacity.combined(with: .scale(scale: 1.04)))
            } else {
                OnboardingView(onFinish: finishOnboarding)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.smooth(duration: 0.5), value: onboardingCompleted)
    }

    /// Opens the picked mode right away; back leads to the home screen.
    private func finishOnboarding(with mode: AppMode) {
        path = [mode]
        onboardingCompleted = true
    }

    @ViewBuilder
    private func destination(for mode: AppMode) -> some View {
        switch mode {
        case .swipePhotos:
            PhotoSwipeScreen()
        case .swipeVideos:
            VideoSwipeScreen()
        case .compressVideos:
            VideoCompressScreen()
        case .compressPhotos:
            PhotoCompressScreen()
        case .similarPhotos:
            SimilarScreen()
        }
    }
}

#Preview {
    AppRootView()
}
