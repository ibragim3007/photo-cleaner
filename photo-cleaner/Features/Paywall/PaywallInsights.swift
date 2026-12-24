import Foundation

/// The user's own numbers for the paywall: how full the iPhone is and what Premium would free.
/// Read from metadata and the last scans' caches (see `HomeLibraryNumbers`), so it's quick.
struct PaywallInsights: Equatable {
    /// One kind of clutter, with what clearing it gives back.
    struct Category: Equatable, Identifiable {
        enum Kind: String { case videos, similar, junk, screenshots, compress, live }

        let kind: Kind
        let title: String
        /// «12 роликов», «46 групп».
        let detail: String
        let bytes: Int64

        var id: Kind { kind }

        var swatch: DS.Swatch {
            switch kind {
            case .videos: .sunset
            case .similar: .lagoon
            case .junk: .amber
            case .screenshots: .sky
            case .compress: .grape
            case .live: .gold
            }
        }

        var symbol: String {
            switch kind {
            case .videos: "play.fill"
            case .similar: "square.on.square.fill"
            case .junk: "trash.fill"
            case .screenshots: "camera.viewfinder"
            case .compress: "arrow.down.right.and.arrow.up.left"
            case .live: "livephoto"
            }
        }
    }

    var storage: DeviceStorage?
    /// Biggest first; only the ones with something to free.
    var categories: [Category] = []

    /// What the onboarding and launch paywalls show of the user's own library.
    var samples = LibraryCleanupEstimate.Samples()
    /// Things Premium deletes at once: heavy videos, extra shots, screenshots.
    var extrasCount = 0
    var compressibleVideos = 0
    var photoCount = 0
    /// The whole library, in bytes.
    var libraryBytes: Int64 = 0

    var reclaimable: Int64 { categories.reduce(0) { $0 + $1.bytes } }

    /// Enough found to lead with the number; otherwise the paywall leads with the full iPhone.
    var hasFindings: Bool { reclaimable >= 150_000_000 }

    /// Where the gain can be seen: added to the free space, or taken off the library.
    /// `nil` when it would be two equal bars either way.
    enum Gain: Equatable {
        case freeSpace(before: Int64, after: Int64)
        case library(before: Int64, after: Int64)
    }

    var visibleGain: Gain? {
        if let storage, reclaimable > 0, Double(reclaimable) >= Double(storage.free) * 0.2 {
            return .freeSpace(before: storage.free, after: storage.free + reclaimable)
        }
        if libraryBytes > reclaimable, Double(reclaimable) >= Double(libraryBytes) * 0.1 {
            return .library(before: libraryBytes, after: libraryBytes - reclaimable)
        }
        return nil
    }

    /// New photos the freed space would hold — the same count the onboarding report gives.
    var photosWorth: Int { LibraryCleanupEstimate.photosWorth(reclaimable) }

    /// How long a Full HD video the space holds: «4 ч», «35 мин». The iPhone camera writes
    /// about 60 MB a minute at 1080p, 30 fps (Settings → Camera).
    static func videoTime(_ bytes: Int64) -> String {
        let minutes = Int(bytes / 60_000_000)
        return minutes >= 60
            ? String(localized: "\(minutes / 60) h", comment: "Hours of video")
            : String(localized: "\(max(1, minutes)) min", comment: "Minutes of video")
    }

    /// The user's own finds of one kind, to show next to its figure.
    func samples(for kind: Category.Kind) -> [LibraryCleanupEstimate.Sample] {
        switch kind {
        case .videos: samples.videos.filter { $0.bytes >= LibraryDigest.heavyVideoThreshold }
        case .compress: samples.videos.filter { $0.bytes < LibraryDigest.heavyVideoThreshold }
        case .similar: samples.series
        case .screenshots: samples.oldScreenshots
        case .live: samples.livePhotos
        case .junk: []
        }
    }

    // MARK: Measuring

    static func measure() async -> PaywallInsights {
        #if DEBUG
        if let requestedDemo { return requestedDemo }
        #endif
        async let numbers = LibraryMeasurements.shared.numbers()
        async let estimate = LibraryMeasurements.shared.cleanupEstimate()
        return await home(numbers: numbers, estimate: estimate)
    }

    /// The same figure as Home's header, so the paywall opened from there doesn't argue with it:
    /// the library estimate with its parts, or a scan that alone found more than all of them.
    static func home(numbers: HomeLibraryNumbers, estimate: LibraryCleanupEstimate) -> PaywallInsights {
        var insights = onboarding(estimate)
        let total = numbers.reclaimable(estimate: estimate)
        if total > insights.reclaimable {
            insights.categories = scanCategories(from: numbers).filter { $0.bytes == total }.prefix(1).map { $0 }
        }
        return insights
    }

    private static func scanCategories(from numbers: HomeLibraryNumbers) -> [Category] {
        [
            Category(
                kind: .similar,
                title: String(localized: "Duplicates and similar"),
                detail: String(localized: "\(numbers.similarGroups) groups"),
                bytes: numbers.similarBytes
            ),
            Category(
                kind: .junk,
                title: String(localized: "Junk photos"),
                detail: String(localized: "\(numbers.junkCount) photos"),
                bytes: numbers.junkBytes
            ),
        ]
    }

    /// The onboarding report's own estimate: the paywall right after it shows the same
    /// number and the same parts.
    static func onboarding(_ estimate: LibraryCleanupEstimate) -> PaywallInsights {
        let all = [
            Category(
                kind: .videos, title: String(localized: "Large videos"),
                detail: String(localized: "\(estimate.heavyVideos.count) clips over\u{00A0}100\u{00A0}MB"),
                bytes: estimate.heavyVideos.bytes
            ),
            Category(
                kind: .compress, title: String(localized: "Video Compression"),
                detail: String(localized: "\(estimate.compressibleVideos.count) clips will get half as heavy"),
                bytes: estimate.compressibleVideos.bytes
            ),
            Category(
                kind: .live, title: String(localized: "Live Photos"),
                detail: String(localized: "\(estimate.livePhotos.count) photos without\u{00A0}motion"),
                bytes: estimate.livePhotos.bytes
            ),
            Category(
                kind: .similar, title: String(localized: "Bursts and duplicates"),
                detail: String(localized: "\(estimate.series.count) extra shots"),
                bytes: estimate.series.bytes
            ),
            Category(
                kind: .screenshots, title: String(localized: "Screenshots"),
                detail: String(localized: "\(estimate.screenshots.count) screen captures"),
                bytes: estimate.screenshots.bytes
            ),
        ]
        return PaywallInsights(
            storage: DeviceStorage.current(),
            categories: all.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes },
            samples: estimate.samples,
            extrasCount: estimate.heavyVideos.count + estimate.series.count + estimate.screenshots.count,
            compressibleVideos: estimate.compressibleVideos.count,
            photoCount: estimate.photoCount,
            libraryBytes: estimate.library.bytes
        )
    }

    /// The onboarding paywall's numbers when the report didn't hand them over: photo access
    /// came only at the paywall's own gate.
    static func measureOnboarding() async -> PaywallInsights {
        #if DEBUG
        if let requestedDemo { return requestedDemo }
        #endif
        return onboarding(await LibraryMeasurements.shared.cleanupEstimate())
    }

    #if DEBUG
    /// `-demoPaywall`, `-demoPaywallRoomy` or `-demoPaywallClean`, for an empty Simulator library.
    private static var requestedDemo: PaywallInsights? {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-demoPaywall") { return .onboardingDemo }
        if arguments.contains("-demoPaywallRoomy") { return .onboardingRoomy }
        if arguments.contains("-demoPaywallClean") { return .onboardingClean }
        return nil
    }
    #endif

    // MARK: Samples

    /// Full numbers for previews.
    static let demo = PaywallInsights(
        storage: DeviceStorage(free: 21_000_000_000, total: 256_000_000_000),
        categories: [
            Category(kind: .videos, title: "Large videos", detail: "14 videos", bytes: 6_400_000_000),
            Category(kind: .similar, title: "Duplicates and similar", detail: "58 groups", bytes: 3_100_000_000),
            Category(kind: .junk, title: "Junk photos", detail: "312 photos", bytes: 1_200_000_000),
            Category(kind: .screenshots, title: "This week's screenshots", detail: "41 screenshots", bytes: 380_000_000),
        ]
    )

    /// The onboarding paywall's sample: the same finds as the demo library report.
    static var onboardingDemo: PaywallInsights {
        var insights = onboarding(.demo)
        insights.storage = DeviceStorage(free: 21_000_000_000, total: 256_000_000_000)
        return insights
    }

    /// Plenty of free space: the gain is told by the library instead.
    static var onboardingRoomy: PaywallInsights {
        var insights = onboardingDemo
        insights.storage = DeviceStorage(free: 390_000_000_000, total: 512_000_000_000)
        return insights
    }

    /// A tidy library: photos, but nothing to clear.
    static var onboardingClean: PaywallInsights {
        var insights = PaywallInsights(storage: DeviceStorage(free: 90_000_000_000, total: 256_000_000_000))
        insights.samples.recent = LibraryCleanupEstimate.demo.samples.recent
        insights.samples.best = LibraryCleanupEstimate.demo.samples.best
        insights.photoCount = 640
        return insights
    }

    /// Nothing scanned yet: only the storage is known.
    static let storageOnly = PaywallInsights(storage: DeviceStorage(free: 9_000_000_000, total: 128_000_000_000))
}
