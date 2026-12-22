import Testing
@testable import photo_cleaner

/// Home's header must agree with the card and the tiles below it.
struct CleanupStandingTests {
    @Test func scanFindingsRaiseTheHeaderFigure() {
        var estimate = LibraryCleanupEstimate()
        estimate.screenshots.bytes = 10_000_000
        var numbers = HomeLibraryNumbers()
        #expect(numbers.reclaimable(estimate: estimate) == 10_000_000)
        numbers.junkBytes = 300_000_000
        #expect(numbers.reclaimable(estimate: estimate) == 300_000_000)
    }

    @Test func suggestionRulesOutAllClean() {
        #expect(CleanupStanding(reclaimable: 20_000_000, freed: 0).isClean)
        #expect(!CleanupStanding(reclaimable: 20_000_000, freed: 0, hasSuggestion: true).isClean)
        #expect(!CleanupStanding(reclaimable: 60_000_000, freed: 0).isClean)
        // Nothing measured to free: «Можно освободить 0» would be worse.
        #expect(CleanupStanding(reclaimable: 0, freed: 0, hasSuggestion: true).isClean)
    }
}
