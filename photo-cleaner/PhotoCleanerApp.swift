import SwiftUI

@main
struct PhotoCleanerApp: App {
    init() {
        NotificationRouter.shared.install()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetOnboarding") {
            UserDefaults.standard.removeObject(forKey: OnboardingView.completedKey)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
        }
    }
}
