import Testing
@testable import photo_cleaner

/// The way on from a mode with nothing to do.
struct NextModeTests {
    private func suggestion(_ kind: HomeRecommendation.Kind) -> HomeRecommendation {
        HomeRecommendation(kind: kind, title: "\(kind)", value: "", detail: "")
    }

    @Test func takesTheBestSuggestionButForTheModeItself() {
        let next = NextMode.choose(
            from: [suggestion(.junk), suggestion(.screenshots), suggestion(.similar)],
            excluding: .junkPhotos, canSwipePhotos: true, cupPhotos: 500
        )
        #expect(next?.route == AppRoute(mode: .swipePhotos, period: .oldScreenshots))
        #expect(next?.title == "screenshots")
    }

    @Test func fallsBackToSwipesThenTournament() {
        func mode(canSwipe: Bool, photos: Int) -> AppMode? {
            NextMode.choose(from: [], excluding: .junkPhotos, canSwipePhotos: canSwipe, cupPhotos: photos)?.route.mode
        }
        #expect(mode(canSwipe: true, photos: 500) == .swipePhotos)
        #expect(mode(canSwipe: false, photos: 32) == .tournament)
        #expect(mode(canSwipe: false, photos: 31) == nil)
    }
}
