import Foundation
import Observation
import Photos

// MARK: - Recommendation

/// A mode worth opening right now, with the figure that makes it worth it.
struct HomeRecommendation: Equatable, Identifiable {
    enum Kind: String, CaseIterable {
        case heavyVideos, similar, freshSeries, junk, screenshots, dailyPortion

        /// Where the suggestion leads.
        var mode: AppMode {
            switch self {
            case .heavyVideos: .swipeVideos
            case .similar, .freshSeries: .similarPhotos
            case .junk: .junkPhotos
            case .screenshots, .dailyPortion: .swipePhotos
            }
        }
    }

    let kind: Kind
    let title: String
    /// The emphasized figure: «4,2 ГБ», «50 фото».
    let value: String
    /// What the figure is about: «12 роликов».
    let detail: String

    var mode: AppMode { kind.mode }
    var id: Kind { kind }
}

/// A suggestion just put off with «Не сейчас». The card says so and offers «Вернуть»
/// for a few seconds, then moves on to the next one.
struct SkippedRecommendation: Equatable, Identifiable {
    let id = UUID()
    let recommendation: HomeRecommendation
    let snooze: RecommendationHistory.Snooze
    /// Its place in the deck, so «Вернуть» puts it back where it was.
    let position: Int
    /// Whether another suggestion is waiting behind it.
    let hasNext: Bool
}

// MARK: - Measuring

/// What's waiting in each mode, read from metadata and the last scans' caches.
nonisolated struct HomeLibraryNumbers: @unchecked Sendable {
    var digest = LibraryDigest()

    /// «Похожие»: open groups from the last scan and what their suggested deletions free.
    var similarGroups = 0
    var similarBytes: Int64 = 0

    /// «Мусорные фото» from the last scan, minus kept and deleted photos.
    var junkCount = 0
    var junkBytes: Int64 = 0

    static func measureDetails() -> HomeLibraryNumbers {
        var numbers = HomeLibraryNumbers()
        numbers.measureSimilar()
        guard !Task.isCancelled else { return numbers }
        numbers.measureJunk()
        return numbers
    }

    /// Mirrors what «Похожие» would suggest deleting: all but the best, minus the user's choices.
    private mutating func measureSimilar() {
        guard let result = SimilarSnapshot.restore() else { return }
        let decisions = SimilarDecisions.load()

        let groups: [SimilarGroup] = (result.duplicates + result.similar).compactMap { group in
            var group = group
            if let chosen = group.photos.first(where: { decisions.best.contains($0.id) }) {
                group.bestID = chosen.id
            }
            return decisions.isResolved(group) ? nil : group
        }
        let protected = Set(groups.map(\.bestID))

        var counted = Set<String>()
        for group in groups {
            let extra = group.photos.filter { decisions.suggestsDeleting($0, in: group, protected: protected) }
            guard !extra.isEmpty else { continue }
            similarGroups += 1
            for photo in extra where counted.insert(photo.id).inserted {
                similarBytes += photo.bytes
            }
        }
    }

    private mutating func measureJunk() {
        let cache = JunkCache.load()
        guard !cache.entries.isEmpty else { return }
        let kept = JunkKept.load()

        var sizes: [String: Int64] = [:]
        for (id, metrics) in cache.entries where !kept.contains(id) && JunkScanner.category(of: metrics) != nil {
            sizes[id] = metrics.bytes ?? 0
        }
        guard !sizes.isEmpty else { return }

        // Only photos still in the library: deleted ones linger in the cache until the next scan.
        var count = 0
        var bytes: Int64 = 0
        PHAsset.fetchAssets(withLocalIdentifiers: Array(sizes.keys), options: nil).enumerateObjects { asset, _, _ in
            count += 1
            bytes += sizes[asset.localIdentifier] ?? 0
        }
        junkCount = count
        junkBytes = bytes
    }
}

// MARK: - Advisor

/// Keeps the home screen's suggestions fresh. Lives for the whole session,
/// so coming back to the home screen shows the last answer at once while a new one is measured.
///
/// Suggestions form a deck: the best one leads, the rest wait behind it — swipe to browse.
/// «Не сейчас» hides one for a while, and one that keeps being ignored steps to the back
/// on its own (see `RecommendationHistory`).
@Observable
final class HomeAdvisor {
    static let shared = HomeAdvisor()

    /// Every suggestion worth making now, best first.
    private(set) var deck: [HomeRecommendation] = []
    /// The one on top of the deck.
    private(set) var focusIndex = 0
    /// Just put off — shown with «Вернуть» until `settleSkip()`.
    private(set) var skipped: SkippedRecommendation?
    /// Space left on the device, when it's running out — said above the recommendation.
    private(set) var lowStorage: DeviceStorage?
    /// What the last «Похожие» scan can free, once it's worth a word on the tile (≥ 1 ГБ).
    private(set) var similarSavings: Int64?

    var recommendation: HomeRecommendation? {
        deck.indices.contains(focusIndex) ? deck[focusIndex] : nil
    }

    /// Whether the card has anything to show.
    var isVisible: Bool { !deck.isEmpty || skipped != nil }

    @ObservationIgnored private var history = RecommendationHistory.load()
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var lastRefresh: Date?

    /// Below this the «Похожие» tile stays quiet — small figures are noise there.
    private static let tileSavingsThreshold: Int64 = 1_000_000_000

    /// Back after this long, it's a new visit: the deck starts over from its best card.
    private static let visitGap: TimeInterval = 30 * 60

    init() {}

    /// A fixed deck for previews.
    init(preview deck: [HomeRecommendation], lowStorage: DeviceStorage? = nil) {
        self.deck = deck
        self.lowStorage = lowStorage
        self.lastRefresh = .now
    }

    func refresh() {
        guard refreshing == nil else { return }
        let now = Date.now
        let isNewVisit = lastRefresh.map { now.timeIntervalSince($0) > Self.visitGap } ?? true
        lastRefresh = now

        refreshing = Task {
            let numbers = await LibraryMeasurements.shared.numbers()
            let storage = DeviceStorage.current()
            lowStorage = storage?.isLow == true ? storage : nil
            var savings = numbers.similarBytes
            var options = Self.options(from: numbers)
            #if DEBUG
            // `-demoRecommendations`: a full deck in an empty Simulator library.
            if ProcessInfo.processInfo.arguments.contains("-demoRecommendations") {
                options = Self.demoOptions
                savings = 1_400_000_000
            }
            #endif
            similarSavings = savings >= Self.tileSavingsThreshold ? savings : nil
            rebuild(from: options, isNewVisit: isNewVisit, now: .now)
            refreshing = nil
        }
    }

    // MARK: Deck

    /// Fresh suggestions first, ones resting after being ignored last; hidden ones left out.
    /// Within a visit the card on top stays put — a refresh only updates the figures.
    private func rebuild(from options: [Option], isNewVisit: Bool, now: Date) {
        let ordered = options
            .filter { !history.isSnoozed($0.recommendation.kind, at: now) }
            .sorted { lhs, rhs in
                let lhsResting = history.isResting(lhs.recommendation.kind, at: now)
                let rhsResting = history.isResting(rhs.recommendation.kind, at: now)
                if lhsResting != rhsResting { return !lhsResting }
                return lhs.weight > rhs.weight
            }
            .map(\.recommendation)

        let kept = isNewVisit ? nil : recommendation?.kind
        deck = ordered
        focusIndex = kept.flatMap { kind in ordered.firstIndex { $0.kind == kind } } ?? 0

        if isNewVisit, let lead = ordered.first {
            history.noteLead(lead.kind, at: now)
            history.save()
        }
    }

    /// Brings the next (or previous) suggestion to the top.
    func step(by delta: Int) {
        guard deck.count > 1 else { return }
        focusIndex = ((focusIndex + delta) % deck.count + deck.count) % deck.count
    }

    /// «Не сейчас» on the card on top.
    func skipCurrent() {
        guard skipped == nil, let current = recommendation else { return }
        let snooze = history.snooze(current.kind, at: .now)
        history.save()

        let position = focusIndex
        deck.remove(at: position)
        focusIndex = deck.isEmpty ? 0 : position % deck.count
        skipped = SkippedRecommendation(
            recommendation: current,
            snooze: snooze,
            position: position,
            hasNext: !deck.isEmpty
        )
    }

    /// «Вернуть»: the suggestion is back on top, as if nothing happened.
    func undoSkip() {
        guard let skipped else { return }
        history.restore(skipped.recommendation.kind, to: skipped.snooze.previous)
        history.save()

        let position = min(skipped.position, deck.count)
        deck.insert(skipped.recommendation, at: position)
        focusIndex = position
        self.skipped = nil
    }

    /// The undo window is over: the next suggestion takes the top.
    func settleSkip() {
        skipped = nil
    }

    /// A mode was opened, from the card or a tile.
    func didOpen(_ mode: AppMode) {
        settleSkip()
        history.noteOpened(mode)
        history.save()
    }

    #if DEBUG
    private static let demoOptions: [Option] = [
        (1_100_000_000, HomeRecommendation(kind: .similar, title: "Похожие и дубли", value: "1,1 ГБ", detail: "38\u{00A0}групп")),
        (4_200_000_000, HomeRecommendation(kind: .heavyVideos, title: "Тяжёлые видео", value: "4,2 ГБ", detail: "12\u{00A0}роликов")),
        (640_000_000, HomeRecommendation(kind: .junk, title: "Неудачные кадры", value: "640 МБ", detail: "214\u{00A0}снимков")),
        (0, HomeRecommendation(kind: .dailyPortion, title: "Порция на сегодня", value: "50\u{00A0}фото", detail: "≈\u{00A0}3\u{00A0}мин")),
    ]
    #endif

    // MARK: Choosing

    private typealias Option = (weight: Int64, recommendation: HomeRecommendation)

    /// Above these, a mode is worth suggesting.
    private enum Threshold {
        static let heavyVideoBytes: Int64 = 300_000_000
        static let similarBytes: Int64 = 100_000_000
        static let similarGroups = 5
        static let junkCount = 10
        static let screenshots = 15
        static let freshPhotos = 60
    }

    /// New series aren't measured yet; weigh them like a mid-size cleanup.
    private static let freshSeriesWeight: Int64 = 250_000_000
    /// A calm swipe takes about this long.
    private static let secondsPerSwipe = 4.0

    /// Every mode worth suggesting, weighed by the space it frees. Modes whose free daily
    /// limit is used up are skipped, so the card never leads into a locked screen.
    private static func options(from numbers: HomeLibraryNumbers) -> [Option] {
        let photosQuota = DailySwipeQuota.photos
        let videosQuota = DailySwipeQuota.videos
        let similarQuota = DailySwipeQuota.similarGroups
        [photosQuota, videosQuota, similarQuota].forEach { $0.rollOverIfNeeded() }

        let digest = numbers.digest
        var options: [Option] = []

        if !videosQuota.isExhausted, digest.heavyVideoBytes >= Threshold.heavyVideoBytes {
            let count = digest.heavyVideoCount
            options.append((digest.heavyVideoBytes, HomeRecommendation(
                kind: .heavyVideos,
                title: "Тяжёлые видео",
                value: DS.Format.bytes(digest.heavyVideoBytes),
                detail: "\(count)\u{00A0}\(DS.Format.plural(count, "ролик", "ролика", "роликов"))"
            )))
        }

        if !similarQuota.isExhausted {
            if numbers.similarBytes >= Threshold.similarBytes || numbers.similarGroups >= Threshold.similarGroups {
                let count = numbers.similarGroups
                options.append((numbers.similarBytes, HomeRecommendation(
                    kind: .similar,
                    title: "Похожие и дубли",
                    value: DS.Format.bytes(numbers.similarBytes),
                    detail: "\(count)\u{00A0}\(DS.Format.plural(count, "группа", "группы", "групп"))"
                )))
            } else if digest.recentPhotos >= Threshold.freshPhotos {
                options.append((freshSeriesWeight, HomeRecommendation(
                    kind: .freshSeries,
                    title: "Серии новых кадров",
                    value: "\(digest.recentPhotos)\u{00A0}фото",
                    detail: "за\u{00A0}3\u{00A0}дня"
                )))
            }
        }

        if numbers.junkCount >= Threshold.junkCount {
            let count = numbers.junkCount
            options.append((numbers.junkBytes, HomeRecommendation(
                kind: .junk,
                title: "Неудачные кадры",
                value: DS.Format.bytes(numbers.junkBytes),
                detail: "\(count)\u{00A0}\(DS.Format.plural(count, "снимок", "снимка", "снимков"))"
            )))
        }

        if !photosQuota.isExhausted, digest.weekScreenshots >= Threshold.screenshots {
            let count = digest.weekScreenshots
            options.append((digest.weekScreenshotBytes, HomeRecommendation(
                kind: .screenshots,
                title: "Скриншоты за неделю",
                value: DS.Format.bytes(digest.weekScreenshotBytes),
                detail: "\(count)\u{00A0}\(DS.Format.plural(count, "скриншот", "скриншота", "скриншотов"))"
            )))
        }

        // Today's swipe portion keeps the habit going: the last card in the deck,
        // or the only one when nothing big stands out.
        guard !photosQuota.isExhausted else { return options }
        // Premium past today's goal (or with none) swipes freely: offer a fresh round.
        let portion = photosQuota.allowance == .max ? 50 : photosQuota.remaining
        guard portion > 0 else { return options }
        let minutes = max(1, Int((Double(portion) * secondsPerSwipe / 60).rounded()))
        options.append((0, HomeRecommendation(
            kind: .dailyPortion,
            title: "Порция на сегодня",
            value: "\(portion)\u{00A0}фото",
            detail: "≈\u{00A0}\(minutes)\u{00A0}мин"
        )))
        return options
    }
}
