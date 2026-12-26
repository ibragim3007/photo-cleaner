import SwiftUI

/// Root navigation: onboarding on first launch, then home menu → selected mode.
struct AppRootView: View {
    @AppStorage(OnboardingView.completedKey) private var onboardingCompleted = false
    @State private var path: [AppRoute] = []
    @Environment(\.scenePhase) private var scenePhase
    private let router = NotificationRouter.shared
    @State private var albums = AlbumRouter.shared
    @State private var jobs = BackgroundJobs.shared
    @State private var vault = VaultLibrary.shared
    /// The paywall that opens by itself on launch.
    @State private var showsLaunchPaywall = false

    @ViewBuilder
    private var launchPaywall: some View {
        #if DEBUG
        // `-paywallSource junk_delete` opens that paywall instead, on sample photos.
        if let name = UserDefaults.standard.string(forKey: "paywallSource"), let source = PaywallSource(rawValue: name) {
            PaywallView(source: source, subject: .demo(for: source))
        } else {
            PaywallView(source: .launch)
        }
        #else
        PaywallView(source: .launch)
        #endif
    }

    var body: some View {
        ZStack {
            if onboardingCompleted {
                NavigationStack(path: $path) {
                    HomeView { route in path.append(route) }
                        .backgroundJobBar()
                        .navigationDestination(for: AppRoute.self) { route in
                            destination(for: route)
                                .backgroundJobBar()
                                .onAppear { ActivityLog.opened(route.mode.rawValue) }
                        }
                }
                .tint(DS.Palette.accent)
                .fullScreenCover(isPresented: $showsLaunchPaywall) { launchPaywall }
                .environment(\.goHome, GoHomeAction { path = [] })
                .environment(\.switchMode, SwitchModeAction { path = [$0] })
                .sensoryFeedback(.selection, trigger: path.count)
                .transition(.opacity.combined(with: .scale(scale: 1.04)))
            } else {
                OnboardingView { onboardingCompleted = true }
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
            VaultSetupView(context: request.context ?? String(localized: "First, create a passcode, and the photo goes straight into your vault")) { completed in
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
            path = [AppRoute(mode: mode)]
        }
        // Snackbar tap on a finished scan: its screen.
        .onChange(of: jobs.modeToOpen) { _, mode in
            guard let mode else { return }
            jobs.modeToOpen = nil
            guard onboardingCompleted, path.last?.mode != mode else { return }
            path.append(AppRoute(mode: mode))
        }
        #if DEBUG
        .task { DemoBackgroundJob.startIfRequested() }
        #endif
        // Every launch past onboarding opens with the paywall; the first ends onboarding with it.
        .task {
            guard !ProcessInfo.isPreviewOrTest, PaywallSchedule.shared.claimLaunchPaywall(
                onboardingCompleted: onboardingCompleted,
                isPremium: PremiumAccess.shared.isPremium
            ) else { return }
            // Home settles first, so the sheet rises over it rather than with it.
            try? await Task.sleep(for: .milliseconds(600))
            guard !PremiumAccess.shared.isPremium else { return }
            showsLaunchPaywall = true
        }
        // Days in a row: every return to the app, and midnight while it's open.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            if scenePhase == .active { recordVisit() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { recordVisit() }
            if phase == .background {
                CleanupNotifier.rescheduleInBackground()
                Task { await SwipeGiftNotifier.reschedule() }
                // Leaving the app locks the vault: coming back asks for the code / Face ID again.
                lockVault()
            }
        }
        // Bought Premium: the gift reminders already scheduled are no longer true.
        .onChange(of: PremiumAccess.shared.isPremium) { _, isPremium in
            guard isPremium else { return }
            SwipeGiftNotifier.rescheduleSoon()
        }
        .onChange(of: router.pendingHome) { _, isPending in
            guard isPending, onboardingCompleted else { return }
            path = []
            router.pendingHome = false
        }
        .onChange(of: router.pendingRoute) { _, route in
            guard let route, onboardingCompleted else { return }
            HomeAnalytics.modeOpened(route.mode, from: .notification)
            path = [route]
            router.pendingRoute = nil
        }
    }

    private func recordVisit() {
        guard !ProcessInfo.isPreviewOrTest else { return }
        ActivityLog.seedOnce(
            streak: DailySwipeQuota.photos.streak,
            hiddenInVault: vault.storedCount,
            tournaments: Tournament.shared.records.hall.count
        )
        ActivityLog.visited()
        Achievement.dateShared(.read())
    }

    private func lockVault() {
        VaultLock.shared.lock()
        vault.didLock()
    }

    @ViewBuilder
    private func destination(for route: AppRoute) -> some View {
        switch route.mode {
        case .swipePhotos:
            PhotoSwipeScreen(period: route.period)
        case .swipeVideos:
            VideoSwipeScreen()
        case .compressVideos:
            VideoCompressScreen()
        case .compressPhotos:
            PhotoCompressScreen()
        case .livePhotos:
            PhotoCompressScreen(goal: .removeLive)
        case .similarPhotos:
            SimilarScreen()
        case .junkPhotos:
            JunkScreen()
        case .tournament:
            TournamentScreen()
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
