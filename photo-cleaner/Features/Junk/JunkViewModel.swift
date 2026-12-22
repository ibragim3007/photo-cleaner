import Observation
import Photos
import SwiftUI
import UIKit

@MainActor
@Observable
final class JunkViewModel {
    /// One for the app: a scan keeps going after the screen is left and is there on return.
    static let shared = JunkViewModel()

    enum LibraryState: Equatable {
        case loading, denied, ready
        /// The scan hung and was left behind, with nothing found earlier to show.
        case stalled
    }

    private(set) var libraryState: LibraryState = .loading
    private(set) var progress = JunkScanProgress()
    private(set) var isRefreshing = false
    private(set) var isDeleting = false
    private(set) var swipeRevision = 0
    private(set) var photos: [JunkPhoto] = [] {
        didSet { swipeRevision &+= 1 }
    }
    var tab: JunkCategory = .blurry
    /// Everything is pre-selected: the user unticks what to keep.
    private(set) var selection: Set<String> = []
    var toast: DSToastMessage?

    /// Unticked this session — a rescan must not tick them again.
    @ObservationIgnored private var unticked: Set<String> = []
    @ObservationIgnored private var deletedIDs: Set<String> = []
    @ObservationIgnored private var scanTask: Task<[JunkPhoto], Never>?
    /// The scan in flight. Owned here, not by the screen, so leaving doesn't stop it.
    private var scanRun: Task<Void, Never>?
    /// Where the library stood when the shown findings were made.
    @ObservationIgnored private var token: PHPersistentChangeToken?
    private nonisolated static let stampName = "junk"

    // MARK: Derived

    func photos(in category: JunkCategory) -> [JunkPhoto] {
        photos.filter { $0.category == category }
    }

    var visiblePhotos: [JunkPhoto] { photos(in: tab) }
    var isEmpty: Bool { photos.isEmpty }

    var selectedInTab: [JunkPhoto] { visiblePhotos.filter { selection.contains($0.id) } }
    var selectedBytes: Int64 { selectedInTab.reduce(0) { $0 + $1.bytes } }

    /// Header: what cleaning every category as ticked would free.
    var totalSelectedBytes: Int64 {
        photos.filter { selection.contains($0.id) }.reduce(0) { $0 + $1.bytes }
    }

    var allSelected: Bool {
        let visible = visiblePhotos
        return !visible.isEmpty && visible.allSatisfy { selection.contains($0.id) }
    }

    /// The first scan is running (a quiet rescan over shown results doesn't count): Home says «Ищем…».
    var isSearching: Bool { scanRun != nil && libraryState == .loading }

    // MARK: Loading

    func load() async {
        // Back to a scan that kept going without the screen: it's already on show.
        guard scanRun == nil else { return }
        var status = PhotoAuthorizationState.from(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        if status == .notDetermined {
            status = .from(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
        }
        guard status == .authorized || status == .limited else {
            libraryState = .denied
            return
        }

        // First visit this launch: the last findings straight away, no progress screen.
        if libraryState != .ready {
            let kept = JunkKept.load()
            let saved = await Task.detached(priority: .userInitiated) { () -> ([JunkPhoto], PHPersistentChangeToken?)? in
                guard let photos = JunkScanner.restore(kept: kept) else { return nil }
                return (photos, LibraryStamp.saved(Self.stampName))
            }.value
            guard scanRun == nil else { return }
            if let (restored, token) = saved {
                show(restored, firstTime: true)
                libraryState = .ready
                self.token = token
            }
        }

        // Nobody touched the library since the last scan: the findings still hold.
        if libraryState == .ready, let token {
            let unchanged = await Task.detached(priority: .utility) { LibraryStamp.isUnchanged(since: token) }.value
            if unchanged { return }
        }
        await scan()
    }

    private func show(_ result: [JunkPhoto], firstTime: Bool) {
        withAnimation(DS.Motion.standard) {
            photos = result.filter { !deletedIDs.contains($0.id) }
            selection = Set(photos.map(\.id)).subtracting(unticked)
            if firstTime, visiblePhotos.isEmpty,
               let first = JunkCategory.allCases.first(where: { !photos(in: $0).isEmpty }) {
                tab = first
            }
        }
    }

    /// A scan already in flight is joined, not restarted.
    func scan() async {
        if let scanRun {
            await scanRun.value
            return
        }
        let run = Task { await performScan() }
        scanRun = run
        await run.value
        if scanRun == run { scanRun = nil }
    }

    private func performScan() async {
        let inBackground = libraryState == .ready
        if inBackground {
            isRefreshing = true
        } else {
            libraryState = .loading
            // The progress screen's scan carries on in the snackbar if the screen is left.
            BackgroundJobs.shared.track(self)
        }
        defer { isRefreshing = false }

        scanTask?.cancel()
        progress = JunkScanProgress()
        let kept = JunkKept.load()
        let started = LibraryStamp.now
        // A compression or another scan may be running: this one waits its turn. A quiet
        // rescan also steps aside for a compression started meanwhile, then starts over.
        let scanned = await HeavyWork.shared.perform(inBackground ? .refresh : .job, for: self, title: String(localized: "the junk search"), patience: .scan) { [self] () -> [JunkPhoto]? in
            let task = Task.detached(priority: inBackground ? .utility : .userInitiated) { [self] in
                JunkScanner.scan(kept: kept) { progress in
                    Task { @MainActor in
                        self.progress = progress
                        HeavyWork.shared.progressed(self)
                    }
                }
            }
            scanTask = task
            let result = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
            return task.isCancelled ? nil : result
        }
        guard !Task.isCancelled else { return }
        guard let result = scanned else {
            scanStalled()
            return
        }

        show(result, firstTime: !inBackground)
        libraryState = .ready
        token = started
        Task.detached(priority: .utility) { LibraryStamp.save(started, as: Self.stampName) }
        scanRun = nil
        BackgroundJobs.shared.finished(self)
    }

    /// The scan hung. Earlier findings stay on screen; without them, say so instead of
    /// claiming the library is clean. The token isn't touched, so the next visit scans again.
    private func scanStalled() {
        withAnimation(DS.Motion.standard) {
            if photos.isEmpty {
                libraryState = .stalled
            } else {
                toast = DSToastMessage(symbol: "exclamationmark", text: String(localized: "Couldn't check the new photos"), swatch: .amber)
            }
        }
        scanRun = nil
        BackgroundJobs.shared.finished(self)
    }

    // MARK: Selection

    func toggle(_ photo: JunkPhoto) {
        if selection.contains(photo.id) {
            selection.remove(photo.id)
            unticked.insert(photo.id)
        } else {
            selection.insert(photo.id)
            unticked.remove(photo.id)
        }
    }

    /// A swipe: left ticks the photo for deletion, right keeps it.
    func setSelected(_ photo: JunkPhoto, _ isOn: Bool) {
        guard selection.contains(photo.id) != isOn else { return }
        toggle(photo)
    }

    /// The next category with photos left, after the open one.
    var nextTab: JunkCategory? {
        JunkCategory.allCases.first { $0 != tab && !photos(in: $0).isEmpty }
    }

    func toggleAll() {
        let ids = visiblePhotos.map(\.id)
        if allSelected {
            selection.subtract(ids)
            unticked.formUnion(ids)
        } else {
            selection.formUnion(ids)
            unticked.subtract(ids)
        }
    }

    /// Long press «Оставить»: this photo is never offered again.
    func keep(_ photo: JunkPhoto) {
        JunkKept.add([photo.id])
        withAnimation(DS.Motion.standard) {
            photos.removeAll { $0.id == photo.id }
            selection.remove(photo.id)
        }
        DSHaptics.shared.play(.keep)
        toast = DSToastMessage(symbol: "checkmark", text: String(localized: "The photo will stay"), swatch: .keep)
    }

    /// A photo went into the vault from a swipe card: it's out of the library and the findings.
    func forgetHidden(_ id: String) {
        deletedIDs.insert(id)
        photos.removeAll { $0.id == id }
        selection.remove(id)
    }

    // MARK: Delete

    /// Deletes what's ticked in the open tab. What the user unticked there was
    /// looked at and kept, so it doesn't come back on the next scan.
    func deleteSelected() async {
        let targets = selectedInTab
        guard !targets.isEmpty, !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }

        do {
            try await PhotoManager.shared.delete(assets: targets.map(\.asset))
        } catch {
            // «Не разрешать» in the system dialog — nothing changed.
            return
        }

        let deleted = Set(targets.map(\.id))
        let keptHere = visiblePhotos.filter { !deleted.contains($0.id) }.map(\.id)
        JunkKept.add(keptHere)
        deletedIDs.formUnion(deleted)
        let resolved = deleted.union(keptHere)

        withAnimation(DS.Motion.standard) {
            photos.removeAll { resolved.contains($0.id) }
            selection.subtract(resolved)
            if let next = JunkCategory.allCases.first(where: { !photos(in: $0).isEmpty }) {
                tab = next
            }
        }

        let freed = targets.reduce(0) { $0 + $1.bytes }
        DSHaptics.shared.play(.delete)
        toast = DSToastMessage(
            symbol: "trash.fill",
            text: String(localized: "Deleted \(targets.count) photos · \(DS.Format.bytes(freed))"),
            swatch: .delete
        )
    }

    /// Stops the scan; the next visit starts it over.
    func cancel() {
        scanRun?.cancel()
        scanRun = nil
        scanTask?.cancel()
        BackgroundJobs.shared.release(self)
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

// MARK: - Background job

extension JunkViewModel: BackgroundJob {
    var jobMode: AppMode { .junkPhotos }

    var jobStatus: BackgroundJobStatus? {
        switch libraryState {
        case .loading where scanRun != nil:
            if let waitingBehind {
                return BackgroundJobStatus(title: String(localized: "Junk search is queued"), detail: String(localized: "Starts after \(waitingBehind)"), progress: 0, isQueued: true)
            }
            return BackgroundJobStatus(title: String(localized: "Looking for junk photos"), detail: progress.snackbarDetail, progress: progress.overall)
        case .ready where scanRun == nil:
            guard !photos.isEmpty else {
                return BackgroundJobStatus(title: String(localized: "No junk found"), detail: String(localized: "Your library is in good shape"), progress: nil)
            }
            let bytes = photos.reduce(Int64(0)) { $0 + $1.bytes }
            return BackgroundJobStatus(
                title: String(localized: "Found \(photos.count) shots", comment: "Junk search result"),
                detail: String(localized: "You can free up \(DS.Format.bytes(bytes))"),
                progress: nil
            )
        case .stalled where scanRun == nil:
            return BackgroundJobStatus(title: String(localized: "The check didn't finish"), detail: String(localized: "Open to try again"), progress: nil)
        default:
            return nil
        }
    }

    func cancelJob() { cancel() }

    /// The scan's progress screen is still in line behind a compression or another scan.
    var waitingBehind: String? { HeavyWork.shared.waitingBehind(self) }
}

private extension JunkScanProgress {
    var snackbarDetail: String {
        switch phase {
        case .reading: String(localized: "Reading your library")
        case .analyzing: total > 0 ? String(localized: "Checking · \(done) of \(total)") : String(localized: "Checking photos")
        case .checking: String(localized: "Double-checking results")
        }
    }
}
