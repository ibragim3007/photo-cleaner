import FirebaseAnalytics
import Foundation
import UserNotifications

/// Links the settings screen opens. Fill them in once the pages are live.
enum AppLinks {
    // TODO: real URLs before release.
    static let privacy: URL? = nil
    static let terms: URL? = nil
    /// App Store ID; with it «Оценить» opens the review page, without it — the system rating sheet.
    static let appStoreID: String? = nil

    /// The App Store's own page with the user's subscriptions, for when its sheet can't open in the app.
    static let subscriptions = URL(string: "https://apps.apple.com/account/subscriptions")

    static var writeReview: URL? {
        appStoreID.flatMap { URL(string: "https://apps.apple.com/app/id\($0)?action=write-review") }
    }

    /// "1.0 (12)".
    static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

/// The app keeps no server account: «Удалить аккаунт» erases everything it stored on
/// this iPhone, the vault included, and starts over from onboarding. Photos and videos
/// in the library stay. `DeleteAccountSheet` asks for the vault's code first.
@MainActor
enum AppAccount {
    static func deleteAll() {
        VaultLibrary.shared.eraseEverything()
        KeptMediaStore.photos.removeAll()
        KeptMediaStore.videos.removeAll()
        SwipeProgressStore.photos.clear()
        SwipeProgressStore.videos.clear()
        LibraryStats.shared.reset()
        SwipeGestures.shared.reset()
        AssetIndex.shared.removeAll()
        PhotoLibraryScan.memo.clear()
        VideoLibrary.memo.clear()
        LibraryStamp.remove("junk")

        let files = FileManager.default
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? files.removeItem(at: support.appending(path: "similar-decisions.json"))
        let caches = files.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        for url in (try? files.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil)) ?? []
        where ["similar-", "junk-", "library-"].contains(where: url.lastPathComponent.hasPrefix) {
            try? files.removeItem(at: url)
        }

        let notifications = UNUserNotificationCenter.current()
        notifications.removeAllPendingNotificationRequests()
        notifications.removeAllDeliveredNotifications()

        Analytics.resetAnalyticsData()

        if let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
        }
        AppAnalytics.shared.reset()
        PremiumAccess.shared.linkAnalytics()
        // Wakes up `@AppStorage` observers: the root view goes back to onboarding.
        UserDefaults.standard.set(false, forKey: OnboardingView.completedKey)
    }
}
