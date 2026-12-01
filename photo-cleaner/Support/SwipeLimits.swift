import Foundation
import Observation
import FirebaseCore
import FirebaseRemoteConfig

/// Daily swipe numbers, tuned from Firebase Remote Config without a new build.
///
/// Parameters (all integers):
/// - `swipe_limit_free` — free users' daily portion, a hard limit;
/// - `swipe_limit_first_day` — the portion on the install day, so the first session
///   gets far enough to show what the app does before the limit hits;
/// - `swipe_goal_premium` — Premium's daily goal; reaching it celebrates, then swiping goes on;
/// - `swipe_limit_free_video` — free users' daily videos in «Свайп видео» (Premium has no limit there);
/// - `similar_free_groups` — groups a free user can open and clean a day in «Похожие».
///
/// The defaults below apply until the first fetch and whenever Firebase is unreachable.
@MainActor
@Observable
final class SwipeLimits {
    static let shared = SwipeLimits()

    private(set) var freeDaily = Defaults.freeDaily
    private(set) var firstDay = Defaults.firstDay
    private(set) var premiumGoal = Defaults.premiumGoal
    private(set) var freeVideoDaily = Defaults.freeVideoDaily
    private(set) var freeSimilarGroups = Defaults.freeSimilarGroups

    enum Defaults {
        static let freeDaily = 50
        static let firstDay = 150
        static let premiumGoal = 100
        static let freeVideoDaily = 10
        static let freeSimilarGroups = 5
    }

    private enum Key {
        static let freeDaily = "swipe_limit_free"
        static let firstDay = "swipe_limit_first_day"
        static let premiumGoal = "swipe_goal_premium"
        static let freeVideoDaily = "swipe_limit_free_video"
        static let freeSimilarGroups = "similar_free_groups"
    }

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
            Key.firstDay: NSNumber(value: Defaults.firstDay),
            Key.premiumGoal: NSNumber(value: Defaults.premiumGoal),
            Key.freeVideoDaily: NSNumber(value: Defaults.freeVideoDaily),
            Key.freeSimilarGroups: NSNumber(value: Defaults.freeSimilarGroups),
        ])
        apply(config)

        Task {
            _ = try? await config.fetchAndActivate()
            apply(config)
        }
    }

    private func apply(_ config: RemoteConfig) {
        // Guard against a typo in the console turning the app off: keep numbers sane.
        let free = clamp(config.configValue(forKey: Key.freeDaily).numberValue.intValue, 5...10_000)
        let first = clamp(config.configValue(forKey: Key.firstDay).numberValue.intValue, free...10_000)
        let goal = clamp(config.configValue(forKey: Key.premiumGoal).numberValue.intValue, 10...10_000)
        if freeDaily != free { freeDaily = free }
        if firstDay != first { firstDay = first }
        let video = clamp(config.configValue(forKey: Key.freeVideoDaily).numberValue.intValue, 1...10_000)
        if premiumGoal != goal { premiumGoal = goal }
        if freeVideoDaily != video { freeVideoDaily = video }
        let groups = clamp(config.configValue(forKey: Key.freeSimilarGroups).numberValue.intValue, 1...10_000)
        if freeSimilarGroups != groups { freeSimilarGroups = groups }
    }

    private func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
