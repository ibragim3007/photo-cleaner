import Foundation
import Testing
@testable import photo_cleaner

@MainActor
struct SwipeUpNextTests {
    private typealias Candidate = SwipeUpNext.Candidate

    private let calendar = Calendar(identifier: .gregorian)

    private func date(_ year: Int, _ month: Int, _ day: Int, second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12, second: second))!
    }

    private var now: Date { date(2026, 12, 23) }

    private func choose(_ candidates: [Candidate], keeping kept: [String] = []) -> [String] {
        var random = SystemRandomNumberGenerator()
        return SwipeUpNext.choose(from: candidates, keeping: kept, now: now, calendar: calendar, using: &random)
    }

    @Test func thisDayInAPastYearGoesOnTop() {
        let burst = (0..<50).map { Candidate(id: "burst-\($0)", date: date(2026, 12, 23, second: $0)) }
        let old = (0..<50).map { Candidate(id: "old-\($0)", date: date(2024, 6, 1, second: $0)) }
        let memory = Candidate(id: "memory", date: date(2023, 12, 23))
        for _ in 0..<20 {
            let ids = choose(burst + old + [memory])
            #expect(ids.first == "memory")
            // One card per year: no two alike.
            #expect(ids.contains { $0.hasPrefix("burst") })
            #expect(ids.contains { $0.hasPrefix("old") })
        }
    }

    @Test func withoutAnAnniversaryTheTopIsOlderThanAYear() {
        let fresh = (1...20).map { Candidate(id: "fresh-\($0)", date: date(2026, 11, $0)) }
        for _ in 0..<20 {
            #expect(choose(fresh + [Candidate(id: "old", date: date(2022, 3, 5))]).first == "old")
        }
    }

    @Test func aYoungLibrarySpreadsOverMonthsThenDays() {
        let days = (1...20).map { Candidate(id: "nov-\($0)", date: date(2026, 11, $0)) }
        let october = Candidate(id: "oct", date: date(2026, 10, 4))
        for _ in 0..<20 {
            let ids = choose(days + [october])
            #expect(Set(ids).count == 3)
            #expect(ids.contains("oct"))
        }
    }

    @Test func unsortedCardsStayInPlace() {
        let all = (2015...2025).map { Candidate(id: "\($0)", date: date($0, 5, 1)) }
        let ids = choose(all, keeping: ["2019", "gone", "2021"])
        #expect(ids.prefix(2) == ["2019", "2021"])
        #expect(Set(ids).count == 3)
    }

    @Test func smallAndUndatedLibrariesWork() {
        #expect(choose([]).isEmpty)
        #expect(choose([Candidate(id: "a", date: nil)]) == ["a"])
        #expect(Set(choose([Candidate(id: "a", date: nil), Candidate(id: "b", date: now), Candidate(id: "c", date: now)])) == ["a", "b", "c"])
    }
}
