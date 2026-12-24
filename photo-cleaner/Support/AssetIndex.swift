import Photos
import os

/// What one asset's files weigh, read once and kept between launches.
nonisolated struct AssetSizes: Codable, Sendable, Hashable {
    /// `modificationDate` the sizes were read for; any edit invalidates them.
    var modified: Double
    /// All resources — what deleting the asset frees.
    var bytes: Int64
    /// The still image of the current version (edited rendition when there is one); 0 for videos.
    var imageBytes: Int64
    /// Paired video of the current version; 0 when there is none.
    var pairedVideoBytes: Int64
    /// UTI of that still image; nil when the asset has none.
    var stillType: String?
    /// Name the asset was imported with, e.g. "IMG_1234.HEIC".
    var filename: String?

    /// What turning a Live Photo into its still frees: everything but that still. 0 for the rest.
    var liveSavings: Int64 {
        guard pairedVideoBytes > 0 else { return 0 }
        return imageBytes > 0 ? max(0, bytes - imageBytes) : pairedVideoBytes
    }
}

/// Sizes of every asset the scanners have seen, so settings, junk, compression
/// and reminders don't each read the resources of the whole library again.
///
/// Reading resource sizes is the slow part of every library scan; an entry stays
/// valid until the asset's `modificationDate` changes. Lives in Caches as one
/// binary plist — the system may purge it, which only makes the next scan slower.
/// Safe to use from any thread; never touch it on the main actor (the first use reads the file).
nonisolated final class AssetIndex: @unchecked Sendable {
    static let shared = AssetIndex()

    private struct Stored: Codable {
        var version = AssetIndex.version
        var entries: [String: AssetSizes] = [:]
    }

    private struct State {
        var entries: [String: AssetSizes]?
        var dirty = false
    }

    /// Bump when `AssetSizes` changes meaning — old files are then ignored.
    private static let version = 1
    private let state = OSAllocatedUnfairLock(initialState: State())

    private static var url: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appending(path: "library-index-v\(version).plist")
    }

    // MARK: Reading

    /// The asset's sizes: from the index when it's unchanged, read from PhotoKit otherwise.
    func sizes(of asset: PHAsset) -> AssetSizes {
        let id = asset.localIdentifier
        let modified = asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0
        let cached = state.withLock { state -> AssetSizes? in
            Self.loadIfNeeded(&state)
            return state.entries?[id]
        }
        if let cached, cached.modified == modified { return cached }

        let measured = Self.measure(asset, modified: modified)
        state.withLock {
            $0.entries?[id] = measured
            $0.dirty = true
        }
        return measured
    }

    func bytes(of asset: PHAsset) -> Int64 { sizes(of: asset).bytes }

    // MARK: Upkeep

    /// Drops assets that are gone. Only a scan that saw the whole library may call it.
    func prune(keeping ids: Set<String>) {
        state.withLock { state in
            guard let entries = state.entries else { return }
            let kept = entries.filter { ids.contains($0.key) }
            guard kept.count != entries.count else { return }
            state.entries = kept
            state.dirty = true
        }
    }

    /// Writes new entries to disk; does nothing when nothing changed.
    func save() {
        let entries = state.withLock { state -> [String: AssetSizes]? in
            guard state.dirty, let entries = state.entries else { return nil }
            state.dirty = false
            return entries
        }
        guard let entries else { return }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(Stored(entries: entries)) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }

    /// «Удалить аккаунт»: forget everything, on disk too.
    func removeAll() {
        state.withLock { $0 = State(entries: [:], dirty: false) }
        try? FileManager.default.removeItem(at: Self.url)
    }

    private static func loadIfNeeded(_ state: inout State) {
        guard state.entries == nil else { return }
        if let data = try? Data(contentsOf: url),
           let stored = try? PropertyListDecoder().decode(Stored.self, from: data),
           stored.version == version {
            state.entries = stored.entries
        } else {
            state.entries = [:]
        }
    }

    // MARK: Measuring

    /// Sizes straight from PhotoKit, bypassing the index — for one-off reads on the main actor.
    static func read(_ asset: PHAsset) -> AssetSizes {
        measure(asset, modified: asset.modificationDate?.timeIntervalSinceReferenceDate ?? 0)
    }

    private static func measure(_ asset: PHAsset, modified: Double) -> AssetSizes {
        let resources = PHAssetResource.assetResources(for: asset)
        var total: Int64 = 0
        var still: PHAssetResource?
        var stillIsEdited = false
        var video: PHAssetResource?
        var videoIsEdited = false

        for resource in resources {
            total += size(of: resource)
            switch resource.type {
            case .fullSizePhoto:
                still = resource
                stillIsEdited = true
            case .photo where !stillIsEdited:
                still = resource
            case .fullSizePairedVideo:
                video = resource
                videoIsEdited = true
            case .pairedVideo where !videoIsEdited:
                video = resource
            default:
                break
            }
        }

        return AssetSizes(
            modified: modified,
            bytes: total,
            imageBytes: still.map(size(of:)) ?? 0,
            pairedVideoBytes: video.map(size(of:)) ?? 0,
            stillType: still?.uniformTypeIdentifier,
            filename: resources.first { $0.type == .photo }?.originalFilename
        )
    }

    static func size(of resource: PHAssetResource) -> Int64 {
        // Not public API, but the only cheap way to read sizes without streaming the files.
        if let size = resource.value(forKey: "fileSize") as? CLong { return Int64(size) }
        if let size = resource.value(forKey: "fileSize") as? Int64 { return size }
        return 0
    }
}

// MARK: - Change stamps

/// Tells whether the library changed since a point in time, so a screen can keep
/// its last result instead of scanning a library nobody has touched.
nonisolated enum LibraryStamp {
    static var now: PHPersistentChangeToken { PHPhotoLibrary.shared().currentChangeToken }

    /// True only when PhotoKit vouches nothing was added, edited or deleted since `token`.
    /// Any doubt (expired token, unreadable history) means «changed».
    static func isUnchanged(since token: PHPersistentChangeToken) -> Bool {
        guard let changes = try? PHPhotoLibrary.shared().fetchPersistentChanges(since: token) else { return false }
        for change in changes {
            guard let details = try? change.changeDetails(for: .asset) else { return false }
            if !details.insertedLocalIdentifiers.isEmpty
                || !details.updatedLocalIdentifiers.isEmpty
                || !details.deletedLocalIdentifiers.isEmpty {
                return false
            }
        }
        return true
    }

    // MARK: Saved stamps

    private static func key(_ name: String) -> String { "library.stamp.\(name)" }

    static func save(_ token: PHPersistentChangeToken, as name: String) {
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) else { return }
        UserDefaults.standard.set(data, forKey: key(name))
    }

    static func saved(_ name: String) -> PHPersistentChangeToken? {
        guard let data = UserDefaults.standard.data(forKey: key(name)) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: data)
    }

    static func remove(_ name: String) {
        UserDefaults.standard.removeObject(forKey: key(name))
    }
}

// MARK: - Memo

/// The last list a scan produced, handed out again while the library stays untouched —
/// so reopening a screen in the same session needs no scan at all.
nonisolated final class LibraryMemo<Value>: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private var token: PHPersistentChangeToken?
    private var value: Value?

    /// The stored value, if nothing in the library changed since it was made.
    func current() -> Value? {
        let (token, value) = lock.withLock { (self.token, self.value) }
        guard let token, let value, LibraryStamp.isUnchanged(since: token) else { return nil }
        return value
    }

    /// `token` must be taken before the scan started, so changes during it count.
    func store(_ value: Value, token: PHPersistentChangeToken) {
        lock.withLock {
            self.token = token
            self.value = value
        }
    }

    func clear() {
        lock.withLock {
            token = nil
            value = nil
        }
    }
}
