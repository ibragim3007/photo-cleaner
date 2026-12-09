import UIKit
import UserNotifications

/// Keeps a long on-device job (compressing photos or videos) going as well as iOS allows.
///
/// While it runs the screen stays on, and the app asks for the extra background time iOS gives
/// after it is swiped away. When that time is about to run out, a local notification asks the
/// person to come back — iOS pauses the app right after, and the job waits until it is opened.
@MainActor
final class ForegroundWork {
    private static let reminderID = "foreground-work.reminder"

    private let name: String
    private var taskID = UIBackgroundTaskIdentifier.invalid
    private var reminder: (title: String, body: String)?

    init(name: String) {
        self.name = name
    }

    /// Starts guarding the job. `reminderTitle` is the notification shown if iOS is about to pause it.
    func begin(reminderTitle: String) {
        end()
        reminder = (reminderTitle, "Свёрнутые приложения iOS ставит на паузу. Откройте приложение, чтобы закончить")
        UIApplication.shared.isIdleTimerDisabled = true
        taskID = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            // Called on the main thread a few seconds before iOS suspends the app.
            MainActor.assumeIsolated { self?.expire() }
        }
    }

    /// The job is over (finished, cancelled or failed).
    func end() {
        UIApplication.shared.isIdleTimerDisabled = false
        reminder = nil
        Self.clearReminder()
        endBackgroundTask()
    }

    /// Drops a reminder that is no longer true — the person is back in the app.
    static func clearReminder() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [reminderID])
        center.removeDeliveredNotifications(withIdentifiers: [reminderID])
    }

    private func expire() {
        if let reminder {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            // No trigger: delivered right away. Fails silently without notification permission.
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: Self.reminderID, content: content, trigger: nil)
            )
        }
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard taskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(taskID)
        taskID = .invalid
    }
}
