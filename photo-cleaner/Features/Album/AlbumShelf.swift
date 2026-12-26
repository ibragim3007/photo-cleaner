import Observation
import Photos
import UIKit

/// Where a photo goes from the album sheet: an album that exists, or one to create for it.
enum AlbumChoice: Equatable {
    case album(PhotoAlbum)
    case new(title: String)
}

/// The user's albums for the «В альбом» sheet, the most recently used first.
///
/// Loaded off the main thread (titles, counts, covers) and kept between sheets, so the sheet
/// opens with everything in place; each opening quietly refreshes it.
@MainActor
@Observable
final class AlbumShelf {
    static let shared = AlbumShelf()

    nonisolated struct Entry: Identifiable, Equatable, @unchecked Sendable {
        let album: PhotoAlbum
        let count: Int
        /// The photo Photos itself shows on the album; nil for an empty album.
        let cover: PHAsset?

        var id: String { album.id }

        static func == (lhs: Entry, rhs: Entry) -> Bool {
            lhs.album == rhs.album && lhs.count == rhs.count
                && lhs.cover?.localIdentifier == rhs.cover?.localIdentifier
        }
    }

    /// Albums that accept photos, most recently used first; the rest keep the user's own order.
    private(set) var entries: [Entry] = []
    /// The first load finished: an empty list now means there are no albums.
    private(set) var hasLoaded = false

    @ObservationIgnored private var lastUsed: [String: Double]
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Cover thumbnails by asset ID — a reopened sheet shows them at once.
    @ObservationIgnored private var covers: [String: UIImage] = [:]
    @ObservationIgnored private let manager: PhotoManager
    private static let lastUsedKey = "albums.lastUsed"

    private init() {
        manager = .shared
        lastUsed = UserDefaults.standard.dictionary(forKey: Self.lastUsedKey) as? [String: Double] ?? [:]
    }

    // MARK: Loading

    /// Re-reads the albums in the background; the current list stays up meanwhile.
    func refresh() async {
        if let loading {
            await loading.value
            return
        }
        let task = Task {
            let fetched = await Task.detached(priority: .userInitiated) { Self.fetch() }.value
            apply(fetched)
        }
        loading = task
        await task.value
        loading = nil
    }

    private func apply(_ fetched: [Entry]) {
        let ordered = order(fetched)
        if ordered != entries { entries = ordered }
        hasLoaded = true
    }

    /// Recently used first (newest use on the left); never-used albums keep the fetch order.
    private func order(_ list: [Entry]) -> [Entry] {
        list.enumerated()
            .sorted { lhs, rhs in
                let l = lastUsed[lhs.element.id] ?? 0
                let r = lastUsed[rhs.element.id] ?? 0
                return l != r ? l > r : lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private nonisolated static func fetch() -> [Entry] {
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var entries: [Entry] = []
        collections.enumerateObjects { collection, _, _ in
            guard collection.canPerform(.addContent) else { return }
            let assets = PHAsset.fetchAssets(in: collection, options: nil)
            let cover = PHAsset.fetchKeyAssets(in: collection, options: nil)?.firstObject ?? assets.lastObject
            entries.append(Entry(
                album: PhotoAlbum(id: collection.localIdentifier, title: collection.localizedTitle ?? String(localized: "Untitled")),
                count: assets.count,
                cover: cover
            ))
        }
        return entries
    }

    // MARK: Covers

    func cachedCover(for asset: PHAsset) -> UIImage? {
        covers[asset.localIdentifier]
    }

    func cover(for asset: PHAsset, side: CGFloat) async -> UIImage? {
        if let cached = covers[asset.localIdentifier] { return cached }
        let image = await manager.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: side, height: side),
            contentMode: .aspectFill
        )
        if let image { covers[asset.localIdentifier] = image }
        return image
    }

    // MARK: Filing

    /// IDs of the albums that already hold this asset.
    func albumIDs(containing asset: PHAsset) -> Set<String> {
        manager.albumIDs(containing: asset)
    }

    /// Puts the asset into the chosen album, creating it first if it's new.
    /// Returns the album it landed in; that album moves to the front of the shelf.
    func file(_ asset: PHAsset, into choice: AlbumChoice) async throws -> PhotoAlbum {
        let album: PhotoAlbum
        switch choice {
        case .album(let existing):
            try await manager.add(asset, toAlbumWithID: existing.id)
            album = existing
        case .new(let title):
            guard let created = try await manager.createAlbum(titled: title, adding: asset) else {
                throw CocoaError(.fileWriteUnknown)
            }
            album = created
        }
        markUsed(album.id)
        ActivityLog.filedInAlbum()
        Task { await refresh() }
        return album
    }

    /// Takes the asset back out (undo).
    func unfile(_ asset: PHAsset, fromAlbumWithID id: String) async {
        try? await manager.remove(asset, fromAlbumWithID: id)
        ActivityLog.filedInAlbum(-1)
        Task { await refresh() }
    }

    /// The album jumps to the front of the shelf.
    func markUsed(_ id: String) {
        lastUsed[id] = Date().timeIntervalSince1970
        // Albums deleted meanwhile don't keep piling up in the defaults.
        if lastUsed.count > 200 {
            let known = Set(entries.map(\.id))
            lastUsed = lastUsed.filter { known.contains($0.key) || $0.key == id }
        }
        UserDefaults.standard.set(lastUsed, forKey: Self.lastUsedKey)
        let ordered = order(entries)
        if ordered != entries { entries = ordered }
    }

    /// «Лучшие моменты» as it is in the library, if the user has it (for older undo steps).
    func momentsAlbumID() -> String? {
        manager.fetchUserAlbums().first(where: \.isMoments)?.id
    }
}
