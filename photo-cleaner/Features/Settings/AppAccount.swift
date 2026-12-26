import FirebaseAnalytics
import Foundation
import UIKit
import UserNotifications

/// Links the settings screen and the paywalls open.
enum AppLinks {
    // Their texts are also in `docs/`.
    static let privacy = URL(string: "https://caring-nyala-cfa.notion.site/CleanMe-Privacy-Policy-4407a5398e0c80c19338ef35bc41e485")
    static let terms = URL(string: "https://caring-nyala-cfa.notion.site/CleanMe-Terms-of-Use-4407a5398e0c8046995de52577ba697f")
    /// Apple's standard license agreement, which the App Store applies unless App Store Connect has another.
    static let eula = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
    /// Where «Написать в поддержку» sends mail. `docs/` names the same address.
    static let supportEmail = "contact@indare.app"
    /// App Store ID; with it «Оценить» opens the review page, without it — the system rating sheet.
    static let appStoreID: String? = nil

    /// The App Store's own page with the user's subscriptions, for when its sheet can't open in the app.
    static let subscriptions = URL(string: "https://apps.apple.com/account/subscriptions")

    static var writeReview: URL? {
        appStoreID.flatMap { URL(string: "https://apps.apple.com/app/id\($0)?action=write-review") }
    }

    /// A new letter to `email` that already says which app version and system it's about, and
    /// the customer's RevenueCat ID, to find their purchases by. Without an ID, that line is left out.
    static func supportMail(to email: String, version: String, system: String, revenueCatID: String?) -> URL? {
        var details = "CleanMe \(version) · iOS \(system)"
        if let revenueCatID { details += "\nRevenueCat ID: \(revenueCatID)" }
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = email
        parts.queryItems = [
            URLQueryItem(name: "subject", value: "CleanMe"),
            URLQueryItem(name: "body", value: "\n\n\n\(details)"),
        ]
        return parts.url
    }

    @MainActor static func supportMail(to email: String) -> URL? {
        supportMail(
            to: email,
            version: version,
            system: UIDevice.current.systemVersion,
            revenueCatID: PremiumAccess.shared.revenueCatID
        )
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
        SharedActivity.reset()
        KeptMediaStore.photos.removeAll()
        KeptMediaStore.videos.removeAll()
        SwipeProgressStore.photos.clear()
        SwipeProgressStore.videos.clear()
        SwipeUpNext.shared.clear()
        Tournament.shared.reset()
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
