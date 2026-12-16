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
    /// «Сжатие фото» can drop it and keep the still. `bytes` is just the paired videos.
    var livePhotos = Group()
    /// Every screenshot.
    var screenshots = Group()

    var bytes: Int64 {
        heavyVideos.bytes + compressibleVideos.bytes + series.bytes + livePhotos.bytes + screenshots.bytes
    }

    /// Below this the report says the library is already in good shape.
    static let worthMentioning: Int64 = 50_000_000

    /// Photos this close together count as one series.
    private static let seriesGap: TimeInterval = 2
    /// Smaller videos aren't worth compressing.
    static let compressibleVideoMinimum: Int64 = 20_000_000
    /// Share «Сжатие видео» cuts at its default setting (`VideoCompressViewModel.reduction`).
    private static let videoCompressionSaving = 0.5

    static func measure() -> LibraryCleanupEstimate {
        var estimate = LibraryCleanupEstimate()
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return estimate }

        PHAsset.fetchAssets(with: .video, options: nil).enumerateObjects { asset, _, _ in
            let bytes = AssetIndex.shared.bytes(of: asset)
            if bytes >= LibraryDigest.heavyVideoThreshold {
                estimate.heavyVideos.count += 1
                estimate.heavyVideos.bytes += bytes
            } else if bytes >= compressibleVideoMinimum {
                estimate.compressibleVideos.count += 1
                estimate.compressibleVideos.bytes += Int64(Double(bytes) * videoCompressionSaving)
            }
        }

        let screenshot = PHAssetMediaSubtype.photoScreenshot.rawValue
        let shots = PHFetchOptions()
        shots.predicate = NSPredicate(
            format: "mediaType == %d AND (mediaSubtypes & %d) != 0",
            PHAssetMediaType.image.rawValue, screenshot
        )
        PHAsset.fetchAssets(with: shots).enumerateObjects { asset, _, _ in
            estimate.screenshots.count += 1
            estimate.screenshots.bytes += AssetIndex.shared.bytes(of: asset)
        }

        let photos = PHFetchOptions()
        photos.predicate = NSPredicate(
            format: "mediaType == %d AND (mediaSubtypes & %d) == 0",
            PHAssetMediaType.image.rawValue, screenshot
        )
        photos.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]

        // A series is a run of photos close in time; each one's whole size and Live part.
        var run: [(bytes: Int64, live: Int64)] = []
        var last: Date?
        func closeRun() {
            guard let kept = run.indices.max(by: { run[$0].bytes < run[$1].bytes }) else { return }
            for (index, photo) in run.enumerated() where index != kept {
                estimate.series.count += 1
                estimate.series.bytes += photo.bytes
            }
            // The kept frame stays, but its Live part can still go.
            if run[kept].live > 0 {
                estimate.livePhotos.count += 1
                estimate.livePhotos.bytes += run[kept].live
            }
            run.removeAll(keepingCapacity: true)
        }
        PHAsset.fetchAssets(with: photos).enumerateObjects { asset, _, _ in
            guard let date = asset.creationDate else {
                closeRun()
                last = nil
                return
            }
            if let last, date.timeIntervalSince(last) > seriesGap { closeRun() }
            let sizes = AssetIndex.shared.sizes(of: asset)
            run.append((sizes.bytes, sizes.pairedVideoBytes))
            last = date
        }
        closeRun()
        AssetIndex.shared.save()
        return estimate
    }

    /// How many new photos the space would hold, at this library's own average photo
    /// (kept within 1,5–8 MB), rounded: 2 600, not 2 613.
    static func photosWorth(_ bytes: Int64, in breakdown: MediaBreakdown) -> Int {
        let stills = [MediaBreakdown.Kind.photos, .live].reduce(into: Group()) {
            $0.count += breakdown.bucket($1).count
            $0.bytes += breakdown.bucket($1).bytes
        }
        let average = stills.count > 0 ? stills.bytes / Int64(stills.count) : 3_000_000
        let perPhoto = min(max(average, 1_500_000), 8_000_000)
        let raw = Int(bytes / perPhoto)
        let step = raw >= 1_000 ? 100 : (raw >= 100 ? 10 : 1)
        return (raw + step / 2) / step * step
    }
}
