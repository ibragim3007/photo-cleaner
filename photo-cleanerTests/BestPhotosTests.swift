import Foundation
import Testing
@testable import photo_cleaner

/// Which of the user's photos the onboarding paywall shows.
struct BestPhotosTests {
    private static let day: TimeInterval = 86_400
    private static let start = Date(timeIntervalSince1970: 1_750_000_000)

    private func shot(_ id: String, day: Double, favorite: Bool = false, score: Float = 0.5) -> BestPhotoPicker.Shot {
        .init(id: id, date: Self.start.addingTimeInterval(day * Self.day), isFavorite: favorite, score: score)
    }

    @Test func favouritesComeBeforeHigherScores() {
        let picked = BestPhotoPicker.best(of: [
            shot("pretty", day: 0, score: 0.9), shot("loved", day: 40, favorite: true, score: 0.1),
        ])
        #expect(picked.map(\.id) == ["loved", "pretty"])
    }

    @Test func oneShootGivesOnePhoto() {
        let picked = BestPhotoPicker.best(of: [
            shot("a", day: 0, score: 0.9), shot("b", day: 0.01, score: 0.8), shot("c", day: 40, score: 0.7),
        ])
        #expect(picked.map(\.id) == ["a", "c"])
    }

    @Test func anotherMonthGoesBeforeTheSameOne() {
        let picked = BestPhotoPicker.best(of: [
            shot("a", day: 0, score: 0.9), shot("sameMonth", day: 1, score: 0.8), shot("later", day: 60, score: 0.3),
        ])
        #expect(picked.map(\.id) == ["a", "later", "sameMonth"])
    }

    /// Plain photos only fill the fan up to three; blurs never do.
    @Test func plainPhotosJoinOnlyWhenGoodOnesAreFew() {
        let plain = (1...5).map { shot("plain\($0)", day: Double($0) * 40, score: 0) }
        #expect(BestPhotoPicker.best(of: [shot("good", day: 0)] + plain).count == 3)
        let good = (6...9).map { shot("good\($0)", day: Double($0) * 40) }
        #expect(BestPhotoPicker.best(of: good + plain).allSatisfy { $0.id.hasPrefix("good") })
        #expect(BestPhotoPicker.best(of: [shot("blur", day: 0, favorite: true, score: -0.6)]).isEmpty)
    }

    @Test func spreadCoversTheWholeList() {
        #expect(BestPhotoPicker.spread(Array(0...100), 5) == [0, 25, 50, 75, 100])
        #expect(BestPhotoPicker.spread([1, 2], 5) == [1, 2])
    }

    // MARK: Screenshots

    private func screenshots(daysAgo: [Double]) -> [(sample: LibraryCleanupEstimate.Sample, date: Date?)] {
        daysAgo.map { (.init(picture: .asset("\(Int($0))")), Self.start.addingTimeInterval(-$0 * Self.day)) }
    }

    @Test func freshScreenshotsAreLeftOut() {
        let shown = LibraryCleanupEstimate.oldScreenshots(
            screenshots(daysAgo: [1, 5, 30, 100, 120, 200, 300, 400]), now: Self.start
        )
        #expect(shown.map(\.picture) == [.asset("100"), .asset("120"), .asset("200"), .asset("300")])
    }

    /// With too few old ones, the oldest there are.
    @Test func aYoungLibraryShowsItsOldestScreenshots() {
        let shown = LibraryCleanupEstimate.oldScreenshots(
            screenshots(daysAgo: [1, 2, 3, 10, 20, 100]), now: Self.start
        )
        #expect(shown.map(\.picture) == [.asset("100"), .asset("20"), .asset("10"), .asset("3")])
    }
}
