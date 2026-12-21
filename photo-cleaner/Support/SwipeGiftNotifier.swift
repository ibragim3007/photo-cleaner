import Foundation
import UserNotifications

/// Reminds free users that a new gift of swipes is waiting — the reason to come back daily.
///
/// - **this morning, 10:00** — if the app was last opened past midnight and the gift is still closed;
/// - **Tomorrow, 10:00** — the next gift, sized by the streak it would continue;
/// - **the day after, 10:00** — a softer nudge, in case tomorrow was missed;
/// - **today, 19:00** — only with a streak at stake and no swipe yet today;
/// - **every evening, 21:00** (today, tomorrow, the day after) — the day's gift is still
///   closed and burns at midnight. Today it takes the place of the streak reminder.
///
/// Times are the iPhone's own wall clock, so they follow the user's time zone; the text is
/// in the app's language at the moment of scheduling.
///
/// Replaced every time the app goes to the background or a gift is opened, so they always
/// match the real numbers. Tapping one opens Home, where the gift is.
@MainActor
enum SwipeGiftNotifier {
    private static let prefix = "swipeGift."
    static let route = "gift"
    private static let morningHour = 10
    private static let eveningHour = 19
    /// The day's last call for an unopened gift.
    private static let lastCallHour = 21

    /// After a gift is opened: the reminders move on to tomorrow.
    static func rescheduleSoon() {
        Task { await reschedule() }
    }

    static func reschedule() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })

        let settings = await center.notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return }

        let quota = DailySwipeQuota.photos
        quota.rollOverIfNeeded()
        guard !quota.isPremium else { return }

        let limits = SwipeLimits.shared
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let swipedToday = quota.hasSwipedToday

        // Today's gift still closed (the app was opened past midnight): this morning too.
        if let gift = quota.pendingGift, let date = at(morningHour, on: today), date > .now {
            await add("today", title: String(localized: "🎁 \(gift.daily) swipes for today"), body: String(localized: "Your gift is waiting. Open it in CleanMe"), at: date, center: center)
        }

        // Tomorrow: the streak goes on only if today had a swipe.
        let tomorrowDay = swipedToday ? quota.streak + 1 : 1
        let tomorrowPortion = limits.dailyPortion(streakDay: tomorrowDay)
        if let date = calendar.date(byAdding: .day, value: 1, to: today).flatMap({ at(morningHour, on: $0) }) {
            let title = tomorrowDay > 1 ? String(localized: "🔥 Day \(tomorrowDay): \(tomorrowPortion) swipes") : String(localized: "🎁 \(tomorrowPortion) swipes for today")
            let body = tomorrowDay > 1
                ? String(localized: "Your streak is growing and a gift is waiting. Open it in CleanMe")
                : String(localized: "A new gift is waiting. Open it and tidy up your library")
            await add("tomorrow", title: title, body: body, at: date, center: center)
        }

        if let date = calendar.date(byAdding: .day, value: 2, to: today).flatMap({ at(morningHour, on: $0) }) {
            await add(
                "dayAfter",
                title: String(localized: "🎁 Your swipes are waiting"),
                body: String(localized: "\(limits.freeDaily) swipes for today. Open your gift and keep sorting"),
                at: date,
                center: center
            )
        }

        // Tonight: today's gift is still closed — open it before it burns at midnight.
        if let gift = quota.pendingGift, let date = at(lastCallHour, on: today), date > .now {
            await addLastCall("lastCall.today", swipes: gift.total, at: date, center: center)
        }
        // Tomorrow and the day after: if the app isn't opened, that day's gift stays closed.
        // Opening a gift reschedules, so a reminder never outlives the gift it's about.
        if let date = calendar.date(byAdding: .day, value: 1, to: today).flatMap({ at(lastCallHour, on: $0) }) {
            await addLastCall("lastCall.tomorrow", swipes: tomorrowPortion, at: date, center: center)
        }
        if let date = calendar.date(byAdding: .day, value: 2, to: today).flatMap({ at(lastCallHour, on: $0) }) {
            await addLastCall("lastCall.dayAfter", swipes: limits.freeDaily, at: date, center: center)
        }

        // Tonight: a streak is at stake and nothing was swiped yet today — unless the
        // gift reminder above already calls the user back.
        if quota.pendingGift == nil, !swipedToday, quota.streakDay > 1, let date = at(eveningHour, on: today), date > .now {
            let streak = quota.streakDay - 1
            let next = limits.dailyPortion(streakDay: quota.streakDay + 1)
            await add(
                "evening",
                title: String(localized: "🔥 Your \(streak)-day streak ends at midnight"),
                body: String(localized: "One swipe, and tomorrow you'll get \(next) swipes"),
                at: date,
                center: center
            )
        }
    }

    private static func addLastCall(_ id: String, swipes: Int, at date: Date, center: UNUserNotificationCenter) async {
        await add(
            id,
            title: String(localized: "🎁 \(swipes) swipes are waiting in your gift"),
            body: String(localized: "Hurry and open it before midnight, or it's gone"),
            at: date,
            center: center
        )
    }

    private static func at(_ hour: Int, on day: Date) -> Date? {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day)
    }

    private static func add(_ id: String, title: String, body: String, at date: Date, center: UNUserNotificationCenter) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["route": route]
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let request = UNNotificationRequest(
            identifier: prefix + id,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        )
        try? await center.add(request)
    }
}
