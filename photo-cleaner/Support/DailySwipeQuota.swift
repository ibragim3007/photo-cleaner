import Foundation
import Observation

/// What collecting today's gift gives: the day's portion and, the very first time,
/// the welcome bonus on top.
struct SwipeGift: Equatable {
    /// The base portion every day.
    let base: Int
    /// What the streak adds today (0 on day 1).
    let streakBonus: Int
    /// The one-time welcome bonus; 0 after the first gift.
    let welcomeBonus: Int
    /// Today's day of the streak, from 1.
    let streakDay: Int
    /// Bonus swipes already in the reserve: not part of the gift, but there to spend today.
    var savedBonus = 0

    /// Today's portion, burns at midnight.
    var daily: Int { base + streakBonus }
    /// Everything the gift adds.
    var total: Int { daily + welcomeBonus }
    var isWelcome: Bool { welcomeBonus > 0 }
    /// Every bonus swipe there is, just given or saved from before.
    var bonus: Int { welcomeBonus + savedBonus }
    /// What the swipe screen counts from once the gift is open.
    var available: Int { daily + bonus }
}

/// Swipes a user has for a mode.
///
/// Photos, free — the swipe economy:
/// - each day brings a **gift** to collect in the app: the day's portion, bigger on every
///   day of a streak (see `SwipeLimits`). Uncollected, it waits until midnight, then it's gone;
/// - the first gift also holds a **welcome bonus**. Bonuses live in a separate **reserve**
///   that never burns; the day's portion is spent first, then the reserve;
/// - one swipe a day keeps the streak going; a day without swipes starts it over;
/// - once both are out, cards stop until tomorrow's gift. Queued deletions can still be
///   checked and applied or dropped.
///
/// Photos, Premium: no swipes to count at all — no gift, no limit, no goal.
///
/// Videos and «Похожие»: no limit — those modes show everything to everyone,
/// and deleting there is Premium's (see `ProGate`).
///
/// Undo gives a swipe back. Stored in UserDefaults under `key.*`; call `rollOverIfNeeded()`
/// when the screen appears or the app comes back, so a new day starts fresh.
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

    /// Swipes made today, from the portion and the reserve together.
    private(set) var used: Int
    private var day: Date
    /// Days in a row with a swipe, ending yesterday. Fixed when the day turns.
    private var streakBeforeToday: Int
    /// The day the gift was collected, and the portion it brought.
    private var collectedDay: Date?
    private var collectedPortion: Int
    /// Bonus swipes that never burn: the welcome bonus, later invites.
    private(set) var reserve: Int
    /// How many of today's swipes came out of the reserve — undo puts them back there.
    private var reserveSpentToday: Int
    /// The day the welcome bonus came, `nil` until the first gift.
    private var welcomeDay: Date?
    /// The day Premium chose to keep swiping past the goal.
    private var continuedDay: Date?

    @ObservationIgnored private let key: String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let limits: SwipeLimits
    @ObservationIgnored private let premium: PremiumAccess
    @ObservationIgnored private let calendar = Calendar.current

    private static let storedSuffixes = [
        "day", "used", "streakBefore", "collectedDay", "collectedPortion",
        "reserve", "reserveSpent", "welcomeDay", "continued",
    ]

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
            for suffix in Self.storedSuffixes {
                defaults.removeObject(forKey: "\(key).\(suffix)")
            }
        }
        #endif
        let today = Calendar.current.startOfDay(for: .now)
        let storedDay = defaults.object(forKey: "\(key).day") as? Date
        day = storedDay ?? today
        used = storedDay == nil ? 0 : max(0, defaults.integer(forKey: "\(key).used"))
        streakBeforeToday = max(0, defaults.integer(forKey: "\(key).streakBefore"))
        collectedDay = defaults.object(forKey: "\(key).collectedDay") as? Date
        collectedPortion = max(0, defaults.integer(forKey: "\(key).collectedPortion"))
        reserve = max(0, defaults.integer(forKey: "\(key).reserve"))
        reserveSpentToday = max(0, defaults.integer(forKey: "\(key).reserveSpent"))
        welcomeDay = defaults.object(forKey: "\(key).welcomeDay") as? Date
        continuedDay = defaults.object(forKey: "\(key).continued") as? Date
        rollOverIfNeeded()
        #if DEBUG
        applyDebugArguments()
        #endif
    }

    // MARK: Portion

    /// Swipes for today in all: a hard limit for free users (portion + reserve).
    /// `Int.max` when there is none — Premium, and the modes without a limit.
    var limit: Int {
        switch kind {
        case .photos:
            isPremium ? .max : portion + reserveSpentToday + reserve
        case .videos, .similarGroups:
            .max
        }
    }

    /// No limit at all today.
    var isUnlimited: Bool { limit == .max }

    var isPremium: Bool { premium.isPremium }

    /// Today's collected portion (0 until the gift is opened).
    var portion: Int { collectedDay == day ? collectedPortion : 0 }

    /// Left of today's portion, not counting the reserve.
    var portionRemaining: Int { max(0, portion - (used - reserveSpentToday)) }

    /// Tomorrow's portion if the streak holds — free photos. Premium: no limit.
    var nextLimit: Int {
        switch kind {
        case .photos: isPremium ? .max : limits.dailyPortion(streakDay: streak + 1)
        case .videos, .similarGroups: .max
        }
    }

    /// Card number to show for today: capped at the limit until Premium keeps going.
    func position(hasCardUp: Bool) -> Int {
        let position = used + (hasCardUp ? 1 : 0)
        return isOpenEnded ? position : min(limit, position)
    }

    /// Today's gift held the welcome bonus.
    var isWelcomeDay: Bool { welcomeDay == day }

    /// Left for today (0 past it).
    var remaining: Int { max(0, limit - used) }

    /// Today's swipes are all used (or, free, the gift isn't opened and the reserve is empty).
    var isGoalReached: Bool { used >= limit }

    /// Premium chose to keep going today: no more stops until tomorrow.
    var isOpenEnded: Bool { isPremium && continuedDay == day }

    /// Cards stop: a free user is out of swipes, or Premium hasn't yet tapped «Продолжить».
    var isPaused: Bool { isGoalReached && !isOpenEnded }

    /// Free user out of swipes until tomorrow — the gift is already opened.
    var isExhausted: Bool { isGoalReached && !isPremium && !canCollectGift }

    /// How many cards may be dealt right now.
    var allowance: Int { isOpenEnded || isUnlimited ? .max : remaining }

    var progress: Double { isUnlimited ? 0 : min(1, Double(used) / Double(max(1, limit))) }

    /// When the next gift arrives.
    var renewsAt: Date {
        calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
    }

    /// Days in a row with at least one swipe, today included once swiped.
    var streak: Int { streakBeforeToday + (used > 0 ? 1 : 0) }

    /// At least one swipe today — enough to keep the streak.
    var hasSwipedToday: Bool { used > 0 }

    /// Today's day of the streak — what today's portion is sized by.
    var streakDay: Int { streakBeforeToday + 1 }

    // MARK: Gift

    /// Free photos: today's gift is waiting to be opened.
    var canCollectGift: Bool { kind == .photos && !isPremium && collectedDay != day }

    /// What opening today's gift would give; `nil` once it's opened (or for Premium).
    var pendingGift: SwipeGift? {
        guard canCollectGift else { return nil }
        return SwipeGift(
            base: limits.freeDaily,
            streakBonus: limits.streakBonus(streakDay: streakDay),
            welcomeBonus: welcomeDay == nil ? limits.welcomeBonus : 0,
            streakDay: streakDay,
            // Reserve swipes made before opening move onto the portion, so they count as saved.
            savedBonus: reserve + reserveSpentToday
        )
    }

    /// Opens today's gift: the portion for today, the welcome bonus into the reserve.
    @discardableResult
    func collectGift() -> SwipeGift? {
        rollOverIfNeeded()
        guard let gift = pendingGift else { return nil }
        collectedDay = day
        collectedPortion = gift.daily
        if gift.isWelcome {
            welcomeDay = day
            reserve += gift.welcomeBonus
        }
        // Swipes taken from the reserve before opening move onto the portion: it's spent first.
        settleReserve()
        save()
        PaywallAnalytics.giftCollected(gift)
        return gift
    }

    /// Adds bonus swipes that never burn — an accepted invite.
    func addBonus(_ count: Int) {
        guard count > 0 else { return }
        reserve += count
        save()
    }

    // MARK: Changes

    /// A confirmed batch of groups counts as one change to the stored quota.
    func consume(_ count: Int = 1) {
        rollOverIfNeeded()
        let amount = min(count, allowance)
        guard amount > 0 else { return }
        used += amount
        settleReserve()
        save()
    }

    /// An undone swipe comes back: to the reserve if that's where it came from.
    func refund() {
        rollOverIfNeeded()
        guard used > 0 else { return }
        used -= 1
        settleReserve()
        save()
    }

    /// Premium: keep swiping past today's goal.
    func continuePastGoal() {
        guard isPremium else { return }
        continuedDay = day
        save()
    }

    /// Starts a fresh day if the date has changed: the portion burns, the streak
    /// carries on only if the last day had a swipe and was yesterday.
    func rollOverIfNeeded() {
        let today = calendar.startOfDay(for: .now)
        guard today != day else { return }
        let isNextDay = calendar.date(byAdding: .day, value: 1, to: day) == today
        streakBeforeToday = used > 0 && isNextDay ? streakBeforeToday + 1 : 0
        day = today
        used = 0
        reserveSpentToday = 0
        save()
    }

    /// Free photos: whatever today's swipes took past the portion comes out of the reserve.
    private func settleReserve() {
        guard kind == .photos, !isPremium else { return }
        let fromReserve = max(0, used - portion)
        reserve = max(0, reserve - (fromReserve - reserveSpentToday))
        reserveSpentToday = fromReserve
    }

    private func save() {
        defaults.set(day, forKey: "\(key).day")
        defaults.set(used, forKey: "\(key).used")
        defaults.set(streakBeforeToday, forKey: "\(key).streakBefore")
        defaults.set(collectedDay, forKey: "\(key).collectedDay")
        defaults.set(collectedPortion, forKey: "\(key).collectedPortion")
        defaults.set(reserve, forKey: "\(key).reserve")
        defaults.set(reserveSpentToday, forKey: "\(key).reserveSpent")
        defaults.set(welcomeDay, forKey: "\(key).welcomeDay")
        defaults.set(continuedDay, forKey: "\(key).continued")
    }

    #if DEBUG
    /// `-swipeStreakDay 7` — today is day 7 of the streak (the gift is re-armed);
    /// `-swipeGiftCollected` — today's gift is already opened;
    /// `-swipeQuotaUsed 149` — that many swipes made today.
    private func applyDebugArguments() {
        guard kind == .photos else { return }
        let arguments = ProcessInfo.processInfo.arguments
        func number(after flag: String) -> Int? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return Int(arguments[index + 1])
        }
        if let streakDay = number(after: "-swipeStreakDay") {
            streakBeforeToday = max(0, streakDay - 1)
            collectedDay = nil
            used = 0
            reserveSpentToday = 0
            welcomeDay = welcomeDay ?? .distantPast
        }
        if arguments.contains("-swipeGiftCollected"), canCollectGift {
            collectGift()
        }
        if let value = number(after: "-swipeQuotaUsed") {
            used = max(0, value)
            settleReserve()
        }
        save()
    }
    #endif
}
