import Foundation

/// What the scanner learned about each photo, kept between launches so a repeat
/// scan only has to look at new or edited photos.
///
/// Stored as one binary plist in Caches — the system may purge it, which only
/// means the next scan is slower.
nonisolated struct SimilarCache: Codable, Sendable {
    struct Entry: Codable, Sendable {
        /// `modificationDate` the entry was computed for; any edit invalidates it.
        var modified: Double
        /// All resources — what deleting the photo frees.
        var bytes: Int64
        /// Main still image only — part of the exact-copy key.
        var stillBytes: Int64
        /// 64-bit difference hash, stored as a bit pattern (plists have no UInt64).
        var hash: Int64?
        /// Unit-length Vision feature print as Float16 values.
        var print: Data?
        var quality: PhotoQuality?

        var dHash: UInt64? { hash.map { UInt64(bitPattern: $0) } }
    }

    /// Bump when fingerprints change meaning — old entries are then ignored.
    static let version = 1

    var version = SimilarCache.version
    var entries: [String: Entry] = [:]

    private static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "similar-photos-v\(version).plist")
    }

    static func load() -> SimilarCache {
        guard let data = try? Data(contentsOf: url),
              let cache = try? PropertyListDecoder().decode(SimilarCache.self, from: data),
              cache.version == version
        else { return SimilarCache() }
        return cache
    }

    func save() {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }
}

/// How good a photo looks, used to pick the keeper among similar shots.
nonisolated struct PhotoQuality: Codable, Sendable, Hashable {
    /// Vision aesthetics, −1…1; nil when Vision couldn't score it.
    var aesthetics: Float?
    /// Vision thinks it's a document / receipt / screenshot rather than a memory.
    var isUtility: Bool
    /// Variance of the Laplacian on a 512 px grayscale copy — higher is sharper.
    var sharpness: Float
    /// Average face capture quality 0…1; nil when there are no faces.
    var faces: Float?
}
