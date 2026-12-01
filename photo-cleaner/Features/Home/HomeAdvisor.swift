import Foundation
import Observation
import Photos

// MARK: - Recommendation

/// The one mode worth opening right now, with the figure that makes it worth it.
struct HomeRecommendation: Equatable, Identifiable {
    enum Kind: String {
        case heavyVideos, similar, freshSeries, junk, screenshots, dailyPortion
    }

    let kind: Kind
    let mode: AppMode
    let title: String
    /// The emphasized figure: «4,2 ГБ», «50 фото».
    let value: String
    /// What the figure is about: «12 роликов».
    let detail: String

    var id: Kind { kind }
}

// MARK: - Measuring

/// What's waiting in each mode, read from metadata and the last scans' caches —
/// nothing here decodes a photo, so it's quick enough for every visit to the home screen.
nonisolated struct HomeLibraryNumbers: @unchecked Sendable {
    var digest = LibraryDigest()

    /// «Похожие»: open groups from the last scan and what their suggested deletions free.
    var similarGroups = 0
    var similarBytes: Int64 = 0

    /// «Мусорные фото» from the last scan, minus kept and deleted photos.
    var junkCount = 0
    var junkBytes: Int64 = 0

    static func measure(keptVideos: Set<String>) -> HomeLibraryNumbers {
        var numbers = HomeLibraryNumbers()
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return numbers }

        numbers.digest = LibraryDigest.make(keptVideos: keptVideos)
        numbers.measureSimilar()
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

/// Keeps the home screen's recommendation fresh. Lives for the whole session,
/// so coming back to the home screen shows the last answer at once while a new one is measured.
@Observable
final class HomeAdvisor {
    static let shared = HomeAdvisor()

    private(set) var recommendation: HomeRecommendation?
    /// Space left on the device, when it's running out — said above the recommendation.
    private(set) var lowStorage: DeviceStorage?

    @ObservationIgnored private var refreshing: Task<Void, Never>?

    func refresh() {
        guard refreshing == nil else { return }
        let keptVideos = KeptMediaStore.videos.ids
        refreshing = Task {
            let numbers = await Task.detached(priority: .userInitiated) {
                HomeLibraryNumbers.measure(keptVideos: keptVideos)
            }.value
            let storage = DeviceStorage.current()
            lowStorage = storage?.isLow == true ? storage : nil
            recommendation = Self.pick(from: numbers)
            refreshing = nil
        }
    }

    // MARK: Choosing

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

    /// The mode that frees the most space. Modes whose free daily limit is used up
    /// are skipped, so the card never leads into a locked screen.
    private static func pick(from numbers: HomeLibraryNumbers) -> HomeRecommendation? {
        let photosQuota = DailySwipeQuota.photos
        let videosQuota = DailySwipeQuota.videos
        let similarQuota = DailySwipeQuota.similarGroups
        [photosQuota, videosQuota, similarQuota].forEach { $0.rollOverIfNeeded() }

        let digest = numbers.digest
        var options: [(weight: Int64, recommendation: HomeRecommendation)] = []

        if !videosQuota.isExhausted, digest.heavyVideoBytes >= Threshold.heavyVideoBytes {
            let count = digest.heavyVideoCount
            options.append((digest.heavyVideoBytes, HomeRecommendation(
                kind: .heavyVideos,
                mode: .swipeVideos,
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
                    mode: .similarPhotos,
                    title: "Похожие и дубли",
                    value: DS.Format.bytes(numbers.similarBytes),
                    detail: "\(count)\u{00A0}\(DS.Format.plural(count, "группа", "группы", "групп"))"
                )))
            } else if digest.recentPhotos >= Threshold.freshPhotos {
                options.append((freshSeriesWeight, HomeRecommendation(
                    kind: .freshSeries,
                    mode: .similarPhotos,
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
                mode: .junkPhotos,
                title: "Неудачные кадры",
                value: DS.Format.bytes(numbers.junkBytes),
                detail: "\(count)\u{00A0}\(DS.Format.plural(count, "снимок", "снимка", "снимков"))"
            )))
        }

        if !photosQuota.isExhausted, digest.weekScreenshots >= Threshold.screenshots {
            let count = digest.weekScreenshots
            options.append((digest.weekScreenshotBytes, HomeRecommendation(
                kind: .screenshots,
                mode: .swipePhotos,
                title: "Скриншоты за неделю",
                value: DS.Format.bytes(digest.weekScreenshotBytes),
                detail: "\(count)\u{00A0}\(DS.Format.plural(count, "скриншот", "скриншота", "скриншотов"))"
            )))
        }

        if let best = options.max(by: { $0.weight < $1.weight }) {
            return best.recommendation
        }

        // Nothing big stands out: today's swipe portion keeps the habit going.
        guard !photosQuota.isExhausted else { return nil }
        // Premium past today's goal (or with none) swipes freely: offer a fresh round.
        let portion = photosQuota.allowance == .max ? 50 : photosQuota.remaining
        guard portion > 0 else { return nil }
        let minutes = max(1, Int((Double(portion) * secondsPerSwipe / 60).rounded()))
        return HomeRecommendation(
            kind: .dailyPortion,
            mode: .swipePhotos,
            title: "Порция на сегодня",
            value: "\(portion)\u{00A0}фото",
            detail: "≈\u{00A0}\(minutes)\u{00A0}мин"
        )
    }
}
