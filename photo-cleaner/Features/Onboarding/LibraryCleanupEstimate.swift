import Photos

/// A first, rough answer to «сколько можно освободить», for the onboarding report.
///
/// Read from metadata and the sizes `LibraryStats` has just put in `AssetIndex`, so it takes
/// a moment even on a big library — no pixels, no Vision. The real modes then find the exact set.
nonisolated struct LibraryCleanupEstimate: Sendable, Equatable {
    struct Group: Sendable, Equatable {
        var count = 0
        var bytes: Int64 = 0
    }

    /// Videos of 100 MB and up — deleted whole.
    var heavyVideos = Group()
    /// Videos from `compressibleVideoMinimum` up to the heavy ones: what «Сжатие видео»
    /// at its default setting takes off them (`bytes` is the saving, not their size).
    var compressibleVideos = Group()
    /// Extra frames of a series: photos taken within a couple of seconds of each other
    /// (bursts, «one more just in case», imported doubles). One per series is left out — the biggest.
    var series = Group()
    /// The moving part of Live Photos that stay (not already counted as extra frames):
    /// «Live в обычные» drops it and keeps the still. `bytes` is just the paired videos.
    var livePhotos = Group()
    /// Every Live Photo the «Live в обычные» screen lists and what they all free — Home's row.
    /// Extra frames of a series are in here too, so it's not part of `bytes`.
    var allLivePhotos = Group()
    /// Every screenshot.
    var screenshots = Group()
    /// Every video, whole size — Home's «Свайп видео» tile. Not part of `bytes`.
    var videos = Group()
    /// The whole library, everything in it. Not part of `bytes`.
    var library = Group()
    /// A few of the user's own finds, for the onboarding paywall to show.
    var samples = Samples()

    /// Photos in the library, screenshots included.
    var photoCount: Int { library.count - videos.count }

    var bytes: Int64 {
        heavyVideos.bytes + compressibleVideos.bytes + series.bytes + livePhotos.bytes + screenshots.bytes
    }

    /// A picture to show: the user's own, or a bundled one in demos.
    enum Picture: Hashable, Sendable {
        case asset(String)
        case bundled(String)
    }

    struct Sample: Hashable, Sendable {
        let picture: Picture
        var bytes: Int64 = 0
    }

    /// What stands for each kind of clutter: the heaviest videos, one real series, the latest screenshots.
    struct Samples: Sendable, Equatable {
        /// Heaviest first, from `compressibleVideoMinimum` up.
        var videos: [Sample] = []
        /// Frames of one series, the one that stays first.
        var series: [Sample] = []
        /// The latest ones: Home's «скриншоты за неделю».
        var screenshots: [Sample] = []
        /// Ones from months ago, for the paywall: a fresh screenshot is often still needed,
        /// and may be a chat or a bank.
        var oldScreenshots: [Sample] = []
        var livePhotos: [Sample] = []
        /// The latest photos, for a library with nothing to clear.
        var recent: [Sample] = []
        /// The user's good photos, for the page with the price. Only demos fill it in here:
        /// measured libraries get theirs from `BestPhotos`, which takes a look at the pixels.
        var best: [Sample] = []
    }

    private static let samplesPerKind = 4

    /// Below this the report says the library is already in good shape.
    static let worthMentioning: Int64 = 50_000_000

    /// Photos this close together count as one series.
    private static let seriesGap: TimeInterval = 2
    /// Smaller videos aren't worth compressing.
    static let compressibleVideoMinimum: Int64 = 20_000_000
    /// Share «Сжатие видео» cuts at its default setting (`VideoCompressViewModel.reduction`).
    private static let videoCompressionSaving = 0.5

    /// A screenshot this old has done its job.
    private static let oldScreenshotMonths = 3

    /// Screenshots to show as clutter: the newest of the old ones, or simply the oldest there are
    /// when too few have aged. `shots` go newest first.
    static func oldScreenshots(
        _ shots: [(sample: Sample, date: Date?)], now: Date = .now, calendar: Calendar = .current
    ) -> [Sample] {
        let cutoff = calendar.date(byAdding: .month, value: -oldScreenshotMonths, to: now) ?? now
        let old = shots.filter { ($0.date ?? .distantPast) < cutoff }
        let shown = old.count >= min(samplesPerKind, shots.count)
            ? Array(old.prefix(samplesPerKind))
            : shots.suffix(samplesPerKind).reversed()
        return shown.map(\.sample)
    }

    static func measure() -> LibraryCleanupEstimate {
        var estimate = LibraryCleanupEstimate()
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return estimate }

        PHAsset.fetchAssets(with: .video, options: nil).enumerateObjects { asset, _, _ in
            let bytes = AssetIndex.shared.bytes(of: asset)
            estimate.videos.count += 1
            estimate.videos.bytes += bytes
            if bytes >= compressibleVideoMinimum {
                estimate.samples.videos.append(Sample(picture: .asset(asset.localIdentifier), bytes: bytes))
            }
            if bytes >= LibraryDigest.heavyVideoThreshold {
                estimate.heavyVideos.count += 1
                estimate.heavyVideos.bytes += bytes
            } else if bytes >= compressibleVideoMinimum {
                estimate.compressibleVideos.count += 1
                estimate.compressibleVideos.bytes += Int64(Double(bytes) * videoCompressionSaving)
            }
        }

        estimate.samples.videos = Array(estimate.samples.videos.sorted { $0.bytes > $1.bytes }.prefix(samplesPerKind))

        let screenshot = PHAssetMediaSubtype.photoScreenshot.rawValue
        let shots = PHFetchOptions()
        shots.predicate = NSPredicate(
            format: "mediaType == %d AND (mediaSubtypes & %d) != 0",
            PHAssetMediaType.image.rawValue, screenshot
        )
        shots.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var allShots: [(sample: Sample, date: Date?)] = []
        PHAsset.fetchAssets(with: shots).enumerateObjects { asset, _, _ in
            let bytes = AssetIndex.shared.bytes(of: asset)
            estimate.screenshots.count += 1
            estimate.screenshots.bytes += bytes
            allShots.append((Sample(picture: .asset(asset.localIdentifier), bytes: bytes), asset.creationDate))
        }
        estimate.samples.screenshots = allShots.prefix(samplesPerKind).map(\.sample)
        estimate.samples.oldScreenshots = oldScreenshots(allShots)

        let photos = PHFetchOptions()
        photos.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        photos.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]

        // A series is a run of photos close in time; each one's whole size and Live part.
        var run: [(id: String, size: CGSize, bytes: Int64, live: Int64)] = []
        var last: Date?
        var photosTotal = Group()
        var recent: [Sample] = []
        func closeRun() {
            guard let keeper = run.indices.max(by: { run[$0].bytes < run[$1].bytes }) else { return }
            // The longest series is the one to show, the newest among equals. Frames of one size
            // only: photos imported together share a time too, but rarely look alike.
            let alike = run.enumerated().filter { $0.offset != keeper && $0.element.size == run[keeper].size }.map(\.element)
            let shown = Array(([run[keeper]] + alike).prefix(samplesPerKind))
            if shown.count > 1, shown.count >= estimate.samples.series.count {
                estimate.samples.series = shown.map { Sample(picture: .asset($0.id), bytes: $0.bytes) }
            }
            for (index, photo) in run.enumerated() where index != keeper {
                estimate.series.count += 1
                estimate.series.bytes += photo.bytes
            }
            // The kept frame stays, but its Live part can still go.
            if run[keeper].live > 0 {
                estimate.livePhotos.count += 1
                estimate.livePhotos.bytes += run[keeper].live
                estimate.samples.livePhotos.append(Sample(picture: .asset(run[keeper].id), bytes: run[keeper].live))
                if estimate.samples.livePhotos.count > samplesPerKind { estimate.samples.livePhotos.removeFirst() }
            }
            run.removeAll(keepingCapacity: true)
        }
        PHAsset.fetchAssets(with: photos).enumerateObjects { asset, _, _ in
            // Left out here, not in the predicate: `(mediaSubtypes & bit) == 0` also drops
            // every plain photo, the ones Photos keeps no subtype for.
            guard !asset.mediaSubtypes.contains(.photoScreenshot) else { return }
            let sizes = AssetIndex.shared.sizes(of: asset)
            photosTotal.count += 1
            photosTotal.bytes += sizes.bytes
            if let live = PhotoLibraryScan.livePhoto(for: asset) {
                estimate.allLivePhotos.count += 1
                estimate.allLivePhotos.bytes += live.liveSavings
            }
            recent.append(Sample(picture: .asset(asset.localIdentifier), bytes: sizes.bytes))
            if recent.count > samplesPerKind + 1 { recent.removeFirst() }
            guard let date = asset.creationDate else {
                closeRun()
                last = nil
                return
            }
            if let last, date.timeIntervalSince(last) > seriesGap { closeRun() }
            run.append((
                asset.localIdentifier, CGSize(width: asset.pixelWidth, height: asset.pixelHeight),
                sizes.bytes, sizes.pairedVideoBytes
            ))
            last = date
        }
        closeRun()
        estimate.samples.recent = recent.reversed()
        estimate.library.count = estimate.videos.count + estimate.screenshots.count + photosTotal.count
        estimate.library.bytes = estimate.videos.bytes + estimate.screenshots.bytes + photosTotal.bytes
        AssetIndex.shared.save()
        return estimate
    }

    /// What one new photo takes, for «место для N новых фото».
    static let bytesPerPhoto: Int64 = 2_500_000

    /// How many new photos the space would hold, at `bytesPerPhoto` each, rounded:
    /// 2 600, not 2 613. The onboarding report and every paywall say it the same way.
    static func photosWorth(_ bytes: Int64) -> Int {
        let raw = Int(bytes / bytesPerPhoto)
        let step = raw >= 1_000 ? 100 : (raw >= 100 ? 10 : 1)
        return (raw + step / 2) / step * step
    }

    // MARK: Samples

    /// A full library, for previews and the demo launches in the Simulator's near-empty one.
    static let demo: LibraryCleanupEstimate = {
        var estimate = LibraryCleanupEstimate(
            heavyVideos: .init(count: 14, bytes: 6_400_000_000),
            compressibleVideos: .init(count: 96, bytes: 2_300_000_000),
            series: .init(count: 320, bytes: 1_100_000_000),
            livePhotos: .init(count: 1_480, bytes: 2_700_000_000),
            allLivePhotos: .init(count: 1_610, bytes: 2_900_000_000),
            screenshots: .init(count: 740, bytes: 1_900_000_000),
            videos: .init(count: 1_240, bytes: 21_400_000_000),
            library: .init(count: 13_480, bytes: 47_600_000_000)
        )
        func samples(_ names: [String], bytes: [Int64] = []) -> [Sample] {
            names.enumerated().map { Sample(picture: .bundled($1), bytes: bytes.indices.contains($0) ? bytes[$0] : 0) }
        }
        estimate.samples = Samples(
            videos: samples(["story-sea", "story-canoe", "story-waterfall"], bytes: [1_240_000_000, 860_000_000, 710_000_000]),
            series: samples(["story-pug", "story-pug-blur", "story-pug-dark"]),
            screenshots: samples(["story-alley", "story-fjord", "story-hiker"]),
            oldScreenshots: samples(["story-alley", "story-fjord", "story-hiker"]),
            livePhotos: samples(["intro-15", "intro-02"]),
            recent: samples(["story-fjord", "story-pug", "story-canoe", "story-hiker", "story-sea"]),
            best: samples(["story-pug", "story-fjord", "story-hiker", "story-sea", "story-canoe"])
        )
        return estimate
    }()
}
