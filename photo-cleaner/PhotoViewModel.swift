import Foundation
import Photos
import SwiftUI
import UIKit
import Combine

@MainActor
final class PhotoViewModel: ObservableObject {
    @Published private(set) var authorization: PhotoAuthorizationState = .notDetermined

    @Published private(set) var assets: [PHAsset] = []
    @Published private(set) var currentIndex: Int = 0

    @Published private(set) var deletionQueue: [PHAsset] = []
    @Published private(set) var deletionQueueBytes: Int64 = 0

    /// Photos swiped down: compressed in place once the user confirms.
    @Published private(set) var compressQueue: [LibraryPhoto] = []

    @Published var isCleaning: Bool = false
    @Published private(set) var isLoading: Bool = false

    /// Swipe history for undo.
    @Published private(set) var history: [SwipeRecord] = []

    /// User albums that accept photos.
    @Published private(set) var albums: [PhotoAlbum] = []
    /// Asset ID → IDs of albums that contain it.
    @Published private(set) var albumMembership: [String: Set<String>] = [:]
    /// Short confirmation shown at the top of the screen.
    @Published var toast: DSToastMessage?

    struct SwipeRecord {
        let asset: PHAsset
        let direction: SwipeDirection
        /// Whether the swipe changed anything that undo must revert
        /// (queued for deletion on left, added to «Лучшие моменты» on up,
        /// queued for compression on down).
        let didChange: Bool
    }

    private let manager: PhotoManager
    /// Photos kept in earlier swipes — they don't come back in later sessions.
    private let kept: KeptMediaStore
    /// Asset ID → file size. Reading it is a PhotoKit database query, so each asset is asked once.
    private var fileSizes: [String: Int64] = [:]

    init(manager: PhotoManager = .shared, kept: KeptMediaStore = .photos) {
        self.manager = manager
        self.kept = kept
        self.authorization = manager.currentAuthorization()
    }

    var spaceToBeFreedFormatted: String {
        DS.Format.bytes(deletionQueueBytes)
    }

    var hasMoreCards: Bool {
        currentIndex < assets.count
    }

    /// Assets that are still waiting to be swiped (top card first).
    var remainingAssets: ArraySlice<PHAsset> {
        assets[min(currentIndex, assets.count)...]
    }

    var canUndo: Bool { !history.isEmpty }

    /// Photos kept in this and earlier sessions.
    var keptCount: Int { kept.count }

    /// Brings every kept photo back. Photos already swiped in this session stay where
    /// they are; the deck continues with a fresh set that can include the kept ones.
    func restoreKept() {
        kept.removeAll()
        let swiped = Array(assets[..<min(currentIndex, assets.count)])
        let fresh = manager.fetchRandomPhotos(limit: 300, excluding: Set(swiped.map(\.localIdentifier)))
        withAnimation(DS.Motion.standard) {
            assets = swiped + fresh
        }
    }

    func onAppear() async {
        authorization = manager.currentAuthorization()
        if authorization == .notDetermined {
            authorization = await manager.requestAuthorization()
        }
        await loadIfNeeded()
    }

    func loadIfNeeded() async {
        guard authorization == .authorized || authorization == .limited else { return }
        guard assets.isEmpty, !isLoading else { return }

        isLoading = true
        defer { isLoading = false }

        // was: screenshots only
        // assets = manager.fetchScreenshots(limit: 300)

        // now: random photos from the whole library
        assets = manager.fetchRandomPhotos(limit: 300, excluding: kept.ids)
        currentIndex = 0
        history.removeAll()
        albums = manager.fetchUserAlbums()
    }

    func thumbnail(for asset: PHAsset, targetSize: CGSize) async -> UIImage? {
        await manager.requestThumbnail(for: asset, targetSize: targetSize)
    }

    func thumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFit
    ) async -> UIImage? {
        await manager.requestThumbnail(for: asset, targetSize: targetSize, contentMode: contentMode)
    }

    /// Everything a swipe card shows: image, date and a short meta line.
    func cardContent(for asset: PHAsset, targetSize: CGSize) async -> SwipeCardContent? {
        guard let image = await manager.requestThumbnail(for: asset, targetSize: targetSize) else { return nil }

        var meta: [String] = []
        if asset.mediaSubtypes.contains(.photoScreenshot) {
            meta.append("Скриншот")
        } else if asset.mediaSubtypes.contains(.photoLive) {
            meta.append("Live Photo")
        }
        let bytes = fileSize(of: asset)
        if bytes > 0 {
            meta.append(DS.Format.bytes(bytes))
        }
        // Publishing re-renders the whole screen, so only when something actually changed.
        let albumIDs = manager.albumIDs(containing: asset)
        if albumMembership[asset.localIdentifier] != albumIDs {
            albumMembership[asset.localIdentifier] = albumIDs
        }

        return SwipeCardContent(
            image: image,
            title: asset.creationDate.map(DS.Format.date),
            subtitle: meta.isEmpty ? nil : meta.joined(separator: " · "),
            isFavorite: asset.isFavorite
        )
    }

    func swipeLeftDelete(_ asset: PHAsset) {
        let alreadyQueued = deletionQueue.contains(where: { $0.localIdentifier == asset.localIdentifier })
        if !alreadyQueued {
            deletionQueue.append(asset)
            deletionQueueBytes += fileSize(of: asset)
        }
        history.append(SwipeRecord(asset: asset, direction: .left, didChange: !alreadyQueued))
        advance()
    }

    func swipeRightKeep(_ asset: PHAsset) {
        kept.insert(asset.localIdentifier)
        history.append(SwipeRecord(asset: asset, direction: .right, didChange: false))
        advance()
    }

    /// Swipe up: keep the photo and add it to «Лучшие моменты».
    func swipeUpSave(_ asset: PHAsset) {
        let alreadySaved = isInMoments(asset)
        // Up keeps the photo too — it won't come back either.
        kept.insert(asset.localIdentifier)
        history.append(SwipeRecord(asset: asset, direction: .up, didChange: !alreadySaved))
        advance()
        if alreadySaved {
            showToast(symbol: "star.fill", text: "Уже в «\(PhotoManager.momentsAlbumTitle)»", swatch: .gold)
        } else {
            Task { await addToMoments(asset) }
        }
    }

    /// Swipe down: queue the photo for compression. Photos that can't be replaced
    /// (shared, synced from a computer, already tiny) simply stay.
    func swipeDownCompress(_ asset: PHAsset) {
        let id = asset.localIdentifier
        let alreadyQueued = compressQueue.contains { $0.id == id }
        var didChange = false
        if !alreadyQueued {
            if let photo = PhotoLibraryScan.photo(for: asset) {
                compressQueue.append(photo)
                didChange = true
            } else {
                kept.insert(id)
                showToast(symbol: "checkmark", text: "Это фото уже лёгкое — оставили как есть", swatch: .grape)
            }
        }
        history.append(SwipeRecord(asset: asset, direction: .down, didChange: didChange))
        advance()
    }

    /// Reverts the last swipe. Returns its direction so the card can fly back from that side.
    func undo() -> SwipeDirection? {
        guard let last = history.popLast() else { return nil }
        if last.direction != .left {
            kept.remove(last.asset.localIdentifier)
        }
        if last.didChange {
            switch last.direction {
            case .left:
                unqueueFromDeletion(last.asset)
            case .up:
                if let album = momentsAlbum {
                    Task { await remove(last.asset, from: album, quietly: true) }
                }
            case .down:
                compressQueue.removeAll { $0.id == last.asset.localIdentifier }
            case .right:
                break
            }
        }
        currentIndex = max(0, currentIndex - 1)
        return last.direction
    }

    // MARK: Albums

    var momentsAlbum: PhotoAlbum? {
        albums.first { $0.title == PhotoManager.momentsAlbumTitle }
    }

    var otherAlbums: [PhotoAlbum] {
        albums.filter { $0.title != PhotoManager.momentsAlbumTitle }
    }

    func isInMoments(_ asset: PHAsset) -> Bool {
        guard let album = momentsAlbum else { return false }
        return isIn(asset, album: album)
    }

    func isIn(_ asset: PHAsset, album: PhotoAlbum) -> Bool {
        albumMembership[asset.localIdentifier]?.contains(album.id) == true
    }

    func toggleMoments(_ asset: PHAsset) async {
        if let album = momentsAlbum, isIn(asset, album: album) {
            await remove(asset, from: album)
        } else {
            await addToMoments(asset)
        }
    }

    func toggle(_ asset: PHAsset, in album: PhotoAlbum) async {
        if isIn(asset, album: album) {
            await remove(asset, from: album)
        } else {
            await add(asset, to: album)
        }
    }

    /// Adds to «Лучшие моменты», creating the album on first use.
    func addToMoments(_ asset: PHAsset) async {
        let title = PhotoManager.momentsAlbumTitle
        do {
            if let album = momentsAlbum {
                try await manager.add(asset, toAlbumWithID: album.id)
            } else {
                try await manager.createAlbum(titled: title, adding: asset)
            }
            refreshAlbums(for: asset)
            showToast(symbol: "star.fill", text: "Добавлено в «\(title)»", swatch: .gold)
        } catch {
            showError()
        }
    }

    func createAlbum(named rawTitle: String, with asset: PHAsset) async {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        do {
            try await manager.createAlbum(titled: title, adding: asset)
            refreshAlbums(for: asset)
            showToast(symbol: "rectangle.stack.badge.plus", text: "Создан альбом «\(title)»", swatch: .ocean)
        } catch {
            showError()
        }
    }

    private func add(_ asset: PHAsset, to album: PhotoAlbum) async {
        do {
            try await manager.add(asset, toAlbumWithID: album.id)
            refreshAlbums(for: asset)
            showToast(symbol: "checkmark", text: "Добавлено в «\(album.title)»", swatch: .keep)
        } catch {
            showError()
        }
    }

    private func remove(_ asset: PHAsset, from album: PhotoAlbum, quietly: Bool = false) async {
        do {
            try await manager.remove(asset, fromAlbumWithID: album.id)
            refreshAlbums(for: asset)
            if !quietly {
                showToast(symbol: "minus", text: "Убрано из «\(album.title)»", swatch: .sky)
            }
        } catch {
            showError()
        }
    }

    private func refreshAlbums(for asset: PHAsset) {
        albums = manager.fetchUserAlbums()
        albumMembership[asset.localIdentifier] = manager.albumIDs(containing: asset)
    }

    private func showToast(symbol: String, text: String, swatch: DS.Swatch) {
        toast = DSToastMessage(symbol: symbol, text: text, swatch: swatch)
    }

    private func showError() {
        showToast(symbol: "exclamationmark", text: "Не удалось изменить альбом", swatch: .delete)
    }

    private func advance() {
        currentIndex = min(currentIndex + 1, assets.count)
    }

    func cleanTrash() async {
        guard !deletionQueue.isEmpty, !isCleaning else { return }
        isCleaning = true
        defer { isCleaning = false }

        do {
            // IMPORTANT: batch delete => one system confirmation.
            try await manager.delete(assets: deletionQueue)
            deletionQueue.removeAll()
            deletionQueueBytes = 0

            // Simple refresh so deleted items don't reappear in the feed.
            assets.removeAll()
            fileSizes.removeAll()
            currentIndex = 0
            history.removeAll()
            await loadIfNeeded()
        } catch {
            // MVP: keep it silent-ish; you can surface an alert later.
            // print("Delete failed:", error)
        }
    }

    // MARK: Compressing

    var compressQueueBytes: Int64 { compressQueue.reduce(0) { $0 + $1.bytes } }

    /// A compress flow preloaded with the queue.
    func makeCompressModel() -> PhotoCompressViewModel {
        let model = PhotoCompressViewModel()
        model.prepare(with: compressQueue)
        return model
    }

    /// Takes the compress flow's outcome back: replaced or skipped photos leave the queue,
    /// failed, cancelled or declined ones stay for another try. Replaced originals are gone
    /// from the library; all of them were already swiped, so the deck doesn't move.
    func absorb(_ model: PhotoCompressViewModel) {
        guard !model.jobs.isEmpty else { return }
        let handled = Set(model.jobs.filter { job in
            switch job.state {
            case .replaced, .skipped: true
            default: false
            }
        }.map(\.id))
        guard !handled.isEmpty else { return }
        let replaced = Set(model.replacedJobs.map(\.id))
        withAnimation(DS.Motion.standard) {
            compressQueue.removeAll { handled.contains($0.id) }
            if !replaced.isEmpty {
                let before = assets[..<min(currentIndex, assets.count)].filter { replaced.contains($0.localIdentifier) }.count
                assets.removeAll { replaced.contains($0.localIdentifier) }
                currentIndex = max(0, currentIndex - before)
            }
        }
        // Undoing a swipe whose photo was already compressed would be misleading.
        history.removeAll()
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// "Оставить" in the deletion queue: the photo stays and won't come back in later sessions.
    func keepFromQueue(_ asset: PHAsset) {
        unqueueFromDeletion(asset)
        kept.insert(asset.localIdentifier)
    }

    func unqueueFromDeletion(_ asset: PHAsset) {
        guard let idx = deletionQueue.firstIndex(where: { $0.localIdentifier == asset.localIdentifier }) else { return }
        deletionQueue.remove(at: idx)
        // MVP: recalc for this asset on removal (good enough for now)
        deletionQueueBytes = max(0, deletionQueueBytes - fileSize(of: asset))
    }

    private func fileSize(of asset: PHAsset) -> Int64 {
        if let cached = fileSizes[asset.localIdentifier] { return cached }
        let bytes = manager.estimatedFileSizeBytes(for: asset)
        fileSizes[asset.localIdentifier] = bytes
        return bytes
    }
}
