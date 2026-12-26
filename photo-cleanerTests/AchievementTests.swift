import Foundation
import Testing
import UIKit
@testable import photo_cleaner

/// What each achievement counts, when it opens, and that it has a badge and Russian words.
@MainActor
struct AchievementTests {
    private static func defaults() -> UserDefaults {
        let name = "AchievementTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private static let calendar = Calendar.current

    private static func day(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }

    private static func unlocked(_ defaults: UserDefaults, _ track: Achievement.Track, shared: UserDefaults? = nil) -> [Achievement] {
        let progress = AchievementProgress.read(from: defaults, shared: shared ?? defaults)
        return Achievement.all(in: track).filter(progress.isUnlocked)
    }

    // MARK: Steps

    @Test func stepsGoUpAlongEachTrack() {
        for track in Achievement.Track.allCases {
            let goals = Achievement.all(in: track).map(\.goal)
            #expect(!goals.isEmpty)
            #expect(goals == Array(Set(goals)).sorted())
        }
        #expect(Achievement.mosaic.goal == Int64(AppMode.allCases.count))
    }

    @Test func everyAchievementIsInOneSection() {
        let shown = AchievementSection.allCases.flatMap(\.achievements)
        #expect(shown.count == Achievement.allCases.count)
        #expect(Set(shown).count == shown.count)
    }

    @Test func opensAtTheThreshold() {
        func progress(_ bytes: Int64) -> AchievementProgress { AchievementProgress(values: [.space: bytes]) }
        #expect(!progress(99_999_999).isUnlocked(.feather))
        #expect(progress(100_000_000).isUnlocked(.feather))
        #expect(progress(100_000_000).next(in: .space) == .plane)
        #expect(progress(250_000_000_000).next(in: .space) == nil)
    }

    @Test func suggestsTheClosestOne() {
        let all = Achievement.allCases
        #expect(AchievementProgress().nearest(among: all) == .feather)
        let progress = AchievementProgress(values: [.space: 10_000_000, .albums: 7, .vault: 9])
        #expect(progress.nearest(among: all) == .padlock)
        let withoutVault = AchievementSection.shown(isVaultHidden: true).flatMap(\.achievements)
        #expect(progress.nearest(among: withoutVault) == .stack)
    }

    // MARK: Days in a row

    @Test func streakGrowsOncePerDayAndStaysEarned() {
        let defaults = Self.defaults()
        ActivityLog.visited(in: defaults, now: Self.day(1, hour: 23))
        ActivityLog.visited(in: defaults, now: Self.day(2, hour: 0))
        ActivityLog.visited(in: defaults, now: Self.day(2, hour: 22))
        #expect(ActivityLog.streak(in: defaults) == 2)
        #expect(Self.unlocked(defaults, .streak).isEmpty)
        ActivityLog.visited(in: defaults, now: Self.day(3))
        #expect(Self.unlocked(defaults, .streak) == [.spark])
        #expect(Achievement.spark.date(in: defaults) == Self.day(3))

        // Two days missed: back to the first day, the badge stays.
        ActivityLog.visited(in: defaults, now: Self.day(6))
        #expect(ActivityLog.streak(in: defaults) == 1)
        #expect(ActivityLog.bestStreak(in: defaults) == 3)
        #expect(Self.unlocked(defaults, .streak) == [.spark])
        // The way to the next one is counted from the current streak.
        #expect(AchievementProgress.read(from: defaults, shared: defaults).reached(.week) == 1)
    }

    @Test func streakSurvivesTheClockGoingBack() {
        let defaults = Self.defaults()
        for day in 1...3 { ActivityLog.visited(in: defaults, now: Self.day(day)) }
        ActivityLog.visited(in: defaults, now: Self.day(2))
        #expect(ActivityLog.streak(in: defaults) == 3)
    }

    // MARK: Counters

    @Test func eachModeCountsOnce() {
        let defaults = Self.defaults()
        for mode in AppMode.allCases {
            ActivityLog.opened(mode.rawValue, in: defaults)
            ActivityLog.opened(mode.rawValue, in: defaults)
        }
        #expect(ActivityLog.openedModes(in: defaults) == AppMode.allCases.count)
        #expect(Self.unlocked(defaults, .modes) == [.magnifier, .compass, .mosaic])
    }

    @Test func undoTakesTheCountBack() {
        let defaults = Self.defaults()
        for _ in 1...10 { ActivityLog.filedInAlbum(in: defaults) }
        #expect(Self.unlocked(defaults, .albums) == [.stack])
        ActivityLog.filedInAlbum(-1, in: defaults)
        #expect(Self.unlocked(defaults, .albums).isEmpty)
        ActivityLog.playedTournament(-1, in: defaults)
        #expect(ActivityLog.tournaments(in: defaults) == 0)
    }

    @Test func countsSharingAndTournaments() {
        let defaults = Self.defaults()
        ActivityLog.shared(in: defaults)
        ActivityLog.shared(9, in: defaults)
        #expect(Self.unlocked(defaults, .sharing) == [.bubble, .circle])
        for _ in 1...30 { ActivityLog.playedTournament(in: defaults) }
        #expect(Self.unlocked(defaults, .tournament) == [.duel, .medal, .trophy])
    }

    @Test func countsWhatTheExtensionDid() {
        let (defaults, shared) = (Self.defaults(), Self.defaults())
        SharedActivity.recordHidden(50, in: shared)
        SharedActivity.recordCompressedFromPhotos(1, in: shared)
        #expect(Self.unlocked(defaults, .vault, shared: shared) == [.padlock, .key])
        #expect(Self.unlocked(defaults, .fromPhotos, shared: shared) == [.shortcut])

        let progress = AchievementProgress.read(from: defaults, shared: shared)
        Achievement.dateShared(progress, in: defaults, now: Self.day(1))
        Achievement.dateShared(progress, in: defaults, now: Self.day(9))
        #expect(Achievement.key.date(in: defaults) == Self.day(1))
        #expect(Achievement.safe.date(in: defaults) == nil)
    }

    @Test func thePastCountsOnce() {
        let (defaults, shared) = (Self.defaults(), Self.defaults())
        for _ in 1...2 {
            ActivityLog.seedOnce(streak: 7, hiddenInVault: 12, tournaments: 2, in: defaults, shared: shared, now: Self.day(1))
            ActivityLog.visited(in: defaults, now: Self.day(1))
        }
        #expect(ActivityLog.streak(in: defaults) == 7)
        #expect(SharedActivity.hiddenInVault(in: shared) == 12)
        #expect(ActivityLog.tournaments(in: defaults) == 2)
    }

    // MARK: Celebrated

    @Test func keepsWhatWasCelebratedBefore() {
        let defaults = Self.defaults()
        #expect(Achievement.celebrated(in: defaults).isEmpty)
        defaults.set(2, forKey: "achievements.celebrated")
        #expect(Achievement.celebrated(in: defaults) == [.feather, .plane])
        Achievement.markCelebrated([.feather, .plane, .spark], in: defaults)
        #expect(Achievement.celebrated(in: defaults) == [.feather, .plane, .spark])
    }

    // MARK: Looks

    @Test(arguments: Achievement.allCases)
    func hasABadge(_ achievement: Achievement) {
        #expect(UIImage(named: "achievement-\(achievement.rawValue)") != nil)
    }

    @Test func wordsAreTranslated() throws {
        let path = try #require(Bundle.main.path(forResource: "ru", ofType: "lproj"))
        let russian = try #require(Bundle(path: path))
        let isRussian = Bundle.main.preferredLocalizations.first == "ru"
        for achievement in Achievement.allCases where !isRussian {
            for text in [achievement.title, achievement.detail] {
                #expect(russian.localizedString(forKey: text, value: "?", table: nil) != "?", "\(text)")
            }
        }
    }
}
