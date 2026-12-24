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
        /// (queued for deletion on left, added to an album on up,
        /// queued for compression on down).
        let didChange: Bool
        /// Up: the album the photo went into (a new one's ID arrives once it's created).
        var albumID: String? = nil

        /// A new album still being created (or that failed): undo has nothing to take back yet.
        static let albumPending = ""
    }

    private let manager: PhotoManager
    /// Photos kept in earlier swipes — they don't come back in later sessions.
    private let kept: KeptMediaStore
    /// Queues and undo steps, so the deck picks up where it stopped after a restart.
    private let progress: SwipeProgressStore
    /// Saved progress is read back once, on the first load; until then nothing overwrites it.
    private var hasRestoredProgress = false
    /// The first swipe on this screen is an event of its own.
    private var hasLoggedStart = false
    /// The cards Home shows on the tile: the deck starts with them.
    private let upNext: SwipeUpNext
    /// Asset ID → file size. Reading it is a PhotoKit database query, so each asset is asked once.
    private var fileSizes: [String: Int64] = [:]

    init(
        manager: PhotoManager = .shared,
        kept: KeptMediaStore = .photos,
        progress: SwipeProgressStore = .photos,
        quota: DailySwipeQuota = .photos,
        upNext: SwipeUpNext = .shared,
        tourLimit: Int? = nil,
        opening period: SwipePeriod? = nil
    ) {
        self.tour = tourLimit.map(SwipeTourCount.init(limit:))
        self.manager = manager
        self.kept = kept
        self.progress = progress
        self.quota = quota
        self.upNext = upNext
        // A deck opened for one visit: the remembered period stays as it was.
        self.period = period ?? .savedForPhotos
        self.authorization = manager.currentAuthorization()
    }

    var spaceToBeFreedFormatted: String {
        DS.Format.bytes(deletionQueueBytes)
    }

    /// A card is on the table: the period has photos left, today's portion isn't used up
    /// (or Premium chose to keep going) and the onboarding try-out isn't over.
    var hasMoreCards: Bool {
        hasMoreInPeriod && (tour != nil || !quota.isPaused) && tour?.isOver != true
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
        remainingAssets.prefix(min(4, tour == nil ? quota.allowance : .max, tour?.remaining ?? .max))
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
            found[step.id].map {
                SwipeRecord(asset: $0, direction: step.direction.swipe, didChange: step.didChange, albumID: step.album)
            }
        }
        history = steps
        if !queued.isEmpty || !steps.isEmpty {
            toast = DSToastMessage(symbol: "arrow.clockwise", text: String(localized: "Picking up where you left off"), swatch: .ocean)
        }
        return steps.map(\.asset)
    }

    private func saveProgress() {
        guard hasRestoredProgress else { return }
        progress.update(.init(
            delete: deletionQueue.map(\.localIdentifier),
            compress: compressQueue.map(\.id),
            history: history.map {
                .init(id: $0.asset.localIdentifier, direction: .init($0.direction), didChange: $0.didChange, album: $0.albumID)
            }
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

        let date = asset.creationDate.map { date in
            let format = Date.FormatStyle().day().month(.abbreviated).locale(DS.Format.locale)
            return date.formatted(Calendar.current.isDate(date, equalTo: .now, toGranularity: .year) ? format : format.year())
        }
        let bytes = fileSize(of: asset)
        return SwipeCardContent(
            image: image,
            zoomAsset: asset,
            title: date,
            subtitle: bytes > 0 ? DS.Format.bytes(bytes) : nil,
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
        spendSwipe()
        advance()
    }

    func swipeRightKeep(_ asset: PHAsset) {
        kept.insert(asset.localIdentifier)
        history.append(SwipeRecord(asset: asset, direction: .right, didChange: false))
        spendSwipe()
        advance()
    }

    /// Swipe up: keep the photo and put it in the album picked in the sheet.
    func swipeUp(_ asset: PHAsset, into choice: AlbumChoice?) {
        // Up keeps the photo too — it won't come back either.
        kept.insert(asset.localIdentifier)
        var record = SwipeRecord(asset: asset, direction: .up, didChange: false)
        switch choice {
        case .album(let album) where albums.albumIDs(containing: asset).contains(album.id):
            albums.markUsed(album.id)
            toast = .album(album, .alreadyThere)
        case .album(let album):
            record = SwipeRecord(asset: asset, direction: .up, didChange: true, albumID: album.id)
            file(asset, into: .album(album))
        case .new(let title):
            record = SwipeRecord(asset: asset, direction: .up, didChange: true, albumID: SwipeRecord.albumPending)
            file(asset, into: .new(title: title))
        case nil:
            break
        }
        history.append(record)
        spendSwipe()
        advance()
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
                showToast(symbol: "checkmark", text: String(localized: "This photo is already small, so we left it as is"), swatch: .grape)
            }
        }
        history.append(SwipeRecord(asset: asset, direction: .down, didChange: didChange))
        spendSwipe()
        advance()
    }

    /// A swipe counts against today's swipes — except in the onboarding try-out,
    /// which comes before the first gift.
    private func spendSwipe() {
        guard tour == nil else { return }
        quota.consume()
    }

    /// Reverts the last swipe. Returns its direction so the card can fly back from that side.
    func undo() -> SwipeDirection? {
        guard let last = history.popLast() else { return nil }
        if tour == nil { quota.refund() }
        tour?.refund()
        if last.direction != .left {
            kept.remove(last.asset.localIdentifier)
        }
        if last.didChange {
            switch last.direction {
            case .left:
                unqueueFromDeletion(last.asset)
            case .up:
                // Steps saved before the album sheet always went to «Лучшие моменты».
                if let albumID = last.albumID ?? albums.momentsAlbumID(), albumID != SwipeRecord.albumPending {
                    Task { await albums.unfile(last.asset, fromAlbumWithID: albumID) }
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
        period.saveForPhotos()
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
        // Newest first, so the cards on Home are already on top.
        if period.isScreenshots { return manager.fetchScreenshots(before: period.interval()?.end, excluding: excluded) }
        guard let interval = period.interval() else {
            let ids = upNext.ids(for: period, excluding: excluded)
            let found = manager.assets(withIDs: ids)
            return ids.compactMap { found[$0] } + manager.fetchRandomPhotos(limit: 300, excluding: excluded.union(ids))
        }
        return manager.fetchPhotos(in: interval, excluding: excluded)
    }

    // MARK: Albums

    private var albums: AlbumShelf { .shared }

    private func file(_ asset: PHAsset, into choice: AlbumChoice) {
        Task {
            do {
                let album = try await albums.file(asset, into: choice)
                // A brand-new album: undo now knows which one to take the photo out of.
                if case .new = choice, let index = history.lastIndex(where: {
                    $0.asset.localIdentifier == asset.localIdentifier && $0.albumID == SwipeRecord.albumPending
                }) {
                    history[index].albumID = album.id
                }
                toast = .album(album, choice == .album(album) ? .added : .created)
            } catch {
                showToast(symbol: "exclamationmark", text: String(localized: "Couldn't add to the album"), swatch: .delete)
            }
        }
    }

    private func showToast(symbol: String, text: String, swatch: DS.Swatch) {
        toast = DSToastMessage(symbol: symbol, text: text, swatch: swatch)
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
        if let direction = history.last?.direction {
            if let tour {
                OnboardingAnalytics.tourSwiped(number: tour.position, direction)
            } else {
                if !hasLoggedStart { HomeAnalytics.swipingStarted(.photos) }
                hasLoggedStart = true
                HomeAnalytics.swiped(.photos, direction)
            }
        }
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

    /// Ticked again after `keepFromQueue`: back among the photos to delete.
    func requeueForDeletion(_ asset: PHAsset) {
        kept.remove(asset.localIdentifier)
        guard !deletionQueue.contains(where: { $0.localIdentifier == asset.localIdentifier }) else { return }
        deletionQueue.append(asset)
        deletionQueueBytes += fileSize(of: asset)
    }

    /// «Не сжимать» in the queue screen: the photo stays as it is and won't come back later.
    func unqueueFromCompression(_ photo: LibraryPhoto) {
        compressQueue.removeAll { $0.id == photo.id }
        kept.insert(photo.id)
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
