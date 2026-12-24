import Observation
import Photos
import UIKit
import UserNotifications

/// Plans the next useful local notifications from the library's real numbers.
///
/// Runs whenever the app goes to the background: the pending reminders are replaced
/// with fresh ones, so opening the app always resets the clock and nothing goes stale.
enum CleanupNotifier {
    private static let prefix = "cleanup."
    /// `userInfo["deck"]` of the reminder that opens the old screenshots.
    nonisolated static let oldScreenshotsDeck = "oldScreenshots"

    /// Measures the library (off the main thread) and returns the tips worth sending.
    static func currentTips(limit: Int = 2) async -> [CleanupTip] {
        var digest = await LibraryMeasurements.shared.digest()
        digest.storage = DeviceStorage.current()
        return CleanupTip.make(from: digest, deleted: RecentlyDeletedLedger.pending(), limit: limit)
    }

    static func reschedule() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return }

        let tips = await currentTips()

        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })

        for tip in tips {
            let content = UNMutableNotificationContent()
            content.title = tip.title
            content.body = tip.body
            content.sound = .default
            if let mode = tip.mode {
                content.userInfo = ["mode": mode.rawValue]
                if tip.kind == .screenshots { content.userInfo["deck"] = Self.oldScreenshotsDeck }
            }

            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: tip.fireDate)
            let request = UNNotificationRequest(
                identifier: prefix + tip.kind.rawValue,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            )
            try? await center.add(request)

            if tip.kind == .recentlyDeleted, let deleted = RecentlyDeletedLedger.pending() {
                RecentlyDeletedLedger.noteScheduled(coversUpTo: deleted.latest, fireDate: tip.fireDate)
            }
        }
    }

    /// Background-safe wrapper: asks iOS for a few extra seconds to finish measuring.
    static func rescheduleInBackground() {
        let task = BackgroundTask()
        task.begin()
        Task {
            await reschedule()
            task.end()
        }
    }
}

/// Holds a background task id so both the expiration handler and the work can end it once.
private final class BackgroundTask {
    private var id = UIBackgroundTaskIdentifier.invalid

    func begin() {
        id = UIApplication.shared.beginBackgroundTask(withName: "cleanup-notifications") { [weak self] in
            self?.end()
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Opens the screen a notification points to.
@Observable
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    /// Set when the user taps a notification; the root view consumes it.
    var pendingRoute: AppRoute?
    /// A gift reminder was tapped: back to Home, where the gift is.
    var pendingHome = false

    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        if userInfo["route"] as? String == "gift" {
            await MainActor.run { pendingHome = true }
            return
        }
        guard let raw = userInfo["mode"] as? String,
              let mode = AppMode(rawValue: raw) else { return }
        let opensOldScreenshots = userInfo["deck"] as? String == CleanupNotifier.oldScreenshotsDeck
        await MainActor.run {
            pendingRoute = AppRoute(mode: mode, period: opensOldScreenshots ? .oldScreenshots : nil)
        }
    }

    /// The app is open — the user is already cleaning, no banner needed.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        []
    }
}
