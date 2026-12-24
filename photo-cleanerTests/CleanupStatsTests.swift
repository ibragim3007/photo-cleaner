import Foundation
import Testing
@testable import photo_cleaner

/// The statistics screen: what gets recorded, and when achievements open.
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

    @Test func opensAtTheThreshold() {
        #expect(Achievement.unlocked(at: 99_999_999).isEmpty)
        #expect(Achievement.unlocked(at: 100_000_000) == [.feather])
        #expect(Achievement.next(after: 100_000_000) == .plane)
        #expect(Achievement.unlocked(at: 250_000_000_000).count == 10)
        #expect(Achievement.next(after: 250_000_000_000) == nil)
        #expect(Achievement.allCases.map(\.bytes) == Achievement.allCases.map(\.bytes).sorted())
    }

    @Test func datesEachAchievementOnce() {
        let defaults = Self.defaults()
        let (first, second) = (Self.date(2026, 3), Self.date(2026, 5))
        CleanupProgress.record(600_000_000, in: defaults, now: first)
        CleanupProgress.record(600_000_000, in: defaults, now: second)
        #expect(CleanupStats.date(of: .feather, in: defaults) == first)
        #expect(CleanupStats.date(of: .plane, in: defaults) == first)
        #expect(CleanupStats.date(of: .kite, in: defaults) == second)
        #expect(CleanupStats.date(of: .balloon, in: defaults) == nil)
    }
}
