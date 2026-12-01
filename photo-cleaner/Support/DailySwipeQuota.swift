import Foundation
import Observation

/// A daily portion of swipes: at most `limit` cards a day, renewed at local midnight.
/// Undo gives a swipe back. Finishing the whole portion on consecutive days grows a streak.
///
/// Stored in UserDefaults under `key.*`; call `rollOverIfNeeded()` when the screen
/// appears or the app comes back, so a new day starts with a fresh portion.
@MainActor
@Observable
final class DailySwipeQuota {
    static let photos = DailySwipeQuota(key: "swipeQuota.photos", limit: 50)

    let limit: Int
    /// Swipes made today.
    private(set) var used: Int
    private var day: Date
    private var streakCount: Int
    private var lastCompletedDay: Date?

    @ObservationIgnored private let key: String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let calendar = Calendar.current

    init(key: String, limit: Int, defaults: UserDefaults = .standard) {
        self.key = key
        self.limit = limit
        self.defaults = defaults
        let today = Calendar.current.startOfDay(for: .now)
        let storedDay = defaults.object(forKey: "\(key).day") as? Date
        day = storedDay ?? today
        used = storedDay == nil ? 0 : min(limit, max(0, defaults.integer(forKey: "\(key).used")))
        streakCount = defaults.integer(forKey: "\(key).streak")
        lastCompletedDay = defaults.object(forKey: "\(key).completed") as? Date
        rollOverIfNeeded()
    }

    var remaining: Int { max(0, limit - used) }
    var isExhausted: Bool { used >= limit }
    var progress: Double { Double(used) / Double(max(1, limit)) }

    /// When the next portion arrives.
    var renewsAt: Date {
        calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
    }

    /// Days in a row with the whole portion swiped; 0 once a day was missed.
    var streak: Int {
        guard let lastCompletedDay else { return 0 }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        return lastCompletedDay >= yesterday ? streakCount : 0
    }

    func consume() {
        rollOverIfNeeded()
        guard used < limit else { return }
        used += 1
        if used == limit { completeDay() }
        save()
    }

    /// An undone swipe comes back to today's portion.
    func refund() {
        rollOverIfNeeded()
        guard used > 0 else { return }
        used -= 1
        save()
    }

    /// Starts a fresh portion if the day has changed since the last swipe.
    func rollOverIfNeeded() {
        let today = calendar.startOfDay(for: .now)
        guard today != day else { return }
        day = today
        used = 0
        save()
    }

    private func completeDay() {
        guard lastCompletedDay != day else { return }
        streakCount = streak + 1
        lastCompletedDay = day
    }

    private func save() {
        defaults.set(day, forKey: "\(key).day")
        defaults.set(used, forKey: "\(key).used")
        defaults.set(streakCount, forKey: "\(key).streak")
        defaults.set(lastCompletedDay, forKey: "\(key).completed")
    }
}
