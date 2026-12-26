import Foundation
import Testing
@testable import photo_cleaner

/// The statistics screen: what gets recorded. The achievements are in `AchievementTests`.
@MainActor
struct CleanupStatsTests {
    private static func defaults() -> UserDefaults {
        let name = "CleanupStatsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        defaults.set(true, forKey: OnboardingView.completedKey)
        return defaults
    }

    private static func date(_ year: Int, _ month: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: 15))!
    }

    @Test func addsUpBySourceAndMonth() {
        let defaults = Self.defaults()
        CleanupProgress.record(300, files: 4, in: defaults, now: Self.date(2025, 12))
        CleanupProgress.record(500, source: .compression, in: defaults, now: Self.date(2026, 1))
        CleanupProgress.record(200, files: 1, in: defaults, now: Self.date(2026, 1))
        CleanupProgress.record(0, files: 9, in: defaults, now: Self.date(2026, 1))

        let stats = CleanupStats.read(from: defaults)
        #expect(stats == CleanupStats(
            freed: 1000, cleanups: 3, deletedFiles: 5, compressionSaved: 500, biggest: 500,
            months: [.init(year: 2026, month: 1, bytes: 700), .init(year: 2025, month: 12, bytes: 300)]
        ))
    }

    @Test func datesEachAchievementOnce() {
        let defaults = Self.defaults()
        let (first, second) = (Self.date(2026, 3), Self.date(2026, 5))
        CleanupProgress.record(600_000_000, in: defaults, now: first)
        CleanupProgress.record(600_000_000, in: defaults, now: second)
        #expect(Achievement.feather.date(in: defaults) == first)
        #expect(Achievement.plane.date(in: defaults) == first)
        #expect(Achievement.kite.date(in: defaults) == second)
        #expect(Achievement.balloon.date(in: defaults) == nil)
    }
}
