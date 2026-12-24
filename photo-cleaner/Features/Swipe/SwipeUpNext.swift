import Photos
import SwiftUI

/// The next cards of «Свайп фото»: Home shows them on the tile and the deck deals them first,
/// so the photo on the tile is the one that opens.
///
/// They stay put for the day and change only as they get sorted; a new day brings new ones.
@MainActor
@Observable
final class SwipeUpNext {
    static let shared = SwipeUpNext()

    nonisolated static let count = 3

    nonisolated struct Hand: Codable, Equatable, Sendable {
        /// Photos local identifiers, the top card first.
        var ids: [String]
        let period: SwipePeriod
        /// Start of the day the cards were picked on.
        let day: Date
    }

    /// `nil` until the first pick.
    private(set) var hand: Hand?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var pick: Task<Void, Never>?
    private static let key = "swipe.photos.upNext"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hand = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Hand.self, from: $0) }
        // Yesterday's cards would only flash by before today's replace them.
        if let hand, !Calendar.current.isDateInToday(hand.day) { self.hand = nil }
    }

    /// The cards the deck for `period` starts with.
    func ids(for period: SwipePeriod, excluding handled: Set<String>) -> [String] {
        guard let hand, hand.period == period else { return [] }
        return hand.ids.filter { !handled.contains($0) }
    }

    /// Replaces the cards that were sorted or left the library. Cheap when all are still there.
    func refresh() {
        pick?.cancel()
        pick = nil
        guard PhotoManager.shared.currentAuthorization().isGranted else {
            hand = Hand(ids: [], period: .all, day: Calendar.current.startOfDay(for: .now))
            return
        }

        let period = SwipePeriod.savedForPhotos
        let day = Calendar.current.startOfDay(for: .now)
        let handled = Self.handled
        var kept: [String] = []
        if let hand, hand.period == period, hand.day == day {
            let present = PhotoManager.shared.assets(withIDs: hand.ids)
            kept = hand.ids.filter { present[$0] != nil && !handled.contains($0) }
            if kept.count == Self.count { return }
        }

        pick = Task {
            let work = Task.detached(priority: .userInitiated) {
                Self.pick(for: period, keeping: kept, excluding: handled)
            }
            let ids = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            // Swipes made meanwhile count too.
            let settled = Self.handled
            save(Hand(ids: ids.filter { !settled.contains($0) }, period: period, day: day))
        }
    }

    func clear() {
        pick?.cancel()
        pick = nil
        hand = nil
        defaults.removeObject(forKey: Self.key)
    }

    private func save(_ next: Hand) {
        guard next != hand else { return }
        withAnimation(DS.Motion.standard) { hand = next }
        if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: Self.key) }
    }

    /// Kept photos and the ones waiting to be deleted or compressed.
    private static var handled: Set<String> {
        let progress = SwipeProgressStore.photos.snapshot
        return KeptMediaStore.photos.ids.union(progress.delete).union(progress.compress)
    }

    // MARK: Picking

    nonisolated struct Candidate: Equatable, Sendable {
        let id: String
        let date: Date?
    }

    /// Reads the whole library for «Все фото» — call off the main thread.
    private nonisolated static func pick(
        for period: SwipePeriod, keeping kept: [String], excluding handled: Set<String>
    ) -> [String] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let isImage = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)

        // Every deck but «Все фото» goes newest first: its next cards are simply the first ones.
        let part: NSPredicate? = if period == .screenshots {
            NSPredicate(format: "(mediaSubtypes & %d) != 0", PHAssetMediaSubtype.photoScreenshot.rawValue)
        } else {
            period.interval().map {
                NSPredicate(format: "creationDate >= %@ AND creationDate < %@", $0.start as NSDate, $0.end as NSDate)
            }
        }
        if let part {
            options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [isImage, part])
            var ids: [String] = []
            PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, stop in
                if !handled.contains(asset.localIdentifier) { ids.append(asset.localIdentifier) }
                if ids.count == count || Task.isCancelled { stop.pointee = true }
            }
            return ids
        }

        options.predicate = isImage
        var candidates: [Candidate] = []
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, stop in
            if Task.isCancelled { stop.pointee = true }
            // Receipts and chats don't belong on Home. Checked here, not in the predicate:
            // `(mediaSubtypes & bit) == 0` also drops every plain photo.
            guard !asset.mediaSubtypes.contains(.photoScreenshot),
                  !handled.contains(asset.localIdentifier) else { return }
            candidates.append(Candidate(id: asset.localIdentifier, date: asset.creationDate))
        }
        guard !Task.isCancelled else { return [] }
        var random = SystemRandomNumberGenerator()
        return choose(from: candidates, keeping: kept, using: &random)
    }

    /// On top a memory — this day in a past year, else anything older than a year — then
    /// photos from other years, so the three never look like one burst.
    /// `kept` cards stay, in their order; the top one is chosen anew only once it's gone.
    nonisolated static func choose(
        from candidates: [Candidate], keeping kept: [String] = [], now: Date = .now,
        calendar: Calendar = .current, using random: inout some RandomNumberGenerator
    ) -> [String] {
        var hand = kept.compactMap { id in candidates.first { $0.id == id } }

        if hand.isEmpty {
            let today = calendar.dateComponents([.year, .month, .day], from: now)
            let yearAgo = calendar.date(byAdding: .year, value: -1, to: now) ?? now
            let older = candidates.filter { $0.date.map { $0 < yearAgo } ?? false }
            let onThisDay = candidates.filter { candidate in
                guard let date = candidate.date else { return false }
                let parts = calendar.dateComponents([.year, .month, .day], from: date)
                return parts.month == today.month && parts.day == today.day && parts.year! < today.year!
            }
            guard let top = onThisDay.randomElement(using: &random)
                ?? older.randomElement(using: &random)
                ?? candidates.randomElement(using: &random) else { return [] }
            hand = [top]
        }

        // As far apart in time as the library allows.
        let distances: [Calendar.Component?] = [.year, .month, .day, nil]
        while hand.count < count {
            var next: Candidate?
            for unit in distances where next == nil {
                next = candidates.filter { isApart($0, from: hand, by: unit, calendar) }.randomElement(using: &random)
            }
            guard let next else { break }
            hand.append(next)
        }
        return hand.map(\.id)
    }

    /// Taken in another year, month or day than every card in `hand`; `nil` — just another photo.
    private nonisolated static func isApart(
        _ candidate: Candidate, from hand: [Candidate], by unit: Calendar.Component?, _ calendar: Calendar
    ) -> Bool {
        hand.allSatisfy { card in
            guard card.id != candidate.id else { return false }
            guard let unit else { return true }
            guard let a = card.date, let b = candidate.date else { return false }
            return !calendar.isDate(a, equalTo: b, toGranularity: unit)
        }
    }
}

extension SwipePeriod {
    private static let photosKey = "swipe.photos.period"

    /// What the photo deck was last set to. A period picked while Premium was on
    /// falls back to the whole library without it.
    @MainActor static var savedForPhotos: SwipePeriod {
        let saved = UserDefaults.standard.data(forKey: photosKey)
            .flatMap { try? JSONDecoder().decode(SwipePeriod.self, from: $0) } ?? .all
        return saved.isAvailable ? saved : .all
    }

    @MainActor func saveForPhotos() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.photosKey)
    }
}
