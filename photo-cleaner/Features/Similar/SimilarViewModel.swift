import Observation
import Photos
import SwiftUI
import UIKit

@MainActor
@Observable
final class SimilarViewModel {
    enum LibraryState: Equatable { case loading, denied, ready }

    enum Tab: Hashable, CaseIterable {
        case duplicates, similar

        var title: String {
            switch self {
            case .duplicates: "Дубликаты"
            case .similar: "Похожие"
            }
        }
    }

    private(set) var libraryState: LibraryState = .loading
    private(set) var progress = SimilarScanProgress()
    private(set) var duplicates: [SimilarGroup] = []
    private(set) var similar: [SimilarGroup] = []
    private(set) var isDeleting = false
    var tab: Tab = .duplicates
    /// Photos marked for deletion, across both tabs.
    var selection: Set<String> = []
    var toast: DSToastMessage?

    /// Groups the user chose to keep whole — they don't come back on rescans.
    private let keptGroups = KeptMediaStore.similarGroups
    private var scanTask: Task<SimilarScanResult, Never>?

    // MARK: Derived

    func groups(for tab: Tab) -> [SimilarGroup] {
        let all = tab == .duplicates ? duplicates : similar
        return all.filter { !keptGroups.contains($0.id) }
    }

    var visibleGroups: [SimilarGroup] { groups(for: tab) }

    func photoCount(for tab: Tab) -> Int {
        groups(for: tab).reduce(0) { $0 + $1.photos.count }
    }

    var isEmpty: Bool { groups(for: .duplicates).isEmpty && groups(for: .similar).isEmpty }

    /// Selected photos in the current tab — what the delete button removes.
    var selectedPhotos: [SimilarPhoto] {
        visibleGroups.flatMap(\.photos).filter { selection.contains($0.id) }
    }

    var selectedBytes: Int64 { selectedPhotos.reduce(0) { $0 + $1.bytes } }

    /// What cleaning everything the app suggests in the current tab would free.
    var reclaimableBytes: Int64 { visibleGroups.reduce(0) { $0 + $1.reclaimableBytes } }

    var allSuggestedSelected: Bool {
        let suggested = visibleGroups.flatMap(\.others)
        return !suggested.isEmpty && suggested.allSatisfy { selection.contains($0.id) }
    }

    func isGroupSelected(_ group: SimilarGroup) -> Bool {
        group.photos.contains { selection.contains($0.id) }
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
        if duplicates.isEmpty && similar.isEmpty { libraryState = .loading }
        scanTask?.cancel()
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            SimilarScanner.scan { progress in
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

        duplicates = result.duplicates
        similar = result.similar
        // Duplicates are safe to clean: everything but the best copy starts selected.
        // Similar shots start selected too — the user reviews them group by group.
        selection = Set((result.duplicates + result.similar).flatMap(\.others).map(\.id))
        if groups(for: .duplicates).isEmpty, !groups(for: .similar).isEmpty { tab = .similar }
        libraryState = .ready
    }

    // MARK: Selection

    func toggle(_ photo: SimilarPhoto) {
        if selection.contains(photo.id) {
            selection.remove(photo.id)
        } else {
            selection.insert(photo.id)
        }
    }

    /// Header button: clears the group, or selects everything but the best.
    func toggleGroup(_ group: SimilarGroup) {
        if isGroupSelected(group) {
            selection.subtract(group.photos.map(\.id))
        } else {
            selection.formUnion(group.others.map(\.id))
        }
    }

    func toggleAll() {
        let groups = visibleGroups
        if allSuggestedSelected {
            selection.subtract(groups.flatMap(\.photos).map(\.id))
        } else {
            selection.formUnion(groups.flatMap(\.others).map(\.id))
        }
    }

    /// «Оставить все»: nothing from this group gets deleted, now or after a rescan.
    func keepAll(_ group: SimilarGroup) {
        selection.subtract(group.photos.map(\.id))
        keptGroups.insert(group.id)
        DSHaptics.shared.play(.keep)
        toast = DSToastMessage(symbol: "checkmark", text: "Группа оставлена", swatch: .keep)
    }

    /// Makes `photo` the keeper: it moves to the front and the rest get selected.
    func makeBest(_ photo: SimilarPhoto, in group: SimilarGroup) {
        guard photo.id != group.bestID else { return }
        func update(_ groups: inout [SimilarGroup]) {
            guard let index = groups.firstIndex(where: { $0.id == group.id }) else { return }
            var updated = groups[index]
            updated.bestID = photo.id
            updated.reason = .chosenByUser
            updated.photos = [photo] + updated.photos.filter { $0.id != photo.id }
            groups[index] = updated
        }
        update(&duplicates)
        update(&similar)
        selection.remove(photo.id)
        selection.formUnion(group.photos.filter { $0.id != photo.id }.map(\.id))
        DSHaptics.shared.play(.tap)
    }

    // MARK: Delete

    func deleteSelected() async {
        let photos = selectedPhotos
        guard !photos.isEmpty, !isDeleting else { return }
        isDeleting = true
        defer { isDeleting = false }

        do {
            try await PhotoManager.shared.delete(assets: photos.map(\.asset))
        } catch {
            // The user tapped «Не разрешать» in the system dialog — nothing changed.
            return
        }

        let deleted = Set(photos.map(\.id))
        let freed = photos.reduce(0) { $0 + $1.bytes }
        withAnimation(DS.Motion.standard) {
            duplicates = Self.removing(deleted, from: duplicates)
            similar = Self.removing(deleted, from: similar)
            selection.subtract(deleted)
        }
        DSHaptics.shared.play(.delete)
        toast = DSToastMessage(
            symbol: "trash.fill",
            text: "Удалено \(photos.count) фото · \(DS.Format.bytes(freed))",
            swatch: .delete
        )
    }

    /// Drops deleted photos; groups with a single photo left are done.
    private static func removing(_ ids: Set<String>, from groups: [SimilarGroup]) -> [SimilarGroup] {
        groups.compactMap { group in
            var group = group
            group.photos.removeAll { ids.contains($0.id) }
            guard group.photos.count > 1 else { return nil }
            if ids.contains(group.bestID), let first = group.photos.first {
                group.bestID = first.id
                group.reason = .chosenByUser
            }
            return group
        }
    }

    func cancel() {
        scanTask?.cancel()
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
