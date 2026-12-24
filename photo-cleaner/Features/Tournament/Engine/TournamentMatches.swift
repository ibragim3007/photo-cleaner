import Foundation

/// Similar shots, one against another: the winner stays and meets the next one,
/// until a single shot is left.
///
/// Only the shots and the answers are stored; everything else follows from them,
/// so taking an answer back is just dropping the last one.
nonisolated struct SeriesMatch: Codable, Equatable, Sendable {
    enum Answer: String, Codable, Sendable {
        case first, second
        /// Both are worth keeping: the challenger is spared and the champion plays on.
        case both
    }

    /// What the answers so far add up to.
    struct Standing: Equatable, Sendable {
        /// The two shots to compare. Each keeps its place while it wins.
        var pair: [String]
        /// Shots that haven't played yet.
        var waiting: [String]
        /// Who won the last duel.
        var champion: String?
        /// Duels in a row the champion has won.
        var wins = 0
        /// Shots that lost: to be deleted, once the user says so.
        var lost: [String] = []
        /// Shots spared with «Оставить оба».
        var spared: [String] = []
        /// The best one, when everybody has played.
        var winner: String?
    }

    let shots: [String]
    private(set) var answers: [Answer] = []

    init(shots: [String]) {
        self.shots = shots
    }

    var total: Int { max(0, shots.count - 1) }
    var played: Int { answers.count }
    var canUndo: Bool { !answers.isEmpty }

    var standing: Standing {
        var now = Standing(pair: Array(shots.prefix(2)), waiting: Array(shots.dropFirst(2)))
        guard shots.count > 1 else {
            now.winner = shots.first
            return now
        }
        for answer in answers {
            let stays: Int
            switch answer {
            case .first: stays = 0
            case .second: stays = 1
            case .both: stays = now.champion.flatMap { now.pair.firstIndex(of: $0) } ?? 0
            }
            let (staying, leaving) = (now.pair[stays], now.pair[1 - stays])
            if answer == .both {
                now.spared.append(leaving)
                now.champion = staying
            } else {
                now.lost.append(leaving)
                now.wins = now.champion == staying ? now.wins + 1 : 1
                now.champion = staying
            }
            if now.waiting.isEmpty {
                now.winner = staying
                break
            }
            now.pair[1 - stays] = now.waiting.removeFirst()
        }
        return now
    }

    mutating func pick(_ id: String) {
        let now = standing
        guard now.winner == nil, let index = now.pair.firstIndex(of: id) else { return }
        answers.append(index == 0 ? .first : .second)
    }

    mutating func keepBoth() {
        guard standing.winner == nil else { return }
        answers.append(.both)
    }

    mutating func undo() {
        _ = answers.popLast()
    }
}

/// A knockout cup of 32, 64 or 128 shots: pairs play, winners go on to the next round.
/// Stored like a series: the draw and the answers.
nonisolated struct CupMatch: Codable, Equatable, Sendable {
    static let sizes = [32, 64, 128]

    struct Standing: Equatable, Sendable {
        var pair: [String]
        /// Shots left at the start of the round: 32, 16, 8… 2 is the final.
        var roundSize: Int
        /// Duels already played in the round.
        var playedInRound: Int
        /// The next duels, to load their photos ahead.
        var upNext: [String]
        var winner: String?

        var duelsInRound: Int { roundSize / 2 }
    }

    /// In the order they were drawn: neighbours play each other.
    let shots: [String]
    /// `true` when the second shot of the pair won.
    private(set) var answers: [Bool] = []

    /// `shots.count` must be a power of two.
    init(shots: [String]) {
        self.shots = shots
    }

    var size: Int { shots.count }
    var total: Int { max(0, size - 1) }
    var played: Int { answers.count }
    var canUndo: Bool { !answers.isEmpty }

    var standing: Standing {
        var round = shots
        var left = answers[...]
        while round.count > 1 {
            let duels = round.count / 2
            let winners = zip(0..<duels, left).map { duel, second in round[duel * 2 + (second ? 1 : 0)] }
            guard winners.count == duels else {
                let start = winners.count * 2
                // Past the end of the round, its first winners meet.
                let ahead = Array(round[(start + 2)...].prefix(2))
                return Standing(
                    pair: Array(round[start..<start + 2]),
                    roundSize: round.count,
                    playedInRound: winners.count,
                    upNext: ahead.isEmpty ? Array(winners.prefix(2)) : ahead,
                    winner: nil
                )
            }
            left = left.dropFirst(duels)
            round = winners
        }
        return Standing(pair: round, roundSize: 1, playedInRound: 0, upNext: [], winner: round.first)
    }

    mutating func pick(_ id: String) {
        let now = standing
        guard now.winner == nil, let index = now.pair.firstIndex(of: id) else { return }
        answers.append(index == 1)
    }

    mutating func undo() {
        _ = answers.popLast()
    }

    /// «1/8 финала», «Полуфинал», «Финал».
    static func roundName(_ size: Int) -> String {
        switch size {
        case ...2: String(localized: "Final")
        case 4: String(localized: "Semifinals")
        case 8: String(localized: "Quarterfinals")
        case 16: String(localized: "Round of 16")
        case 32: String(localized: "Round of 32")
        case 64: String(localized: "Round of 64")
        default: String(localized: "Round of 128")
        }
    }
}
