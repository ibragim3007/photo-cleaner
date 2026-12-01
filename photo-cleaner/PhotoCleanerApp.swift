import FirebaseCore
import SwiftUI

@main
struct PhotoCleanerApp: App {
    init() {
        FirebaseApp.configure()
        NotificationRouter.shared.install()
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
