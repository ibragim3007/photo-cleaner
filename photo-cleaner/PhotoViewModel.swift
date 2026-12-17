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

    @Published private(set) var deletionQueue: [PHAsset] = [] { didSet { saveProgress() } }
    @Published private(set) var deletionQueueBytes: Int64 = 0

    /// Photos swiped down: compressed in place once the user confirms.
    @Published private(set) var compressQueue: [LibraryPhoto] = [] { didSet { saveProgress() } }

    @Published var isCleaning: Bool = false
    @Published private(set) var isLoading: Bool = false

    /// Swipe history for undo.
    @Published private(set) var history: [SwipeRecord] = [] { didSet { saveProgress() } }

    /// User albums that accept photos.
    @Published private(set) var albums: [PhotoAlbum] = []
    /// Asset ID → IDs of albums that contain it.
    @Published private(set) var albumMembership: [String: Set<String>] = [:]
    /// Short confirmation shown at the top of the screen.
    @Published var toast: DSToastMessage?

    /// Which photos the deck deals. Remembered between launches.
    @Published private(set) var period: SwipePeriod
    /// Photo counts per period for the picker; built on demand, off the main thread.
    @Published private(set) var catalog: SwipePeriodCatalog?
    private var catalogBuild: (handled: Set<String>, task: Task<SwipePeriodCatalog?, Never>)?
    /// The period to offer once this one is sorted, with a peek at its photos.
    @Published private(set) var nextPreview: SwipeNextPreview?

    /// Daily portion of swipes.
    let quota: DailySwipeQuota

    /// The onboarding try-out: the deck stops after this many cards. `nil` outside it.
    @Published private(set) var tour: SwipeTourCount?
    /// The first fetch finished — "nothing to deal" now really means it.
    @Published private(set) var hasLoaded = false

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
    /// Queues and undo steps, so the deck picks up where it stopped after a restart.
    private let progress: SwipeProgressStore
    /// Saved progress is read back once, on the first load; until then nothing overwrites it.
    private var hasRestoredProgress = false
    private static let periodKey = "swipe.photos.period"
    /// Asset ID → file size. Reading it is a PhotoKit database query, so each asset is asked once.
    private var fileSizes: [String: Int64] = [:]

    init(
        manager: PhotoManager = .shared,
        kept: KeptMediaStore = .photos,
        progress: SwipeProgressStore = .photos,
        quota: DailySwipeQuota = .photos,
        tourLimit: Int? = nil
    ) {
        self.tour = tourLimit.map(SwipeTourCount.init(limit:))
        self.manager = manager
        self.kept = kept
        self.progress = progress
        self.quota = quota
        let saved = UserDefaults.standard.data(forKey: Self.periodKey)
            .flatMap { try? JSONDecoder().decode(SwipePeriod.self, from: $0) } ?? .all
        // A period picked while Premium was on falls back to the whole library without it.
        self.period = saved.isAvailable ? saved : .all
        self.authorization = manager.currentAuthorization()
    }

    var spaceToBeFreedFormatted: String {
        DS.Format.bytes(deletionQueueBytes)
    }

    /// A card is on the table: the period has photos left, today's portion isn't used up
    /// (or Premium chose to keep going) and the onboarding try-out isn't over.
    var hasMoreCards: Bool {
        hasMoreInPeriod && !quota.isPaused && tour?.isOver != true
    }

    var hasMoreInPeriod: Bool {
        currentIndex < assets.count
    }

    /// Assets that are still waiting to be swiped (top card first).
    var remainingAssets: ArraySlice<PHAsset> {
        assets[min(currentIndex, assets.count)...]
    }

    /// The pile shows no more cards than today's portion has left.
    var dealtAssets: ArraySlice<PHAsset> {
        remainingAssets.prefix(min(4, quota.allowance, tour?.remaining ?? .max))
    }

    var canUndo: Bool { !history.isEmpty }

    /// Photos kept in this and earlier sessions.
    var keptCount: Int { kept.count }

    func onAppear() async {
        quota.rollOverIfNeeded()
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

        let swiped = restoreProgress()
        let handled = Set(swiped.map(\.localIdentifier))
        assets = swiped + fetchAssets(excluding: kept.ids.union(queuedIDs).union(handled))
        currentIndex = swiped.count
        albums = manager.fetchUserAlbums()
        hasLoaded = true
    }

    // MARK: Progress

    /// Anything a reset would undo: kept photos, queues or swipes still on the undo list.
    var hasProgress: Bool {
        kept.count > 0 || !deletionQueue.isEmpty || !compressQueue.isEmpty || !history.isEmpty
    }

    /// Starts the pass over: kept photos come back, both queues empty and undo forgets
    /// every swipe. Nothing is deleted and today's portion stays as it is.
    func resetProgress() {
        kept.removeAll()
        progress.clear()
        nextPreview = nil
        withAnimation(DS.Motion.standard) {
            deletionQueue.removeAll()
            deletionQueueBytes = 0
            compressQueue.removeAll()
            history.removeAll()
            assets = fetchAssets(excluding: [])
            currentIndex = 0
        }
    }

    /// Reads the saved queues and undo steps back, dropping photos that left the library
    /// meanwhile. Returns the photos the undo steps belong to, in the order they were swiped:
    /// the deck puts them just behind the top card, so «Вернуть» brings them back as before.
    private func restoreProgress() -> [PHAsset] {
        guard !hasRestoredProgress else { return [] }
        defer { hasRestoredProgress = true }
        let saved = progress.snapshot
        guard !saved.isEmpty else { return [] }

        let ids = Set(saved.delete).union(saved.compress).union(saved.history.map(\.id))
        let found = manager.assets(withIDs: Array(ids))

        let queued = saved.delete.compactMap { found[$0] }
        deletionQueue = queued
        deletionQueueBytes = queued.reduce(0) { $0 + fileSize(of: $1) }
        compressQueue = saved.compress.compactMap { found[$0].flatMap(PhotoLibraryScan.photo(for:)) }

        // The try-out counts its own few cards: undo there starts from nothing.
        guard tour == nil else {
            history = []
            return []
        }
        let steps = saved.history.compactMap { step in
            found[step.id].map { SwipeRecord(asset: $0, direction: step.direction.swipe, didChange: step.didChange) }
        }
        history = steps
        if !queued.isEmpty || !steps.isEmpty {
            toast = DSToastMessage(symbol: "arrow.clockwise", text: "Продолжаем с того же места", swatch: .ocean)
        }
        return steps.map(\.asset)
    }

    private func saveProgress() {
        guard hasRestoredProgress else { return }
        progress.update(.init(
            delete: deletionQueue.map(\.localIdentifier),
            compress: compressQueue.map(\.id),
            history: history.map { .init(id: $0.asset.localIdentifier, direction: .init($0.direction), didChange: $0.didChange) }
        ))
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
        quota.consume()
        advance()
    }

    func swipeRightKeep(_ asset: PHAsset) {
        kept.insert(asset.localIdentifier)
        history.append(SwipeRecord(asset: asset, direction: .right, didChange: false))
        quota.consume()
        advance()
    }

    /// Swipe up: keep the photo and add it to «Лучшие моменты».
    func swipeUpSave(_ asset: PHAsset) {
        let alreadySaved = isInMoments(asset)
        // Up keeps the photo too — it won't come back either.
        kept.insert(asset.localIdentifier)
        history.append(SwipeRecord(asset: asset, direction: .up, didChange: !alreadySaved))
        quota.consume()
        advance()
        if alreadySaved, let album = momentsAlbum {
            toast = .album(album, .alreadyThere)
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
        quota.consume()
        advance()
    }

    /// Reverts the last swipe. Returns its direction so the card can fly back from that side.
    func undo() -> SwipeDirection? {
        guard let last = history.popLast() else { return nil }
        quota.refund()
        tour?.refund()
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

    // MARK: Period

    /// Deals a fresh deck for `period`. Queues stay as they are; undo starts over.
    func select(_ period: SwipePeriod) {
        guard period.isAvailable else { return }
        guard period != self.period || !hasMoreInPeriod else { return }
        self.period = period
        nextPreview = nil
        if let data = try? JSONEncoder().encode(period) {
            UserDefaults.standard.set(data, forKey: Self.periodKey)
        }
        withAnimation(DS.Motion.standard) {
            assets = fetchAssets(excluding: kept.ids.union(queuedIDs))
            currentIndex = 0
            history.removeAll()
        }
    }

    /// Recounts every period in the background; the previous counts stay up meanwhile.
    func refreshCatalog() async {
        _ = await buildCatalog(handled: kept.ids.union(queuedIDs))
    }

    /// The screen, picker and preview can all request the same counts at once.
    /// A cancelled waiter must not cancel the build for the remaining callers.
    private func buildCatalog(handled: Set<String>) async -> SwipePeriodCatalog? {
        guard authorization.isGranted, !Task.isCancelled else { return nil }
        let task: Task<SwipePeriodCatalog?, Never>
        if let build = catalogBuild, build.handled == handled {
            task = build.task
        } else {
            cancelCatalogBuild()
            task = Task.detached(priority: .userInitiated) {
                SwipePeriodCatalog.build(handled: handled)
            }
            catalogBuild = (handled, task)
        }

        let result = await task.value
        if catalogBuild?.task == task {
            catalogBuild = nil
            if let result, authorization.isGranted { catalog = result }
        }
        guard !Task.isCancelled, !task.isCancelled, authorization.isGranted else { return nil }
        return result
    }

    func cancelCatalogBuild() {
        catalogBuild?.task.cancel()
        catalogBuild = nil
    }

    /// Fresh counts, then the period worth sorting next and a few of its likeliest junk shots.
    func loadNextPreview() async {
        let requestedPeriod = period
        let handled = kept.ids.union(queuedIDs)
        guard let catalog = await buildCatalog(handled: handled), period == requestedPeriod else { return }
        guard let next = catalog.next(after: requestedPeriod), next.isAvailable else {
            nextPreview = nil
            return
        }
        let preview = await SwipeNextPreview.load(next, excluding: handled)
        guard !Task.isCancelled, period == requestedPeriod, authorization.isGranted,
              next.isAvailable, handled == kept.ids.union(queuedIDs) else { return }
        withAnimation(DS.Motion.standard) { nextPreview = preview }
    }

    /// Photos already waiting in the deletion or compression queue.
    private var queuedIDs: Set<String> {
        Set(deletionQueue.map(\.localIdentifier)).union(compressQueue.map(\.id))
    }

    private func fetchAssets(excluding excluded: Set<String>) -> [PHAsset] {
        guard let interval = period.interval() else {
            return manager.fetchRandomPhotos(limit: 300, excluding: excluded)
        }
        return manager.fetchPhotos(in: interval, excluding: excluded)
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
            if let album = momentsAlbum {
                toast = .album(album)
            }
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
            // The newest album with this name is the one just made.
            if let album = albums.last(where: { $0.title == title }) {
                toast = .album(album, .created)
            }
        } catch {
            showError()
        }
    }

    private func add(_ asset: PHAsset, to album: PhotoAlbum) async {
        do {
            try await manager.add(asset, toAlbumWithID: album.id)
            refreshAlbums(for: asset)
            toast = .album(album)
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

    /// The photo went into the vault and is gone from the library: out of the pile, the queues
    /// and the undo history. It wasn't a swipe, so today's portion doesn't change.
    func forgetHidden(_ asset: PHAsset) {
        let id = asset.localIdentifier
        guard let index = assets.firstIndex(where: { $0.localIdentifier == id }) else { return }
        assets.remove(at: index)
        if index < currentIndex { currentIndex -= 1 }
        history.removeAll { $0.asset.localIdentifier == id }
        unqueueFromDeletion(asset)
        compressQueue.removeAll { $0.id == id }
        fileSizes[id] = nil
    }

    /// Next card; every swipe goes through here.
    private func advance() {
        tour?.consume()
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
