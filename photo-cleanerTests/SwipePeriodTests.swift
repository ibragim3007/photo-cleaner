import Foundation
import Testing
@testable import photo_cleaner

@MainActor
struct SwipePeriodTests {
    @Test func screenshotsAreFreeAndDatedPeriodsAreNot() {
        #expect(!SwipePeriod.all.requiresPremium)
        #expect(!SwipePeriod.screenshots.requiresPremium)
        #expect(SwipePeriod.lastWeek.requiresPremium)
        #expect(SwipePeriod.lastMonth.requiresPremium)
        #expect(SwipePeriod.month(year: 2026, month: 11).requiresPremium)
    }

    @Test func screenshotsAreInTheMenuAndSurviveARestart() throws {
        #expect(SwipePeriod.quick.contains(.screenshots))
        let stored = try JSONEncoder().encode(SwipePeriod.screenshots)
        #expect(try JSONDecoder().decode(SwipePeriod.self, from: stored) == .screenshots)
    }

    @Test func screenshotsHaveTheirOwnCounts() {
        var catalog = SwipePeriodCatalog()
        catalog.all.total = 10
        catalog.screenshots.total = 3
        catalog.screenshots.remaining = 2
        #expect(catalog.stats(for: .screenshots)?.remaining == 2)
        // The next offer is a month; there is none here.
        #expect(catalog.next(after: .screenshots) == nil)
    }

    @Test func oldScreenshotsLeaveOutTheLastWeek() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let interval = try #require(SwipePeriod.oldScreenshots.interval(now: now))
        #expect(interval.end == now.addingTimeInterval(-7 * 86_400))
        #expect(interval.start == .distantPast)
        #expect(!SwipePeriod.oldScreenshots.requiresPremium)
        // «Скриншоты» still deals every one.
        #expect(SwipePeriod.screenshots.interval(now: now) == nil)
    }

    @Test func suggestionOpensTheOldScreenshots() {
        #expect(HomeRecommendation.Kind.screenshots.mode == .swipePhotos)
        #expect(HomeRecommendation.Kind.screenshots.period == .oldScreenshots)
        #expect(HomeRecommendation.Kind.junk.period == nil)
    }

    @Test func openingADeckForOneVisitKeepsTheRememberedPeriod() {
        let remembered = SwipePeriod.savedForPhotos
        #expect(PhotoViewModel(opening: .oldScreenshots).period == .oldScreenshots)
        #expect(SwipePeriod.savedForPhotos == remembered)
        #expect(PhotoViewModel().period == remembered)
    }

    @Test func digestCountsOnlyOldUnsortedScreenshots() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
        var digest = LibraryDigest()
        digest.setScreenshots([
            ("today", 1, daysAgo(0)), ("six", 10, daysAgo(6)),
            ("eight", 100, daysAgo(8)), ("month", 1_000, daysAgo(30)), ("year", 10_000, daysAgo(365)),
        ], now: now)
        #expect(digest.oldScreenshots == 3)
        #expect(digest.oldScreenshotBytes == 11_100)
        #expect(digest.oldScreenshotSamples == ["eight", "month", "year"])
        // «six» turns a week old in a day: the digest has to be measured again then.
        #expect(digest.isCurrent(at: daysAgo(-0.9)))
        #expect(!digest.isCurrent(at: daysAgo(-1.1)))

        let left = digest.excluding(keptVideos: [], sortedPhotos: ["eight"])
        #expect(left.oldScreenshots == 2)
        #expect(left.oldScreenshotSamples == ["month", "year"])
        // Undo brings it back.
        #expect(digest.excluding(keptVideos: [], sortedPhotos: []).oldScreenshots == 3)
    }
}
