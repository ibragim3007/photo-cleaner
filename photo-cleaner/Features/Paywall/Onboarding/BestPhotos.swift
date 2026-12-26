import Photos
import Vision

/// The user's own good photos for the page with the price: what the space is freed for.
///
/// Favourites first, then what Vision finds beautiful; never a document, a receipt or a page of
/// text. One photo per shoot, from different months while there are enough. Only a sample of
/// the library is looked at, on one thread and from local previews, so it's done long before
/// the paywall comes up: the library page starts it, `PaywallPhotos` picks it up.
@MainActor
final class BestPhotos {
    typealias Sample = LibraryCleanupEstimate.Sample

    static let shared = BestPhotos()

    private var task: Task<[Sample], Never>?
    /// What the pick was made with: full access given later is worth another look.
    private var access: PHAuthorizationStatus?

    private nonisolated static let rememberedKey = "paywall.bestPhotos"

    /// The last pick, kept between launches: the paywall that opens by itself on launch has no time
    /// for a new one. Leaves out the finds shown as clutter; some may be deleted since.
    func remembered(besides samples: LibraryCleanupEstimate.Samples) -> [Sample] {
        let clutter = Self.clutter(samples)
        return (UserDefaults.standard.stringArray(forKey: Self.rememberedKey) ?? [])
            .map { Sample(picture: .asset($0)) }
            .filter { !clutter.contains($0.picture) }
    }

    private static func clutter(_ samples: LibraryCleanupEstimate.Samples) -> Set<LibraryCleanupEstimate.Picture> {
        Set((samples.series.dropFirst() + samples.livePhotos).map(\.picture))
    }

    /// The pick, started now if the library page hasn't already.
    /// - Parameter samples: the finds shown as clutter — those don't come back as the best ones.
    @discardableResult
    func start(besides samples: LibraryCleanupEstimate.Samples) -> Task<[Sample], Never> {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if let task, access == status { return task }
        task?.cancel()
        access = status
        guard status == .authorized || status == .limited else {
            let none = Task<[Sample], Never> { [] }
            task = none
            return none
        }
        let clutter = Self.clutter(samples)
        let started = Task.detached(priority: .utility) {
            let picked = BestPhotoPicker.pick(besides: clutter)
            if !Task.isCancelled, !picked.isEmpty {
                let ids = picked.compactMap { sample -> String? in
                    if case .asset(let id) = sample.picture { id } else { nil }
                }
                UserDefaults.standard.set(ids, forKey: Self.rememberedKey)
            }
            return picked
        }
        task = started
        return started
    }
}

/// Choosing the photos. Synchronous, for a background thread.
nonisolated enum BestPhotoPicker {
    struct Shot: Equatable, Sendable {
        let id: String
        let date: Date
        var isFavorite = false
        /// Vision's overall score, −1…1.
        var score: Float = 0
    }

    /// A few more than the fan holds: some may be deleted in the try-out swipes.
    static let count = 7
    /// Fewer than this don't make a fan, so plainer photos join in.
    static let enough = 3
    /// How many photos Vision looks at, of each sort.
    private static let favoritesChecked = 24
    private static let othersChecked = 40
    /// From here up a photo counts as a good one. A favourite is good because the user says so,
    /// unless it's plainly a blur (`JunkScanner.blurAesthetics`).
    private static let goodScore: Float = 0.2
    /// Photos taken closer than this are one shoot.
    private static let shootGap: TimeInterval = 3 * 3600
    /// Pictures saved from messengers are smaller than what the camera takes.
    private static let cameraPixels = 3_000_000
    private static let widestAspect = 2.0

    static func pick(besides clutter: Set<LibraryCleanupEstimate.Picture>) -> [LibraryCleanupEstimate.Sample] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        var favorites: [Shot] = []
        var others: [Shot] = []
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, stop in
            if Task.isCancelled { stop.pointee = true }
            guard let date = asset.creationDate,
                  !asset.mediaSubtypes.contains(.photoScreenshot),
                  !clutter.contains(.asset(asset.localIdentifier))
            else { return }
            let long = max(asset.pixelWidth, asset.pixelHeight), short = min(asset.pixelWidth, asset.pixelHeight)
            guard short > 0, Double(long) / Double(short) <= widestAspect else { return }
            if asset.isFavorite {
                favorites.append(Shot(id: asset.localIdentifier, date: date, isFavorite: true))
            } else if long * short >= cameraPixels {
                others.append(Shot(id: asset.localIdentifier, date: date))
            }
        }

        let candidates = spread(onePerShoot(favorites), favoritesChecked) + spread(onePerShoot(others), othersChecked)
        var assets: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: candidates.map(\.id), options: nil).enumerateObjects { asset, _, _ in
            assets[asset.localIdentifier] = asset
        }

        var scored: [Shot] = []
        for var shot in candidates {
            if Task.isCancelled { return [] }
            autoreleasepool {
                guard let asset = assets[shot.id], let image = PhotoFingerprint.image(for: asset, side: 512) else { return }
                let verdict = JunkScanner.inspect(image)
                guard let score = verdict.aesthetics, !verdict.isUtility, !verdict.hasText else { return }
                shot.score = score
                scored.append(shot)
            }
        }
        return best(of: scored).map { .init(picture: .asset($0.id)) }
    }

    /// The photos to show, the best one first.
    static func best(of shots: [Shot], calendar: Calendar = .current) -> [Shot] {
        let ranked = shots
            .filter { $0.score > JunkScanner.blurAesthetics }
            .sorted { ($0.isFavorite ? 1 : 0, $0.score) > ($1.isFavorite ? 1 : 0, $1.score) }
        var picked: [Shot] = []

        func take(upTo limit: Int, where fits: (Shot) -> Bool) {
            for shot in ranked where picked.count < limit && fits(shot) {
                guard !picked.contains(where: { abs($0.date.timeIntervalSince(shot.date)) <= shootGap }) else { continue }
                picked.append(shot)
            }
        }
        func isGood(_ shot: Shot) -> Bool { shot.isFavorite || shot.score >= goodScore }

        take(upTo: count) { shot in
            isGood(shot) && !picked.contains { calendar.isDate($0.date, equalTo: shot.date, toGranularity: .month) }
        }
        take(upTo: count, where: isGood)
        take(upTo: enough) { _ in true }
        return picked
    }

    /// The first photo of every shoot; `shots` go in order of time.
    static func onePerShoot(_ shots: [Shot]) -> [Shot] {
        var kept: [Shot] = []
        var last: Date?
        for shot in shots {
            if let last, abs(last.timeIntervalSince(shot.date)) <= shootGap { continue }
            kept.append(shot)
            last = shot.date
        }
        return kept
    }

    /// `count` items evenly from the whole list, both ends included.
    static func spread<T>(_ items: [T], _ count: Int) -> [T] {
        guard count > 1, items.count > count else { return items }
        return (0..<count).map { items[$0 * (items.count - 1) / (count - 1)] }
    }
}
