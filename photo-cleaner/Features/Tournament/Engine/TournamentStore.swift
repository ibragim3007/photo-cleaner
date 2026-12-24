import Foundation

/// A cup's winner in the hall of the best shots.
nonisolated struct HallEntry: Codable, Equatable, Identifiable, Sendable {
    /// Local identifier of the photo.
    let id: String
    /// How many shots it beat its way through; the biggest cup, if it won several.
    var cup: Int
    var date: Date
}

/// Everything the tournament remembers. Matches in progress change with every tap, so they
/// live in a small file of their own; the rest changes once per finished match.
nonisolated struct TournamentRecords: Codable, Equatable, Sendable {
    /// Every shot of a finished series: it doesn't come up again.
    var settled: Set<String> = []
    /// Losers of finished series, waiting for the user to check and delete them.
    var marked: [String] = []
    /// Newest first.
    var hall: [HallEntry] = []
    /// Shots that have been in a cup: the next draw prefers others.
    var seen: Set<String> = []

    /// A finished series: losers are marked, nobody plays again.
    mutating func settle(_ match: SeriesMatch) {
        let result = match.standing
        guard let winner = result.winner else { return }
        settled.formUnion(match.shots)
        // The winner and the spared are safe, whatever was marked before.
        let safe = Set(result.spared + [winner])
        marked.removeAll { safe.contains($0) }
        let known = Set(marked)
        marked += result.lost.filter { !known.contains($0) }
    }

    /// A finished cup: the winner goes to the top of the hall and is safe from deletion.
    mutating func crown(_ id: String, cup: Int, now: Date = .now) {
        let best = max(cup, hall.first { $0.id == id }?.cup ?? 0)
        hall.removeAll { $0.id == id }
        hall.insert(HallEntry(id: id, cup: best, date: now), at: 0)
        marked.removeAll { $0 == id }
    }

    /// Gone from the library: nothing to remember.
    mutating func forget(_ ids: Set<String>) {
        settled.subtract(ids)
        seen.subtract(ids)
        marked.removeAll { ids.contains($0) }
        hall.removeAll { ids.contains($0.id) }
    }
}

/// The matches left unfinished, to go on from the same pair.
nonisolated struct TournamentMatches: Codable, Equatable, Sendable {
    var series: SeriesMatch?
    var cup: CupMatch?
}

/// Reads and writes the two files. Writes land in the order they were made.
nonisolated struct TournamentStore: Sendable {
    let folder: URL

    static let standard = TournamentStore(
        folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    )

    private static let queue = DispatchQueue(label: "TournamentStore.write", qos: .utility)
    private var recordsURL: URL { folder.appending(path: "tournament-records.json") }
    private var matchesURL: URL { folder.appending(path: "tournament-matches.json") }

    func loadRecords() -> TournamentRecords { load(recordsURL) ?? TournamentRecords() }
    func loadMatches() -> TournamentMatches { load(matchesURL) ?? TournamentMatches() }
    func save(_ records: TournamentRecords) { write(records, to: recordsURL) }
    func save(_ matches: TournamentMatches) { write(matches, to: matchesURL) }

    /// «Удалить аккаунт».
    func erase() {
        let urls = [recordsURL, matchesURL]
        Self.queue.sync { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
    }

    /// Everything asked for so far is on disk.
    func flush() { Self.queue.sync {} }

    private func load<Value: Decodable>(_ url: URL) -> Value? {
        try? JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
    }

    private func write<Value: Encodable & Sendable>(_ value: Value, to url: URL) {
        let folder = folder
        Self.queue.async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
