import Observation
import Photos
import SwiftUI
import UIKit

@MainActor
@Observable
final class JunkViewModel {
    enum LibraryState: Equatable { case loading, denied, ready }

    private(set) var libraryState: LibraryState = .loading
    private(set) var progress = JunkScanProgress()
    private(set) var isRefreshing = false
    private(set) var isDeleting = false
    private(set) var photos: [JunkPhoto] = []
    var tab: JunkCategory = .blurry
    /// Everything is pre-selected: the user unticks what to keep.
    private(set) var selection: Set<String> = []
    var toast: DSToastMessage?

    /// Unticked this session — a rescan must not tick them again.
    @ObservationIgnored private var unticked: Set<String> = []
    @ObservationIgnored private var deletedIDs: Set<String> = []
    @ObservationIgnored private var scanTask: Task<[JunkPhoto], Never>?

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

    // MARK: Loading

    func load() async {
        var status = PhotoAuthorizationState.from(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        if status == .notDetermined {
            status = .from(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
        }
        guard status == .authorized || status == .limited else {
            libraryState = .denied
            return
        }
        await scan()
    }

    func scan() async {
        let inBackground = libraryState == .ready
        if inBackground { isRefreshing = true } else { libraryState = .loading }
        defer { isRefreshing = false }

        scanTask?.cancel()
        let kept = JunkKept.load()
        let task = Task.detached(priority: inBackground ? .utility : .userInitiated) { [weak self] in
            JunkScanner.scan(kept: kept) { progress in
                Task { @MainActor in self?.progress = progress }
            }
        }
        scanTask = task
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled else { return }

        withAnimation(DS.Motion.standard) {
            photos = result.filter { !deletedIDs.contains($0.id) }
            selection = Set(photos.map(\.id)).subtracting(unticked)
            if !inBackground, visiblePhotos.isEmpty,
               let first = JunkCategory.allCases.first(where: { !photos(in: $0).isEmpty }) {
                tab = first
            }
        }
        libraryState = .ready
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
        toast = DSToastMessage(symbol: "checkmark", text: "Фото останется", swatch: .keep)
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
            text: "Удалено \(targets.count) фото · \(DS.Format.bytes(freed))",
            swatch: .delete
        )
    }

    func cancel() {
        scanTask?.cancel()
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
