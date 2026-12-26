import Observation
import Photos
import SwiftUI

/// «Турнир фото»: series of similar shots, where the winner stays and meets the next one,
/// and knockout cups on 32, 64 or 128 photos, whose winners fill the hall of the best shots.
///
/// Every answer is saved as it's given, so a match goes on from the same pair after the app
/// is closed. Nothing is deleted here by itself: the losers of a series wait in `marked`
/// until the user looks through them.
@MainActor
@Observable
final class Tournament {
    static let shared = Tournament()

    enum Access { case loading, denied, ready }
    enum Kind: String, Identifiable {
        case series, cup
        var id: String { rawValue }
    }

    private(set) var access = Access.loading
    private(set) var records: TournamentRecords
    private(set) var matches: TournamentMatches
    /// Losers still in the library, with what deleting them frees.
    private(set) var marked: [SimilarPhoto] = []
    private(set) var isDeleting = false
    var toast: DSToastMessage?

    @ObservationIgnored private let store: TournamentStore
    @ObservationIgnored private var assets: [String: PHAsset] = [:]
    /// The records as they were before the last match ended, so its last answer can be taken back.
    private var beforeFinish: TournamentRecords?

    init(store: TournamentStore = .standard) {
        self.store = store
        cupSize = Self.savedCupSize
        records = store.loadRecords()
        matches = store.loadMatches()
        // Closed on the winner's screen: that match is over and counted.
        if matches.series?.standing.winner != nil { matches.series = nil }
        if matches.cup?.standing.winner != nil { matches.cup = nil }
    }

    // MARK: Library

    private var photos: [TournamentPhoto] = []
    /// Years a cup can be drawn from.
    private(set) var years: [Int] = []

    func load() async {
        var status = PhotoManager.shared.currentAuthorization()
        if status == .notDetermined { status = await PhotoManager.shared.requestAuthorization() }
        guard status.isGranted else {
            access = .denied
            return
        }
        let (read, years) = await Task.detached(priority: .userInitiated) {
            let photos = TournamentLibrary.read()
            return (photos, TournamentLibrary.years(in: photos))
        }.value
        photos = read
        self.years = years
        if let year, !years.contains(year) { self.year = nil }
        refreshCupSizes()

        let known = Set(read.map(\.id))
        ready.removeAll { series in !series.allSatisfy(known.contains) }
        adoptAssets(ready.first ?? [])
        adoptAssets((matches.series?.shots ?? []) + (matches.cup?.shots ?? []) + records.hall.map(\.id))
        dropMissing()
        access = .ready
        search(afresh: true)
        await refreshMarked()
    }

    func asset(_ id: String) -> PHAsset? { assets[id] }

    private func adoptAssets(_ ids: [String]) {
        let missing = ids.filter { assets[$0] == nil }
        assets.merge(PhotoManager.shared.assets(withIDs: missing)) { _, new in new }
    }

    /// Photos deleted elsewhere leave the unfinished matches.
    private func dropMissing() {
        let shots = (matches.series?.shots ?? []) + (matches.cup?.shots ?? []) + records.hall.map(\.id)
        let present = PhotoManager.shared.assets(withIDs: shots)
        for id in shots where present[id] == nil { assets[id] = nil }
        if let series = matches.series, !series.shots.allSatisfy({ present[$0] != nil }) {
            // Played again without the missing ones; it's a dozen shots at most.
            let left = series.shots.filter { present[$0] != nil }
            matches.series = left.count > 1 ? SeriesMatch(shots: left) : nil
            store.save(matches)
        }
        skipMissingInCup()
    }

    /// A cup's draw is fixed: whoever meets a missing photo goes through.
    private func skipMissingInCup() {
        guard var cup = matches.cup else { return }
        while true {
            let now = cup.standing
            if let winner = now.winner {
                if assets[winner] == nil {
                    matches.cup = nil
                    store.save(matches)
                    return
                }
                break
            }
            guard let gone = now.pair.first(where: { assets[$0] == nil }) else { break }
            cup.pick(now.pair.first { $0 != gone } ?? gone)
        }
        guard cup != matches.cup else { return }
        matches.cup = cup
        store.save(matches)
    }

    // MARK: Series

    /// Series checked and waiting, the first one next.
    private(set) var ready: [[String]] = []
    private(set) var isSearching = false
    @ObservationIgnored private var runs: ArraySlice<[String]> = []
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    private static let readyLimit = 3

    /// Finds the next few series, newest first. Looks only as far as needed.
    private func search(afresh: Bool = false) {
        if afresh {
            searchTask?.cancel()
            searchTask = nil
            let taken = records.settled
                .union(records.marked)
                .union(SimilarViewModel.shared.decisions.kept)
                .union(ready.joined())
                .union(matches.series?.shots ?? [])
            runs = TournamentLibrary.runs(in: photos, excluding: taken)[...]
        }
        guard searchTask == nil else { return }
        guard ready.count < Self.readyLimit, !runs.isEmpty else {
            isSearching = false
            return
        }
        isSearching = true
        searchTask = Task {
            while ready.count < Self.readyLimit, let run = runs.popFirst() {
                let work = Task.detached(priority: .userInitiated) { TournamentLibrary.similarSeries(in: run) }
                let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled else { return }
                adoptAssets(found.flatMap(\.self))
                withAnimation(DS.Motion.standard) { ready += found }
            }
            isSearching = false
            searchTask = nil
        }
    }

    /// Goes on with the unfinished series or starts the next one.
    func startSeries() -> Bool {
        beforeFinish = nil
        if matches.series?.standing.winner != nil { matches.series = nil }
        if matches.series == nil {
            guard !ready.isEmpty else { return false }
            matches.series = SeriesMatch(shots: ready.removeFirst())
            store.save(matches)
            HomeAnalytics.tournament(finished: false, cup: nil)
        }
        search()
        return true
    }

    // MARK: Cup

    var cupSize: Int {
        didSet { UserDefaults.standard.set(cupSize, forKey: Self.cupSizeKey) }
    }
    /// `nil` — any year.
    var year: Int? {
        didSet { if year != oldValue { refreshCupSizes() } }
    }
    /// Cups there are enough photos for, in the chosen year.
    private(set) var cupSizes: [Int] = []

    private static let cupSizeKey = "tournament.cupSize"
    private static var savedCupSize: Int {
        let saved = UserDefaults.standard.integer(forKey: cupSizeKey)
        return CupMatch.sizes.contains(saved) ? saved : CupMatch.sizes[0]
    }

    /// Photos a cup may draw from: the chosen year, without the ones to be deleted.
    private var pool: [TournamentPhoto] {
        let marked = Set(records.marked)
        let calendar = Calendar.current
        return photos.filter { photo in
            guard !marked.contains(photo.id) else { return false }
            guard let year else { return true }
            return photo.date.map { calendar.component(.year, from: $0) == year } ?? false
        }
    }

    private func refreshCupSizes() {
        let count = pool.count
        cupSizes = CupMatch.sizes.filter { $0 <= count }
    }

    /// The size a new cup will have: the chosen one, or the biggest there are photos for.
    var playableCupSize: Int? { cupSizes.last { $0 <= cupSize } }

    /// Draws a new cup in place of the last one.
    func startCup() -> Bool {
        beforeFinish = nil
        guard let size = playableCupSize,
              let shots = TournamentLibrary.draw(size, from: pool, seen: records.seen) else { return false }
        adoptAssets(shots)
        matches.cup = CupMatch(shots: shots)
        skipMissingInCup()
        records.seen.formUnion(shots)
        store.save(matches)
        store.save(records)
        HomeAnalytics.tournament(finished: false, cup: size)
        return true
    }

    // MARK: Playing

    func pick(_ id: String, in kind: Kind) {
        play(kind, series: { $0.pick(id) }, cup: { $0.pick(id) })
    }

    func keepBoth() {
        play(.series, series: { $0.keepBoth() }, cup: { _ in })
    }

    private func play(_ kind: Kind, series: (inout SeriesMatch) -> Void, cup: (inout CupMatch) -> Void) {
        switch kind {
        case .series:
            guard var match = matches.series, match.standing.winner == nil else { return }
            series(&match)
            matches.series = match
            if let winner = match.standing.winner { finishSeries(match, winner: winner) }
        case .cup:
            guard var match = matches.cup, match.standing.winner == nil else { return }
            cup(&match)
            matches.cup = match
            skipMissingInCup()
            if let winner = matches.cup?.standing.winner {
                beforeFinish = records
                records.crown(winner, cup: match.size)
                store.save(records)
                HomeAnalytics.tournament(finished: true, cup: match.size)
                ActivityLog.playedTournament()
            }
        }
        store.save(matches)
    }

    private func finishSeries(_ match: SeriesMatch, winner: String) {
        beforeFinish = records
        records.settle(match)
        store.save(records)
        // With every shot spared nobody was called the best.
        let lost = match.standing.lost
        if !lost.isEmpty { SimilarViewModel.shared.adopt(winner: winner, over: lost) }
        HomeAnalytics.tournament(finished: true, cup: nil)
        ActivityLog.playedTournament()
        Task { await refreshMarked() }
    }

    func canUndo(_ kind: Kind) -> Bool {
        switch kind {
        case .series: matches.series.map { $0.canUndo && ($0.standing.winner == nil || beforeFinish != nil) } ?? false
        case .cup: matches.cup.map { $0.canUndo && ($0.standing.winner == nil || beforeFinish != nil) } ?? false
        }
    }

    /// Takes the last answer back, the deciding one too.
    func undo(_ kind: Kind) {
        guard canUndo(kind) else { return }
        if let beforeFinish {
            records = beforeFinish
            self.beforeFinish = nil
            store.save(records)
            ActivityLog.playedTournament(-1)
            Task { await refreshMarked() }
        }
        switch kind {
        case .series: matches.series?.undo()
        case .cup:
            // Walkovers over deleted photos go back together with the answer before them.
            repeat { matches.cup?.undo() } while matches.cup.map {
                $0.canUndo && $0.standing.pair.contains { assets[$0] == nil }
            } ?? false
        }
        store.save(matches)
        DSHaptics.shared.play(.swipeUndo)
    }

    /// The match's screen is closed: a finished one is over for good.
    func leave(_ kind: Kind) {
        beforeFinish = nil
        switch kind {
        case .series where matches.series?.standing.winner != nil: matches.series = nil
        case .cup where matches.cup?.standing.winner != nil: matches.cup = nil
        default: return
        }
        store.save(matches)
    }

    // MARK: Hall

    var hall: [(entry: HallEntry, asset: PHAsset)] {
        records.hall.compactMap { entry in assets[entry.id].map { (entry, $0) } }
    }

    func removeFromHall(_ id: String) {
        records.hall.removeAll { $0.id == id }
        store.save(records)
    }

    // MARK: Deleting

    var markedBytes: Int64 { marked.reduce(0) { $0 + $1.bytes } }

    /// «Не удалять» in the review, and back.
    func setMarked(_ isOn: Bool, _ photo: SimilarPhoto) {
        // The match can't be taken back over a change made since.
        beforeFinish = nil
        if isOn {
            guard !records.marked.contains(photo.id) else { return }
            records.marked.append(photo.id)
            marked.append(photo)
        } else {
            records.marked.removeAll { $0 == photo.id }
            marked.removeAll { $0.id == photo.id }
        }
        store.save(records)
    }

    func isMarked(_ photo: SimilarPhoto) -> Bool {
        marked.contains { $0.id == photo.id }
    }

    private func refreshMarked() async {
        let ids = records.marked
        let photos = await Task.detached(priority: .userInitiated) { () -> [SimilarPhoto] in
            var found: [String: PHAsset] = [:]
            PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
                found[asset.localIdentifier] = asset
            }
            return ids.compactMap { id in
                found[id].map { SimilarPhoto(asset: $0, bytes: AssetIndex.shared.bytes(of: $0)) }
            }
        }.value
        // Another answer came meanwhile: its own refresh is on the way.
        guard ids == records.marked else { return }
        withAnimation(DS.Motion.standard) { marked = photos }
    }

    /// Deletes exactly the photos on show. `false` when the system dialog was declined.
    func deleteMarked() async -> Bool {
        let photos = marked
        guard !isDeleting, !photos.isEmpty else { return false }
        isDeleting = true
        defer { isDeleting = false }
        let freed = photos.reduce(Int64(0)) { $0 + $1.bytes }
        do {
            try await PhotoManager.shared.delete(assets: photos.map(\.asset), knownBytes: freed)
        } catch {
            return false
        }
        let gone = Set(photos.map(\.id))
        beforeFinish = nil
        records.forget(gone)
        store.save(records)
        self.photos.removeAll { gone.contains($0.id) }
        refreshCupSizes()
        withAnimation(DS.Motion.standard) { marked.removeAll { gone.contains($0.id) } }
        SimilarViewModel.shared.forgetDeleted(gone)
        DSHaptics.shared.play(.delete)
        toast = DSToastMessage(
            symbol: "trash.fill",
            text: String(localized: "Deleted \(photos.count) photos · \(DS.Format.bytes(freed))"),
            swatch: .delete
        )
        return true
    }

    /// «Удалить аккаунт».
    func reset() {
        searchTask?.cancel()
        searchTask = nil
        runs = []
        ready = []
        records = TournamentRecords()
        matches = TournamentMatches()
        marked = []
        beforeFinish = nil
        year = nil
        cupSize = CupMatch.sizes[0]
        access = .loading
        store.erase()
    }
}
