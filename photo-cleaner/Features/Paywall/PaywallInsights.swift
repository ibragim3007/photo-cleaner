import Foundation

/// The user's own numbers for the paywall: how full the iPhone is and what Premium would free.
/// Read from metadata and the last scans' caches (see `HomeLibraryNumbers`), so it's quick.
struct PaywallInsights: Equatable {
    /// One kind of clutter, with what clearing it gives back.
    struct Category: Equatable, Identifiable {
        enum Kind: String { case videos, similar, junk, screenshots }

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
            }
        }

        var symbol: String {
            switch kind {
            case .videos: "play.fill"
            case .similar: "square.on.square.fill"
            case .junk: "trash.fill"
            case .screenshots: "camera.viewfinder"
            }
        }
    }

    var storage: DeviceStorage?
    /// Biggest first; only the ones with something to free.
    var categories: [Category] = []

    var reclaimable: Int64 { categories.reduce(0) { $0 + $1.bytes } }

    /// Enough found to lead with the number; otherwise the paywall leads with the full iPhone.
    var hasFindings: Bool { reclaimable >= 150_000_000 }

    /// Rough count of new photos the freed space would hold (~3 MB each), rounded: 3 700, not 3 693.
    var photosWorth: Int {
        let raw = Int(reclaimable / 3_000_000)
        let step = raw >= 1_000 ? 100 : (raw >= 100 ? 10 : 1)
        return (raw + step / 2) / step * step
    }

    // MARK: Measuring

    static func measure() async -> PaywallInsights {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demoPaywall") { return .demo }
        #endif
        let kept = KeptMediaStore.videos.ids
        let numbers = await Task.detached(priority: .userInitiated) {
            HomeLibraryNumbers.measure(keptVideos: kept)
        }.value
        return PaywallInsights(storage: DeviceStorage.current(), categories: categories(from: numbers))
    }

    private static func categories(from numbers: HomeLibraryNumbers) -> [Category] {
        let digest = numbers.digest
        let all = [
            Category(
                kind: .videos,
                title: "Тяжёлые видео",
                detail: "\(digest.heavyVideoCount) \(DS.Format.plural(digest.heavyVideoCount, "ролик", "ролика", "роликов"))",
                bytes: digest.heavyVideoBytes
            ),
            Category(
                kind: .similar,
                title: "Дубликаты и похожие",
                detail: "\(numbers.similarGroups) \(DS.Format.plural(numbers.similarGroups, "группа", "группы", "групп"))",
                bytes: numbers.similarBytes
            ),
            Category(
                kind: .junk,
                title: "Мусорные фото",
                detail: "\(numbers.junkCount) фото",
                bytes: numbers.junkBytes
            ),
            Category(
                kind: .screenshots,
                title: "Скриншоты за неделю",
                detail: "\(digest.weekScreenshots) \(DS.Format.plural(digest.weekScreenshots, "снимок", "снимка", "снимков"))",
                bytes: digest.weekScreenshotBytes
            ),
        ]
        return all.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }
    }

    // MARK: Samples

    /// Full numbers for previews and `-demoPaywall` in an empty Simulator library.
    static let demo = PaywallInsights(
        storage: DeviceStorage(free: 21_000_000_000, total: 256_000_000_000),
        categories: [
            Category(kind: .videos, title: "Тяжёлые видео", detail: "14 роликов", bytes: 6_400_000_000),
            Category(kind: .similar, title: "Дубликаты и похожие", detail: "58 групп", bytes: 3_100_000_000),
            Category(kind: .junk, title: "Мусорные фото", detail: "312 фото", bytes: 1_200_000_000),
            Category(kind: .screenshots, title: "Скриншоты за неделю", detail: "41 снимок", bytes: 380_000_000),
        ]
    )

    /// Nothing scanned yet: only the storage is known.
    static let storageOnly = PaywallInsights(storage: DeviceStorage(free: 9_000_000_000, total: 128_000_000_000))
}
