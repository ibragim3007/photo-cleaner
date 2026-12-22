import FirebaseCore
import SwiftUI

@main
struct PhotoCleanerApp: App {
    init() {
        FirebaseApp.configure()
        AppAnalytics.shared.start()
        // RevenueCat: the Premium entitlement and the paywall's plans.
        PremiumAccess.shared.start()
        if !ProcessInfo.isPreviewOrTest { PaywallSchedule.shared.recordLaunch() }
        SwipeLimits.shared.start()
        NotificationRouter.shared.install()
        // Plain copies from the last run (shares, videos) never outlive it.
        VaultStore.clearScratch()
        SwipeSharer.clearLeftovers()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetOnboarding") {
            UserDefaults.standard.removeObject(forKey: OnboardingView.completedKey)
            OnboardingProgress().clear()
        }
        if ProcessInfo.processInfo.arguments.contains("-resetSwipeGuide") {
            SwipeGuideKind.resetAll()
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
        }
    }
}
