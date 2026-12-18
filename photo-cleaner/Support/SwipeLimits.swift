import Foundation
import Observation
import FirebaseCore
import FirebaseRemoteConfig

/// The free swipe economy's numbers, tuned from Firebase Remote Config without a new build.
///
/// Free users collect a fresh daily portion of photo swipes each day they open the app.
/// Days in a row grow it (tiers replace each other, they don't add up):
///
/// | Day of the streak | Portion            |
/// |-------------------|--------------------|
/// | 1 (or after a gap)| base               |
/// | 2                 | base + day-2 bonus |
/// | 3–6               | base + day-3 bonus |
/// | 7 and on          | base + day-7 bonus |
///
/// The very first gift adds a welcome bonus on top — kept apart from the daily portion,
/// it doesn't burn at midnight.
///
/// Parameters (all integers):
/// - `swipe_limit_free` — the base daily portion (100);
/// - `swipe_welcome_bonus` — the one-time bonus in the first gift (50);
/// - `swipe_streak_bonus_day2`, `swipe_streak_bonus_day3`, `swipe_streak_bonus_day7` — tier bonuses (25, 50, 100);
/// - `swipe_goal_premium` — Premium's daily goal; reaching it celebrates, then swiping goes on.
///
/// The defaults below apply until the first fetch and whenever Firebase is unreachable.
@MainActor
@Observable
final class SwipeLimits {
    static let shared = SwipeLimits()

    private(set) var freeDaily = Defaults.freeDaily
    private(set) var welcomeBonus = Defaults.welcomeBonus
    private(set) var streakBonusDay2 = Defaults.streakBonusDay2
    private(set) var streakBonusDay3 = Defaults.streakBonusDay3
    private(set) var streakBonusDay7 = Defaults.streakBonusDay7
    private(set) var premiumGoal = Defaults.premiumGoal

    enum Defaults {
        static let freeDaily = 100
        static let welcomeBonus = 50
        static let streakBonusDay2 = 25
        static let streakBonusDay3 = 50
        static let streakBonusDay7 = 100
        static let premiumGoal = 100
    }

    private enum Key {
        static let freeDaily = "swipe_limit_free"
        static let welcomeBonus = "swipe_welcome_bonus"
        static let streakBonusDay2 = "swipe_streak_bonus_day2"
        static let streakBonusDay3 = "swipe_streak_bonus_day3"
        static let streakBonusDay7 = "swipe_streak_bonus_day7"
        static let premiumGoal = "swipe_goal_premium"
    }

    /// The streak days where the portion steps up — the ladder the gift shows.
    static let tierDays = [1, 2, 3, 7]

    /// The free portion on a given day of the streak (1 = first day or right after a gap).
    func dailyPortion(streakDay: Int) -> Int {
        freeDaily + streakBonus(streakDay: streakDay)
    }

    /// What the streak adds on that day.
    func streakBonus(streakDay: Int) -> Int {
        switch streakDay {
        case ...1: 0
        case 2: streakBonusDay2
        case 3...6: streakBonusDay3
        default: streakBonusDay7
        }
    }

    /// The biggest daily portion — a 7-day streak.
    var maxDailyPortion: Int { dailyPortion(streakDay: 7) }

    @ObservationIgnored private var didStart = false

    /// Applies the last fetched values right away, then fetches fresh ones in the background.
    /// Call once after `FirebaseApp.configure()`.
    func start() {
        guard !didStart, FirebaseApp.app() != nil else { return }
        didStart = true

        let config = RemoteConfig.remoteConfig()
        let settings = RemoteConfigSettings()
        #if DEBUG
        settings.minimumFetchInterval = 0
        #else
        settings.minimumFetchInterval = 3600
        #endif
        config.configSettings = settings
        config.setDefaults([
            Key.freeDaily: NSNumber(value: Defaults.freeDaily),
            Key.welcomeBonus: NSNumber(value: Defaults.welcomeBonus),
            Key.streakBonusDay2: NSNumber(value: Defaults.streakBonusDay2),
            Key.streakBonusDay3: NSNumber(value: Defaults.streakBonusDay3),
            Key.streakBonusDay7: NSNumber(value: Defaults.streakBonusDay7),
            Key.premiumGoal: NSNumber(value: Defaults.premiumGoal),
        ])
        apply(config)

        Task {
            _ = try? await config.fetchAndActivate()
            apply(config)
        }
    }

    private func apply(_ config: RemoteConfig) {
        // Guard against a typo in the console turning the app off: keep numbers sane,
        // and the tiers climbing.
        func value(_ key: String, _ range: ClosedRange<Int>) -> Int {
            min(max(config.configValue(forKey: key).numberValue.intValue, range.lowerBound), range.upperBound)
        }
        let free = value(Key.freeDaily, 5...10_000)
        let welcome = value(Key.welcomeBonus, 0...10_000)
        let day2 = value(Key.streakBonusDay2, 0...10_000)
        let day3 = value(Key.streakBonusDay3, day2...10_000)
        let day7 = value(Key.streakBonusDay7, day3...10_000)
        let goal = value(Key.premiumGoal, 10...10_000)
        if freeDaily != free { freeDaily = free }
        if welcomeBonus != welcome { welcomeBonus = welcome }
        if streakBonusDay2 != day2 { streakBonusDay2 = day2 }
        if streakBonusDay3 != day3 { streakBonusDay3 = day3 }
        if streakBonusDay7 != day7 { streakBonusDay7 = day7 }
        if premiumGoal != goal { premiumGoal = goal }
    }
}
