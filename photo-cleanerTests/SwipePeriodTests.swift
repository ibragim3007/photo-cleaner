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
}
