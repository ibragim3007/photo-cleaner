import FirebaseCore
import SwiftUI

@main
struct PhotoCleanerApp: App {
    init() {
        FirebaseApp.configure()
        SwipeLimits.shared.start()
        NotificationRouter.shared.install()
        // Plain copies from the last run (shares, videos) never outlive it.
        VaultStore.clearScratch()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetOnboarding") {
            UserDefaults.standard.removeObject(forKey: OnboardingView.completedKey)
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
