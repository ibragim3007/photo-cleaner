import Photos

/// Which tab a junk photo lands in.
nonisolated enum JunkCategory: String, CaseIterable, Hashable, Sendable {
    /// Motion blur, missed focus.
    case blurry
    /// Shot in the dark — almost nothing visible.
    case dark
    /// Pocket shots, covered lens, a blank wall, blown-out white frames.
    case empty

    var title: String {
        switch self {
        case .blurry: String(localized: "Blurry")
        case .dark: String(localized: "Dark")
        case .empty: String(localized: "Accidental")
        }
    }

    /// VoiceOver name of one photo.
    var photoLabel: String {
        switch self {
        case .blurry: String(localized: "Blurry photo")
        case .dark: String(localized: "Dark photo")
        case .empty: String(localized: "Accidental shot")
        }
    }

    var note: String {
        switch self {
        case .blurry:
            String(localized: "Smudged and out-of-focus shots. There's usually a good take nearby. Unmark the ones you want to keep.")
        case .dark:
            String(localized: "Taken almost in the dark, so you can't make anything out. We marked them all. Unmark the ones you need.")
        case .empty:
            String(localized: "Pocket shots, a covered lens, the floor and blown-out frames: accidental taps on the shutter.")
        }
    }
}

/// One photo the scanner thinks is junk.
nonisolated struct JunkPhoto: Identifiable, Hashable, @unchecked Sendable {
    let asset: PHAsset
    /// All resources — what deleting it frees.
    let bytes: Int64
    let category: JunkCategory

    var id: String { asset.localIdentifier }
    /// Same shape the «Похожие» cards and previews take.
    var card: SimilarPhoto { SimilarPhoto(asset: asset, bytes: bytes) }
}

nonisolated struct JunkScanProgress: Sendable, Equatable {
    enum Phase: Sendable, Equatable {
        /// Listing the library.
        case reading
        /// Sharpness and brightness of every new photo.
        case analyzing
        /// Vision double-checks every candidate.
        case checking
    }

    var phase: Phase = .reading
    var done = 0
    var total = 0

    var overall: Double {
        let share = total > 0 ? Double(done) / Double(total) : 0
        switch phase {
        case .reading: return 0.05
        case .analyzing: return 0.05 + share * 0.8
        case .checking: return 0.85 + share * 0.15
        }
    }
}

/// What the scanner measured on one photo, kept between launches.
nonisolated struct JunkMetrics: Codable, Sendable, Hashable {
    /// `modificationDate` the metrics were computed for; any edit invalidates them.
    var modified: Double
    /// Variance of the Laplacian on a 512 px copy — higher is sharper.
    var sharpness: Float
    /// Mean luminance 0…255 on a 64 px copy.
    var mean: Float
    /// Luminance standard deviation — near zero for a flat frame.
    var spread: Float
    /// Share of nearly black / nearly white pixels.
    var blackShare: Float
    var whiteShare: Float
    /// Share of clearly lit pixels (stage lights, lamps, a screen) — a dark
    /// frame with any real light source in it is a night shot, not a black one.
    var litShare: Float
    /// Brightest 1 % of the frame starts at this luminance.
    var highlight: Float
    /// Vision's verdict, computed only for junk candidates.
    var aesthetics: Float?
    /// Vision thinks it's a document, receipt, screenshot or other utility image.
    var isUtility = false
    /// Vision found lines of text — a page, a dark-mode screen, a slide.
    var hasText = false
    var visionChecked = false
    /// Filled in once the photo turns out to be junk.
    var bytes: Int64?
}

/// Per-photo measurements, so a repeat scan only looks at new or edited photos.
/// Lives in Caches — losing it only makes the next scan slower.
nonisolated struct JunkCache: Codable, Sendable {
    static let version = 2

    var version = JunkCache.version
    var entries: [String: JunkMetrics] = [:]
    /// Saved midway, and no scan has finished on this device yet: good for skipping work,
    /// not for telling the user what was found. Optional, so older files still load.
    var isPartial: Bool?

    /// At least one scan got to the end: the entries say what's junk and what isn't.
    var hasFindings: Bool { !entries.isEmpty && isPartial != true }

    private static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "junk-photos-v\(version).plist")
    }

    static func load() -> JunkCache {
        guard let data = try? Data(contentsOf: url),
              let cache = try? PropertyListDecoder().decode(JunkCache.self, from: data),
              cache.version == version
        else { return JunkCache() }
        return cache
    }

    func save() {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: Self.url, options: .atomic)
        LibraryMeasurements.savedAnalysisChanged()
    }
}

/// Photos the user chose to keep — never offered again.
nonisolated enum JunkKept {
    private static let key = "junk.kept"

    static func load() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    static func add(_ ids: some Sequence<String>) {
        let all = load().union(ids)
        UserDefaults.standard.set(Array(all), forKey: key)
        LibraryMeasurements.savedAnalysisChanged()
    }
}
