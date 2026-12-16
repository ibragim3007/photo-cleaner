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
    @State private var jobs = BackgroundJobs.shared
    @State private var vault = VaultLibrary.shared

    var body: some View {
        ZStack {
            if onboardingCompleted {
                NavigationStack(path: $path) {
                    HomeView { mode in path.append(mode) }
                        .backgroundJobBar()
                        .navigationDestination(for: AppMode.self) { mode in
                            destination(for: mode)
                                .backgroundJobBar()
                        }
                }
                .tint(DS.Palette.accent)
                .environment(\.goHome, GoHomeAction { path = [] })
                .sensoryFeedback(.selection, trigger: path.count)
                .transition(.opacity.combined(with: .scale(scale: 1.04)))
            } else {
                OnboardingView(onFinish: finishOnboarding)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(.smooth(duration: 0.5), value: onboardingCompleted)
        // «Сейф»: from the home card or a «Спрятать» banner.
        .fullScreenCover(isPresented: $vault.isPresented, onDismiss: lockVault) {
            VaultScreen()
        }
        // First «Спрятать» before the vault exists: set it up, then the hide carries on.
        .sheet(item: $vault.setupRequest) { request in
            VaultSetupView(context: request.context ?? "Сначала придумаем код — и фото сразу окажется в сейфе") { completed in
                vault.setupRequest = nil
                request.resume(completed)
            }
            .interactiveDismissDisabled()
        }
        .dsToast($vault.toast)
        // «Открыть» in an "added to album" banner, from any screen.
        .sheet(item: $albums.presented) { album in
            AlbumScreen(album: album)
        }
        // Snackbar tap on a compression run: its progress or result, over whatever is open.
        .fullScreenCover(item: $jobs.reopened) { item in
            ReopenedJobScreen(job: item.job)
        }
        // «Пока ждёте — разберите фото» from a compression screen: home → that mode,
        // so «Назад» leads home rather than back into the progress.
        .onChange(of: jobs.modeToSwitch) { _, mode in
            guard let mode else { return }
            jobs.modeToSwitch = nil
            guard onboardingCompleted else { return }
            path = [mode]
        }
        // Snackbar tap on a finished scan: its screen.
        .onChange(of: jobs.modeToOpen) { _, mode in
            guard let mode else { return }
            jobs.modeToOpen = nil
            guard onboardingCompleted, path.last != mode else { return }
            path.append(mode)
        }
        #if DEBUG
        .task { DemoBackgroundJob.startIfRequested() }
        #endif
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                CleanupNotifier.rescheduleInBackground()
                // Leaving the app locks the vault: coming back asks for the code / Face ID again.
                lockVault()
            }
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

    private func lockVault() {
        VaultLock.shared.lock()
        vault.didLock()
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

/// Back to the home menu from any depth of a mode's stack (e.g. «Продолжить» after a cleanup).
/// Call it like a function: `goHome()`.
struct GoHomeAction {
    let perform: () -> Void
    func callAsFunction() { perform() }
}

extension EnvironmentValues {
    @Entry var goHome = GoHomeAction(perform: {})
}

#Preview {
    AppRootView()
}
