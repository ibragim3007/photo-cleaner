import SwiftUI

/// Root navigation: onboarding on first launch, then home menu → selected mode.
struct AppRootView: View {
    @AppStorage(OnboardingView.completedKey) private var onboardingCompleted = false
    @State private var path: [AppMode] = []
    /// The mode opened from onboarding for the short try-out; cleared once it's left.
    @State private var tourMode: AppMode?
    @Environment(\.scenePhase) private var scenePhase
    private let router = NotificationRouter.shared
    @State private var albums = AlbumRouter.shared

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
        // «Открыть» in an "added to album" banner, from any screen.
        .sheet(item: $albums.presented) { album in
            AlbumScreen(album: album)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { CleanupNotifier.rescheduleInBackground() }
        }
        .onChange(of: path) { _, path in
            // Back on the home screen: the try-out is over, a mode opened from here is the full one.
            if path.isEmpty { tourMode = nil }
        }
        .onChange(of: router.pendingMode) { _, mode in
            guard let mode, onboardingCompleted else { return }
            path = [mode]
            router.pendingMode = nil
        }
    }

    /// Opens the picked mode right away as a short try-out; its «Продолжить» (or back)
    /// leads to the home screen.
    private func finishOnboarding(with mode: AppMode) {
        tourMode = mode
        path = [mode]
        onboardingCompleted = true
    }

    private func finishTour() {
        path = []
    }

    @ViewBuilder
    private func destination(for mode: AppMode) -> some View {
        let tour = mode == tourMode && path.count == 1 ? OnboardingTour(onFinish: finishTour) : nil
        switch mode {
        case .swipePhotos:
            PhotoSwipeScreen(tour: tour)
        case .swipeVideos:
            VideoSwipeScreen(tour: tour)
        case .compressVideos:
            VideoCompressScreen()
        case .compressPhotos:
            PhotoCompressScreen()
        case .similarPhotos:
            SimilarScreen(tour: tour)
        case .junkPhotos:
            JunkScreen()
        }
    }
}

#Preview {
    AppRootView()
}
