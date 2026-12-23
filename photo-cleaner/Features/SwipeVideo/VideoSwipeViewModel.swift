import Observation
import Photos
import SwiftUI
import UIKit

/// «Свайп видео»: heaviest videos first. Left queues a video for deletion,
/// right keeps it, up keeps it and puts it in an album (picked in a sheet), down queues it for compression.
/// Every action shows how much it frees.
@MainActor
@Observable
final class VideoSwipeViewModel {
    enum LibraryState: Equatable { case loading, denied, empty, ready }

    struct SwipeRecord {
        let video: LibraryVideo
        let direction: SwipeDirection
        /// Whether the swipe changed something undo must revert
        /// (a queue on left / down, an album on up).
        let didChange: Bool
        /// Up: the album the video went into (a new one's ID arrives once it's created).
        var albumID: String? = nil

        /// A new album still being created (or that failed): undo has nothing to take back yet.
        static let albumPending = ""
    }

    /// Compression strength the estimates assume; the compress flow opens with the same setting.
    static let compressionStrength = 0.5

    private(set) var libraryState: LibraryState = .loading
    private(set) var videos: [LibraryVideo] = []
    private(set) var currentIndex = 0
    private(set) var deleteQueue: [LibraryVideo] = [] { didSet { saveProgress() } }
    private(set) var compressQueue: [LibraryVideo] = [] { didSet { saveProgress() } }
    private(set) var history: [SwipeRecord] = [] { didSet { saveProgress() } }
    private(set) var isDeleting = false
    /// Space freed by deleting on this screen.
    private(set) var freedSoFar: Int64 = 0
    /// The onboarding try-out: the deck stops after this many cards. `nil` outside it.
    private(set) var tour: SwipeTourCount?
    var toast: DSToastMessage?

    /// The first swipe on this screen is an event of its own.
    @ObservationIgnored private var hasLoggedStart = false

    init(tourLimit: Int? = nil) {
        tour = tourLimit.map(SwipeTourCount.init(limit:))
    }

    /// Card videos play muted unless the user turns the sound on; remembered between launches.
    var isMuted: Bool = UserDefaults.standard.object(forKey: VideoSwipeViewModel.mutedKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(isMuted, forKey: Self.mutedKey) }
    }

    private static let mutedKey = "videoSwipe.isMuted"
    private var savingsCache: [String: Int64] = [:]
    /// Videos kept in earlier swipes — they don't come back in later sessions.
    private let kept = KeptMediaStore.videos
    /// Queues and undo steps, so the deck picks up where it stopped after a restart.
    private let progress = SwipeProgressStore.videos
    /// Saved progress is read back once, on the first load; until then nothing overwrites it.
    private var hasRestoredProgress = false

    /// Daily videos: a hard limit for free users, none with Premium.
    let quota: DailySwipeQuota = .videos

    // MARK: Derived

    /// A card is on the table: videos are left, today's free portion isn't used up
    /// and the onboarding try-out isn't over.
    var hasMoreCards: Bool { hasMoreInLibrary && !quota.isPaused && tour?.isOver != true }
    var hasMoreInLibrary: Bool { currentIndex < videos.count }
    var remainingVideos: ArraySlice<LibraryVideo> { videos[min(currentIndex, videos.count)...] }
    /// The pile shows no more cards than today's portion has left.
    var dealtVideos: ArraySlice<LibraryVideo> { remainingVideos.prefix(min(4, quota.allowance, tour?.remaining ?? .max)) }
    var canUndo: Bool { !history.isEmpty }

    /// Videos kept in this and earlier sessions.
    var keptCount: Int { kept.count }

    var libraryBytes: Int64 { videos.reduce(0) { $0 + $1.bytes } }
    var deleteBytes: Int64 { deleteQueue.reduce(0) { $0 + $1.bytes } }
    var compressBytes: Int64 { compressQueue.reduce(0) { $0 + $1.bytes } }
    var compressSavings: Int64 { compressQueue.reduce(0) { $0 + estimatedSavings(for: $1) } }
    /// Space the queued actions free: deleted videos plus what compression saves.
    var freedBytes: Int64 { deleteBytes + compressSavings }
    var hasQueue: Bool { !deleteQueue.isEmpty || !compressQueue.isEmpty }

    /// Rough share of the library size the queued actions free (0…1).
    var freedShare: Double { libraryBytes > 0 ? Double(freedBytes) / Double(libraryBytes) : 0 }

    // MARK: Loading

    func load() async {
        quota.rollOverIfNeeded()
        var status = PhotoAuthorizationState.from(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        if status == .notDetermined {
            status = .from(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
        }
        guard status == .authorized || status == .limited else {
            libraryState = .denied
            return
        }
        guard videos.isEmpty else { return }

        libraryState = .loading
        let saved = hasRestoredProgress ? SwipeProgressStore.Snapshot() : progress.snapshot
        let keptIDs = kept.ids
        let all = await Task.detached(priority: .userInitiated) { VideoLibrary.fetchVideos() }.value
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        let restored = restoreProgress(saved, from: byID)
        let handled = keptIDs.union(queuedIDs).union(restored.map(\.id))
        let fresh = all.filter { !handled.contains($0.id) }
        videos = restored + fresh
        currentIndex = restored.count
        // Nothing left but kept or queued videos is "all clean", not "no videos".
        libraryState = all.isEmpty ? .empty : .ready
        if !restored.isEmpty || hasQueue {
            toast = DSToastMessage(symbol: "arrow.clockwise", text: String(localized: "Picking up where you left off"), swatch: .sunset)
        } else if !fresh.isEmpty {
            toast = DSToastMessage(symbol: "arrow.down.circle.fill", text: String(localized: "Largest videos first"), swatch: .sunset)
        }
    }

    // MARK: Progress

    /// Anything a reset would undo: kept videos, queues or swipes still on the undo list.
    var hasProgress: Bool {
        kept.count > 0 || hasQueue || !history.isEmpty
    }

    /// Starts the pass over: kept videos come back, both queues empty and undo forgets
    /// every swipe. Nothing is deleted and today's portion stays as it is.
    func resetProgress() async {
        kept.removeAll()
        progress.clear()
        let all = await Task.detached(priority: .userInitiated) { VideoLibrary.fetchVideos() }.value
        withAnimation(DS.Motion.standard) {
            deleteQueue.removeAll()
            compressQueue.removeAll()
            history.removeAll()
            videos = all
            currentIndex = 0
            libraryState = all.isEmpty ? .empty : .ready
        }
    }

    /// Puts the saved queues and undo steps back, dropping videos that left the library
    /// meanwhile. Returns the videos the undo steps belong to, in the order they were swiped:
    /// the deck puts them just behind the top card, so «Вернуть» brings them back as before.
    private func restoreProgress(_ saved: SwipeProgressStore.Snapshot, from library: [String: LibraryVideo]) -> [LibraryVideo] {
        defer { hasRestoredProgress = true }
        guard !saved.isEmpty else { return [] }
        deleteQueue = saved.delete.compactMap { library[$0] }
        compressQueue = saved.compress.compactMap { library[$0] }
        // The try-out counts its own few cards: undo there starts from nothing.
        guard tour == nil else {
            history = []
            return []
        }
        history = saved.history.compactMap { step in
            library[step.id].map {
                SwipeRecord(video: $0, direction: step.direction.swipe, didChange: step.didChange, albumID: step.album)
            }
        }
        return history.map(\.video)
    }

    /// Videos already waiting in the deletion or compression queue.
    private var queuedIDs: Set<String> {
        Set(deleteQueue.map(\.id)).union(compressQueue.map(\.id))
    }

    private func saveProgress() {
        guard hasRestoredProgress else { return }
        progress.update(.init(
            delete: deleteQueue.map(\.id),
            compress: compressQueue.map(\.id),
            history: history.map {
                .init(id: $0.video.id, direction: .init($0.direction), didChange: $0.didChange, album: $0.albumID)
            }
        ))
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: Card

    func cardContent(for video: LibraryVideo, targetSize: CGSize) async -> SwipeCardContent? {
        guard let poster = await PhotoManager.shared.requestThumbnail(for: video.asset, targetSize: targetSize) else {
            return nil
        }
        // One quiet line like the photo deck's: date · length · size · resolution.
        let meta = [DS.Format.duration(video.duration), DS.Format.bytes(video.bytes), video.resolutionTitle]
        let date = video.asset.creationDate.map { date in
            let format = Date.FormatStyle().day().month(.abbreviated).locale(DS.Format.locale)
            return date.formatted(Calendar.current.isDate(date, equalTo: .now, toGranularity: .year) ? format : format.year())
        }
        return SwipeCardContent(
            image: poster,
            title: date,
            subtitle: meta.joined(separator: " · "),
            isFavorite: video.asset.isFavorite
        )
    }

    /// Line under each action button and the drag stamp.
    func caption(for video: LibraryVideo, _ direction: SwipeDirection) -> String? {
        switch direction {
        case .left:
            return "−\(DS.Format.bytes(video.bytes))"
        case .up:
            return nil
        case .down:
            let saved = estimatedSavings(for: video)
            return saved > 0 ? "≈ −\(DS.Format.bytes(saved))" : String(localized: "Already small")
        case .right:
            return String(localized: "Keep")
        }
    }

    /// What compressing the video at `compressionStrength` should save, from Photos metadata.
    func estimatedSavings(for video: LibraryVideo) -> Int64 {
        if let cached = savingsCache[video.id] { return cached }
        let plan = CompressionPlanner.plan(
            for: VideoProbe.estimate(for: video),
            bytes: video.bytes,
            mode: .reduced(Self.compressionStrength)
        )
        let saved = plan.map { max(0, video.bytes - $0.estimatedBytes) } ?? 0
        savingsCache[video.id] = saved
        return saved
    }

    // MARK: Swipes

    /// `album` is the pick from the album sheet, for a swipe up.
    func swipe(_ video: LibraryVideo, _ direction: SwipeDirection, album: AlbumChoice? = nil) {
        var didChange = false
        var albumID: String?
        switch direction {
        case .left:
            didChange = enqueue(video, in: \.deleteQueue)
        case .down:
            didChange = enqueue(video, in: \.compressQueue)
        case .right:
            kept.insert(video.id)
        case .up:
            // Up keeps the video too — it won't come back either.
            kept.insert(video.id)
            (didChange, albumID) = file(video, into: album)
        }
        history.append(SwipeRecord(video: video, direction: direction, didChange: didChange, albumID: albumID))
        if tour == nil {
            if !hasLoggedStart { HomeAnalytics.swipingStarted(.videos) }
            hasLoggedStart = true
            HomeAnalytics.swiped(.videos, direction)
        }
        quota.consume()
        tour?.consume()
        currentIndex = min(currentIndex + 1, videos.count)
    }

    /// Reverts the last swipe. Returns its direction so the card flies back from that side.
    func undo() -> SwipeDirection? {
        guard let last = history.popLast() else { return nil }
        quota.refund()
        tour?.refund()
        if last.direction == .right || last.direction == .up {
            kept.remove(last.video.id)
        }
        if last.didChange {
            switch last.direction {
            case .left: remove(last.video, from: \.deleteQueue)
            case .down: remove(last.video, from: \.compressQueue)
            case .up: unfile(last)
            case .right: break
            }
        }
        currentIndex = max(0, currentIndex - 1)
        return last.direction
    }

    /// Takes a video out of both queues — it simply stays in the library
    /// and won't come back in later sessions.
    /// «Не сжимать» on the marked screen: out of the compress queue only, and kept.
    func keepFromCompression(_ video: LibraryVideo) {
        remove(video, from: \.compressQueue)
        kept.insert(video.id)
    }

    func keep(_ video: LibraryVideo) {
        remove(video, from: \.deleteQueue)
        remove(video, from: \.compressQueue)
        kept.insert(video.id)
    }

    func isQueued(_ video: LibraryVideo) -> Bool {
        deleteQueue.contains { $0.id == video.id } || compressQueue.contains { $0.id == video.id }
    }

    private func enqueue(_ video: LibraryVideo, in queue: ReferenceWritableKeyPath<VideoSwipeViewModel, [LibraryVideo]>) -> Bool {
        guard !self[keyPath: queue].contains(where: { $0.id == video.id }) else { return false }
        self[keyPath: queue].append(video)
        return true
    }

    private func remove(_ video: LibraryVideo, from queue: ReferenceWritableKeyPath<VideoSwipeViewModel, [LibraryVideo]>) {
        self[keyPath: queue].removeAll { $0.id == video.id }
    }

    // MARK: Albums

    private var albums: AlbumShelf { .shared }

    /// Puts the video in the picked album. Returns whether undo has something to take back,
    /// and the album's ID for it (pending for a new album until it's created).
    private func file(_ video: LibraryVideo, into choice: AlbumChoice?) -> (Bool, String?) {
        guard let choice else { return (false, nil) }
        if case .album(let album) = choice, albums.albumIDs(containing: video.asset).contains(album.id) {
            albums.markUsed(album.id)
            toast = .album(album, .alreadyThere)
            return (false, nil)
        }
        Task {
            do {
                let album = try await albums.file(video.asset, into: choice)
                if case .new = choice, let index = history.lastIndex(where: {
                    $0.video.id == video.id && $0.albumID == SwipeRecord.albumPending
                }) {
                    history[index].albumID = album.id
                }
                toast = .album(album, choice == .album(album) ? .added : .created)
            } catch {
                toast = DSToastMessage(symbol: "exclamationmark", text: String(localized: "Couldn't add to the album"), swatch: .delete)
            }
        }
        if case .album(let album) = choice { return (true, album.id) }
        return (true, SwipeRecord.albumPending)
    }

    private func unfile(_ record: SwipeRecord) {
        // Steps saved before the album sheet always went to «Лучшие моменты».
        guard let albumID = record.albumID ?? albums.momentsAlbumID(), albumID != SwipeRecord.albumPending else { return }
        Task { await albums.unfile(record.video.asset, fromAlbumWithID: albumID) }
    }

    // MARK: Deleting

    /// Moves every queued video to «Недавно удалённые» (one system prompt).
    /// `announce: false` when the screen shows its own «Удалено» page instead of the toast.
    func deleteQueued(announce: Bool = true) async {
        let queued = deleteQueue
        guard !queued.isEmpty, !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await PhotoManager.shared.delete(assets: queued.map(\.asset))
            let freed = queued.reduce(0) { $0 + $1.bytes }
            DSHaptics.shared.play(.delete)
            withAnimation(DS.Motion.standard) {
                deleteQueue.removeAll()
                dropFromLibrary(Set(queued.map(\.id)))
                freedSoFar += freed
            }
            if announce {
                toast = DSToastMessage(symbol: "trash.fill", text: String(localized: "\(DS.Format.bytes(freed)) freed"), swatch: .delete)
            }
        } catch {
            // The user declined the system prompt — everything stays queued.
        }
    }

    // MARK: Compressing

    /// A compress flow preloaded with the queue, in the mode the estimates assumed.
    func makeCompressModel() -> VideoCompressViewModel {
        let model = VideoCompressViewModel()
        model.prepare(with: compressQueue, reduction: Self.compressionStrength)
        return model
    }

    /// Takes the compress flow's outcome back: handled videos leave the queue,
    /// failed or cancelled ones stay for another try; deleted originals leave the deck.
    func absorb(_ model: VideoCompressViewModel) {
        guard !model.jobs.isEmpty else { return }
        let handled = model.jobs.filter { job in
            switch job.state {
            case .done, .skipped: true
            default: false
            }
        }
        let handledIDs = Set(handled.map(\.id))
        withAnimation(DS.Motion.standard) {
            compressQueue.removeAll { handledIDs.contains($0.id) }
            if model.originalsDeleted {
                dropFromLibrary(Set(model.doneJobs.map(\.id)))
            }
        }
        // Undoing a swipe whose video was already compressed would be misleading.
        if !handled.isEmpty { history.removeAll() }
    }

    /// The video went into the vault: gone from the pile, the queues and the history.
    func forgetHidden(_ id: String) {
        dropFromLibrary([id])
    }

    /// Removes videos that no longer exist; all of them were already swiped, so the deck doesn't move.
    private func dropFromLibrary(_ ids: Set<String>) {
        let before = videos[..<min(currentIndex, videos.count)].filter { ids.contains($0.id) }.count
        videos.removeAll { ids.contains($0.id) }
        currentIndex = max(0, currentIndex - before)
        history.removeAll { ids.contains($0.video.id) }
        deleteQueue.removeAll { ids.contains($0.id) }
        compressQueue.removeAll { ids.contains($0.id) }
    }
}

// MARK: - Video traits

extension LibraryVideo {
    /// "Слоу-мо", "Таймлапс", "Киноэффект" or nil for a regular video.
    var kindTitle: String? {
        let subtypes = asset.mediaSubtypes
        if subtypes.contains(.videoHighFrameRate) { return String(localized: "Slo-mo") }
        if subtypes.contains(.videoTimelapse) { return String(localized: "Time-lapse") }
        if subtypes.contains(.videoCinematic) { return String(localized: "Cinematic") }
        return nil
    }

    /// "4K", "1080p" — shown as a tag on the card.
    var resolutionTitle: String { DS.Format.resolution(shortSide: shortSide) }
}
