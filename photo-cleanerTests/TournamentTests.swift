import CoreGraphics
import Foundation
import Testing
@testable import photo_cleaner

/// «Турнир фото»: who plays, who wins and what may be deleted afterwards.
struct TournamentTests {
    // MARK: Series

    @Test func seriesWinnerStaysAndMeetsTheNextShot() {
        var match = SeriesMatch(shots: ["a", "b", "c", "d"])
        #expect(match.standing.pair == ["a", "b"])
        match.pick("b")
        // The winner keeps its place.
        #expect(match.standing.pair == ["c", "b"])
        #expect(match.standing.wins == 1)
        match.pick("b")
        #expect(match.standing.pair == ["d", "b"])
        #expect(match.standing.wins == 2)
        match.pick("d")
        let end = match.standing
        #expect(end.winner == "d")
        #expect(end.wins == 1)
        #expect(Set(end.lost) == ["a", "b", "c"])
        #expect(match.played == match.total)
    }

    @Test func keepingBothSparesTheChallenger() {
        var match = SeriesMatch(shots: ["a", "b", "c"])
        match.pick("b")
        match.keepBoth()
        let end = match.standing
        #expect(end.winner == "b")
        #expect(end.spared == ["c"])
        #expect(end.lost == ["a"])
    }

    @Test func undoGoesBackPastTheWinner() {
        var match = SeriesMatch(shots: ["a", "b"])
        match.pick("a")
        #expect(match.standing.winner == "a")
        // Nothing is answered after the end.
        match.pick("b")
        #expect(match.played == 1)
        match.undo()
        #expect(match.standing.winner == nil)
        #expect(match.standing.pair == ["a", "b"])
        #expect(match.standing.lost.isEmpty)
    }

    @Test func picksOutsideThePairAreIgnored() {
        var match = SeriesMatch(shots: ["a", "b", "c"])
        match.pick("c")
        #expect(match.played == 0)
    }

    // MARK: Cup

    @Test(arguments: CupMatch.sizes) func cupPlaysEveryRoundToOneWinner(size: Int) {
        let shots = (0..<size).map { "\($0)" }
        var cup = CupMatch(shots: shots)
        var rounds: [Int] = []
        while cup.standing.winner == nil {
            let now = cup.standing
            if now.playedInRound == 0 { rounds.append(now.roundSize) }
            #expect(now.pair.count == 2)
            #expect(Set(now.pair).isDisjoint(with: now.upNext) || now.roundSize == 2)
            // The higher number always wins.
            cup.pick(now.pair.max { Int($0)! < Int($1)! }!)
        }
        #expect(cup.standing.winner == "\(size - 1)")
        #expect(cup.played == size - 1)
        #expect(rounds == Array(sequence(first: size) { $0 > 2 ? $0 / 2 : nil }))
    }

    @Test func cupUndoCrossesRounds() {
        var cup = CupMatch(shots: ["a", "b", "c", "d"])
        cup.pick("a")
        cup.pick("d")
        #expect(cup.standing.pair == ["a", "d"])
        #expect(cup.standing.roundSize == 2)
        cup.undo()
        #expect(cup.standing.pair == ["c", "d"])
        #expect(cup.standing.roundSize == 4)
    }

    // MARK: Records

    @Test func onlyLosersAreMarked() {
        var match = SeriesMatch(shots: ["a", "b", "c"])
        match.pick("a")
        match.keepBoth()
        var records = TournamentRecords()
        records.marked = ["a", "x"]
        records.settle(match)
        #expect(records.marked == ["x", "b"])
        #expect(records.settled == ["a", "b", "c"])
    }

    @Test func unfinishedSeriesMarksNothing() {
        var match = SeriesMatch(shots: ["a", "b", "c"])
        match.pick("a")
        var records = TournamentRecords()
        records.settle(match)
        #expect(records == TournamentRecords())
    }

    @Test func cupWinnerIsSafeAndHangsOnce() {
        var records = TournamentRecords()
        records.marked = ["a", "b"]
        records.crown("a", cup: 64)
        records.crown("c", cup: 32)
        records.crown("a", cup: 32)
        #expect(records.marked == ["b"])
        #expect(records.hall.map(\.id) == ["a", "c"])
        #expect(records.hall[0].cup == 64)
    }

    @Test func matchesAndRecordsSurviveARestart() {
        let store = TournamentStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
        var cup = CupMatch(shots: ["a", "b", "c", "d"])
        cup.pick("b")
        var records = TournamentRecords()
        records.crown("z", cup: 128)
        store.save(TournamentMatches(series: nil, cup: cup))
        store.save(records)
        store.flush()
        #expect(store.loadMatches().cup == cup)
        #expect(store.loadRecords().hall.map(\.id) == ["z"])
        store.erase()
        #expect(store.loadMatches() == TournamentMatches())
        #expect(store.loadRecords() == TournamentRecords())
    }

    // MARK: Choosing photos

    private func photo(_ id: String, at seconds: TimeInterval, portrait: Bool = true) -> TournamentPhoto {
        TournamentPhoto(
            id: id, date: Date(timeIntervalSinceReferenceDate: seconds),
            width: portrait ? 3 : 4, height: portrait ? 4 : 3
        )
    }

    @Test func runsBreakOnTimeOrientationAndSettledShots() {
        let photos = [
            photo("f", at: 1_000), photo("e", at: 995),
            photo("d", at: 500, portrait: false), photo("c", at: 495),
            photo("b", at: 20), photo("done", at: 15), photo("a", at: 0),
        ]
        #expect(TournamentLibrary.runs(in: photos, excluding: ["done"]) == [["e", "f"], ["a", "b"]])
    }

    @Test func runsSplitWhereThePictureChanges() {
        let split = TournamentLibrary.split([1, 1, 5, 9, 9, 9]) { $0 == $1 }
        #expect(split == [[1, 1], [9, 9, 9]])
        let long = TournamentLibrary.split(Array(repeating: 1, count: 20)) { $0 == $1 }
        #expect(long.map(\.count) == [12, 8])
    }

    @Test func drawPrefersFreshPhotosFromDifferentMoments() throws {
        // 40 moments of two shots each.
        let photos = (0..<80).map { photo("\($0)", at: Double($0 / 2) * 3_600 + Double($0 % 2)) }
        let shots = try #require(TournamentLibrary.draw(32, from: photos, seen: []))
        #expect(Set(shots).count == 32)
        #expect(Set(shots.map { Int($0)! / 2 }).count == 32)

        // Moments 0–7 have been in a cup; the other 32 are enough.
        let seen = Set((0..<16).map(String.init))
        let next = try #require(TournamentLibrary.draw(32, from: photos, seen: seen))
        #expect(seen.isDisjoint(with: next))
    }

    @Test func drawFillsUpFromOneMomentWhenItMust() throws {
        let photos = (0..<32).map { photo("\($0)", at: Double($0)) }
        #expect(try Set(#require(TournamentLibrary.draw(32, from: photos, seen: []))).count == 32)
        #expect(TournamentLibrary.draw(64, from: photos, seen: []) == nil)
    }

    // MARK: Layout

    @Test(arguments: [
        (CGSize(width: 361, height: 600), 0.75, 0.75),
        (CGSize(width: 361, height: 600), 1.33, 0.75),
        (CGSize(width: 343, height: 420), 0.46, 0.46),
        (CGSize(width: 900, height: 340), 0.75, 1.78),
    ])
    func photosFitTheBoardUncropped(area: CGSize, first: CGFloat, second: CGFloat) {
        let layout = DuelLayout(area: area, first: first, second: second, spacing: 12)
        let (a, b) = (layout.first, layout.second)
        #expect(abs(a.width / a.height - first) < 0.01)
        #expect(abs(b.width / b.height - second) < 0.01)
        let width = layout.isStacked ? max(a.width, b.width) : a.width + b.width + 12
        let height = layout.isStacked ? a.height + b.height + 12 : max(a.height, b.height)
        #expect(width <= area.width + 0.5)
        #expect(height <= area.height + 0.5)
    }

    @Test func boardTurnsSideBySideWhenThatShowsMore() {
        #expect(DuelLayout(area: CGSize(width: 361, height: 600), first: 0.75, second: 0.75, spacing: 12).isStacked)
        #expect(!DuelLayout(area: CGSize(width: 900, height: 340), first: 0.75, second: 0.75, spacing: 12).isStacked)
    }
}
