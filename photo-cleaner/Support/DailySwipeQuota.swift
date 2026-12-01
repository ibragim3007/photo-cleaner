import Foundation
import Observation

/// A daily portion of swipes, renewed at local midnight.
///
/// - Free: the portion is a hard limit — once it's swiped, cards stop until tomorrow.
/// - Premium: the portion is a goal — reaching it celebrates, then «Продолжить» lifts it for the day.
///
/// The size comes from `SwipeLimits` (Remote Config); the install day gets a bigger one.
/// Undo gives a swipe back. Finishing the whole portion on consecutive days grows a streak.
///
/// Stored in UserDefaults under `key.*`; call `rollOverIfNeeded()` when the screen
/// appears or the app comes back, so a new day starts with a fresh portion.
@MainActor
@Observable
final class DailySwipeQuota {
    static let photos = DailySwipeQuota(key: "swipeQuota.photos")

    /// Swipes made today.
    private(set) var used: Int
    private var day: Date
    private var streakCount: Int
    private var lastCompletedDay: Date?
    /// The day Premium chose to keep swiping past the goal.
    private var continuedDay: Date?
    /// The first day this quota was used — it gets the bigger welcome portion.
    private let firstDay: Date

    @ObservationIgnored private let key: String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let limits: SwipeLimits
    @ObservationIgnored private let premium: PremiumAccess
    @ObservationIgnored private let calendar = Calendar.current

    init(
        key: String,
        limits: SwipeLimits = .shared,
        premium: PremiumAccess = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.key = key
        self.limits = limits
        self.premium = premium
        self.defaults = defaults
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetSwipeQuota") {
            for suffix in ["day", "used", "streak", "completed", "continued", "firstDay"] {
                defaults.removeObject(forKey: "\(key).\(suffix)")
            }
        }
        #endif
        let today = Calendar.current.startOfDay(for: .now)
        let storedDay = defaults.object(forKey: "\(key).day") as? Date
        day = storedDay ?? today
        used = storedDay == nil ? 0 : max(0, defaults.integer(forKey: "\(key).used"))
        streakCount = defaults.integer(forKey: "\(key).streak")
        lastCompletedDay = defaults.object(forKey: "\(key).completed") as? Date
        continuedDay = defaults.object(forKey: "\(key).continued") as? Date
        if let stored = defaults.object(forKey: "\(key).firstDay") as? Date {
            firstDay = stored
        } else {
            firstDay = today
            defaults.set(today, forKey: "\(key).firstDay")
        }
        rollOverIfNeeded()
        #if DEBUG
        // `-swipeQuotaUsed 149` starts today one swipe short of the 150 welcome portion.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-swipeQuotaUsed"),
           index + 1 < arguments.count, let value = Int(arguments[index + 1]) {
            used = max(0, value)
            save()
        }
        #endif
    }

    // MARK: Portion

    /// Today's portion: a hard limit for free users, a goal for Premium.
    var limit: Int {
        let base = isPremium ? limits.premiumGoal : limits.freeDaily
        return isWelcomeDay ? max(base, limits.firstDay) : base
    }

    var isPremium: Bool { premium.isPremium }

    /// Tomorrow's portion — the welcome bonus is gone by then.
    var nextLimit: Int { isPremium ? limits.premiumGoal : limits.freeDaily }

    /// Card number to show for today: capped at the portion until Premium keeps going.
    func position(hasCardUp: Bool) -> Int {
        let position = used + (hasCardUp ? 1 : 0)
        return isOpenEnded ? position : min(limit, position)
    }

    /// The install day, with the bigger welcome portion.
    var isWelcomeDay: Bool { day == firstDay }

    /// Left of today's portion (0 past it).
    var remaining: Int { max(0, limit - used) }

    /// Today's portion is swiped.
    var isGoalReached: Bool { used >= limit }

    /// Premium chose to keep going today: no more stops until tomorrow.
    var isOpenEnded: Bool { isPremium && continuedDay == day }

    /// Cards stop: a free user is out of swipes, or Premium hasn't yet tapped «Продолжить».
    var isPaused: Bool { isGoalReached && !isOpenEnded }

    /// Free user out of swipes until tomorrow.
    var isExhausted: Bool { isGoalReached && !isPremium }

    /// How many cards may be dealt right now.
    var allowance: Int { isOpenEnded ? .max : remaining }

    var progress: Double { min(1, Double(used) / Double(max(1, limit))) }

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

    // MARK: Changes

    func consume() {
        rollOverIfNeeded()
        guard allowance > 0 else { return }
        used += 1
        if used >= limit { completeDay() }
        save()
    }

    /// An undone swipe comes back to today's portion.
    func refund() {
        rollOverIfNeeded()
        guard used > 0 else { return }
        used -= 1
        save()
    }

    /// Premium: keep swiping past today's goal.
    func continuePastGoal() {
        guard isPremium else { return }
        continuedDay = day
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
        defaults.set(continuedDay, forKey: "\(key).continued")
    }
}
