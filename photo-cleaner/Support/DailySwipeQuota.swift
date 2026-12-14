import Foundation
import Observation

/// A daily portion of swipes, renewed at local midnight.
///
/// Photos:
/// - Free: the portion is a hard limit — once it's swiped, cards stop until tomorrow.
///   The install day gets a bigger one.
/// - Premium: the portion is a goal — reaching it celebrates, then «Продолжить» lifts it for the day.
///
/// Videos and «Похожие» groups: a hard limit for free users; Premium has none.
///
/// Sizes come from `SwipeLimits` (Remote Config).
/// Undo gives a swipe back. Finishing the whole portion on consecutive days grows a streak.
///
/// Stored in UserDefaults under `key.*`; call `rollOverIfNeeded()` when the screen
/// appears or the app comes back, so a new day starts with a fresh portion.
@MainActor
@Observable
final class DailySwipeQuota {
    enum Kind {
        case photos, videos
        /// Groups cleaned (deleted from or kept) in «Похожие».
        case similarGroups
    }

    static let photos = DailySwipeQuota(key: "swipeQuota.photos", kind: .photos)
    static let videos = DailySwipeQuota(key: "swipeQuota.videos", kind: .videos)
    static let similarGroups = DailySwipeQuota(key: "quota.similarGroups", kind: .similarGroups)

    let kind: Kind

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
        kind: Kind,
        limits: SwipeLimits = .shared,
        premium: PremiumAccess = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.key = key
        self.kind = kind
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
        // `-swipeQuotaUsed 149` starts today one swipe short of the 150 welcome photo portion;
        // `-videoQuotaUsed 9` — one video short of the free 10.
        let arguments = ProcessInfo.processInfo.arguments
        // `-similarQuotaUsed 4` — one group short of the free 5 in «Похожие».
        let flag = switch kind {
        case .photos: "-swipeQuotaUsed"
        case .videos: "-videoQuotaUsed"
        case .similarGroups: "-similarQuotaUsed"
        }
        if let index = arguments.firstIndex(of: flag),
           index + 1 < arguments.count, let value = Int(arguments[index + 1]) {
            used = max(0, value)
            save()
        }
        #endif
    }

    // MARK: Portion

    /// Today's portion: a hard limit for free users, a goal for Premium (photos).
    /// `Int.max` when there is none — Premium videos.
    var limit: Int {
        switch kind {
        case .photos:
            let base = isPremium ? limits.premiumGoal : limits.freeDaily
            return isWelcomeDay ? max(base, limits.firstDay) : base
        case .videos:
            return isPremium ? .max : limits.freeVideoDaily
        case .similarGroups:
            return isPremium ? .max : limits.freeSimilarGroups
        }
    }

    /// No portion at all today.
    var isUnlimited: Bool { limit == .max }

    var isPremium: Bool { premium.isPremium }

    /// Tomorrow's portion — the welcome bonus is gone by then.
    var nextLimit: Int {
        switch kind {
        case .photos: isPremium ? limits.premiumGoal : limits.freeDaily
        case .videos: isPremium ? .max : limits.freeVideoDaily
        case .similarGroups: isPremium ? .max : limits.freeSimilarGroups
        }
    }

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
    var allowance: Int { isOpenEnded || isUnlimited ? .max : remaining }

    var progress: Double { isUnlimited ? 0 : min(1, Double(used) / Double(max(1, limit))) }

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

    /// A confirmed batch of groups counts as one change to the stored quota.
    func consume(_ count: Int = 1) {
        rollOverIfNeeded()
        let amount = min(count, allowance)
        guard amount > 0 else { return }
        used += amount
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
