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
    /// A fresh scan is running behind groups restored from the last one.
    private(set) var isRefreshing = false
    /// Groups still waiting for a decision; resolved ones are dropped.
    private(set) var duplicates: [SimilarGroup] = []
    private(set) var similar: [SimilarGroup] = []
    /// Group whose photos are being deleted; `bulkDeletionID` for the bottom bar.
    private(set) var deletingID: String?
    var tab: Tab = .duplicates
    /// Photos marked for deletion, across both tabs.
    private(set) var selection: Set<String> = []
    var toast: DSToastMessage?

    static let bulkDeletionID = "bulk"

    private(set) var decisions = SimilarDecisions.load()
    /// Deleted this session — a scan that started earlier may still list them.
    @ObservationIgnored private var deletedIDs: Set<String> = []
    @ObservationIgnored private var scanTask: Task<SimilarScanResult, Never>?

    // MARK: Derived

    func groups(for tab: Tab) -> [SimilarGroup] {
        tab == .duplicates ? duplicates : similar
    }

    var visibleGroups: [SimilarGroup] { groups(for: tab) }
    var isEmpty: Bool { duplicates.isEmpty && similar.isEmpty }

    func photoCount(for tab: Tab) -> Int {
        groups(for: tab).reduce(0) { $0 + $1.photos.count }
    }

    func isReviewed(_ group: SimilarGroup) -> Bool {
        decisions.isReviewed(group)
    }

    func reviewedCount(for tab: Tab) -> Int {
        groups(for: tab).filter(decisions.isReviewed).count
    }

    func selectedPhotos(in group: SimilarGroup) -> [SimilarPhoto] {
        group.photos.filter { selection.contains($0.id) }
    }

    /// Everything checked in the current tab — what cleaning it all would free.
    var selectedBytes: Int64 {
        visibleGroups.flatMap(selectedPhotos(in:)).reduce(0) { $0 + $1.bytes }
    }

    /// Groups the bottom button works on: every duplicate group (copies are safe
    /// to delete), but only similar groups the user has looked at.
    private var bulkGroups: [SimilarGroup] {
        visibleGroups.filter { tab == .duplicates || decisions.isReviewed($0) }
    }

    var deletablePhotos: [SimilarPhoto] { bulkGroups.flatMap(selectedPhotos(in:)) }
    var deletableBytes: Int64 { deletablePhotos.reduce(0) { $0 + $1.bytes } }

    /// The best photo of every group in both tabs — never suggested for deletion anywhere.
    private var protectedIDs: Set<String> {
        Set((duplicates + similar).map(\.bestID))
    }

    var allSuggestedSelected: Bool {
        let groups = visibleGroups
        let protected = protectedIDs
        let suggested = groups.flatMap { group in
            group.photos.filter { decisions.suggestsDeleting($0, in: group, protected: protected) }
        }
        return !suggested.isEmpty && suggested.allSatisfy { selection.contains($0.id) }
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

        // Show where the user left off right away; the scan below only refreshes it.
        if isEmpty, let restored = await Task.detached(priority: .userInitiated, operation: { SimilarSnapshot.restore() }).value {
            apply(restored, keepingOrder: false)
            if !isEmpty { libraryState = .ready }
        }
        await scan()
    }

    /// Full scan with the progress screen the first time, quietly in the background after.
    func scan() async {
        let inBackground = libraryState == .ready
        if inBackground { isRefreshing = true } else { libraryState = .loading }
        defer { isRefreshing = false }

        scanTask?.cancel()
        let task = Task.detached(priority: inBackground ? .utility : .userInitiated) { [weak self] in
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

        Task.detached(priority: .utility) { SimilarSnapshot(result).save() }
        withAnimation(DS.Motion.standard) {
            apply(result, keepingOrder: inBackground)
        }
        libraryState = .ready
    }

    /// Replaces the groups, applying the user's decisions.
    /// `keepingOrder` leaves known groups where they were, so a background refresh
    /// doesn't shuffle the list under the user's finger.
    private func apply(_ result: SimilarScanResult, keepingOrder: Bool) {
        var rank: [String: Int] = [:]
        if keepingOrder {
            for (index, group) in (duplicates + similar).enumerated() {
                for photo in group.photos { rank[photo.id] = index }
            }
        }

        func arrange(_ groups: [SimilarGroup]) -> [SimilarGroup] {
            let prepared = groups.compactMap(prepare)
            if !rank.isEmpty {
                // Known groups keep their place, new ones go to the end.
                return prepared.enumerated().sorted { lhs, rhs in
                    let l = lhs.element.photos.compactMap { rank[$0.id] }.min() ?? .max
                    let r = rhs.element.photos.compactMap { rank[$0.id] }.min() ?? .max
                    return (l, lhs.offset) < (r, rhs.offset)
                }
                .map(\.element)
            }
            // Fresh start: groups nobody has looked at come first.
            return prepared.filter { !decisions.isReviewed($0) } + prepared.filter(decisions.isReviewed)
        }

        duplicates = arrange(result.duplicates)
        similar = arrange(result.similar)
        syncSelection()
        if !keepingOrder, duplicates.isEmpty, !similar.isEmpty { tab = .similar }
    }

    /// Rebuilds the check marks from the decisions for the groups as they are now —
    /// after a rescan or a deletion the best of a group can change.
    private func syncSelection() {
        let protected = protectedIDs
        selection = Set((duplicates + similar).flatMap { group in
            group.photos.filter { decisions.isSelected($0, in: group, protected: protected) }.map(\.id)
        })
    }

    /// Drops deleted photos and finished groups, applies the user's choice of best.
    private func prepare(_ group: SimilarGroup) -> SimilarGroup? {
        var group = group
        group.photos.removeAll { deletedIDs.contains($0.id) }
        guard group.photos.count > 1, !decisions.isResolved(group) else { return nil }

        if let chosen = group.photos.first(where: { decisions.best.contains($0.id) }) {
            if chosen.id != group.bestID {
                group.bestID = chosen.id
                group.reason = .chosenByUser
            }
        } else if !group.photos.contains(where: { $0.id == group.bestID }) {
            group.bestID = group.photos[0].id
            group.reason = .firstShot
        }
        if let best = group.best {
            group.photos = [best] + group.photos.filter { $0.id != best.id }
        }
        return group
    }

    // MARK: Selection

    func toggle(_ photo: SimilarPhoto, in group: SimilarGroup) {
        setSelected(!selection.contains(photo.id), photo, in: group, protected: protectedIDs)
        decisions.markReviewed(group)
        decisions.save()
    }

    /// Header «Выбрать»: checks what the app suggests deleting.
    func selectSuggested(in group: SimilarGroup) {
        let protected = protectedIDs
        for photo in group.photos where decisions.suggestsDeleting(photo, in: group, protected: protected) {
            setSelected(true, photo, in: group, protected: protected)
        }
        decisions.markReviewed(group)
        decisions.save()
    }

    /// Toolbar: «Выбрать все» trusts the suggestions for the whole tab (and counts
    /// as a look at every group), «Снять все» clears the tab.
    func toggleAll() {
        let selectAll = !allSuggestedSelected
        let protected = protectedIDs
        for group in visibleGroups {
            for photo in group.photos {
                let isOn = selectAll
                    ? (selection.contains(photo.id) || decisions.suggestsDeleting(photo, in: group, protected: protected))
                    : false
                setSelected(isOn, photo, in: group, protected: protected)
            }
            if selectAll { decisions.markReviewed(group) }
        }
        decisions.save()
    }

    private func setSelected(_ isOn: Bool, _ photo: SimilarPhoto, in group: SimilarGroup, protected: Set<String>) {
        if isOn {
            selection.insert(photo.id)
        } else {
            selection.remove(photo.id)
        }
        decisions.setSelected(isOn, photo, in: group, protected: protected)
    }

    /// «Оставить все»: nothing from this group gets deleted, now or after a rescan.
    func keepAll(_ group: SimilarGroup) {
        decisions.keep(group.photos)
        decisions.save()
        selection.subtract(group.photos.map(\.id))
        remove(group)
        DSHaptics.shared.play(.keep)
        toast = DSToastMessage(symbol: "checkmark", text: "Группа разобрана", swatch: .keep)
    }

    /// Makes `photo` the keeper: it moves to the front and the rest get checked.
    func makeBest(_ photo: SimilarPhoto, in group: SimilarGroup) {
        guard photo.id != group.bestID else { return }
        decisions.makeBest(photo, in: group)
        var updated = group
        updated.bestID = photo.id
        updated.reason = .chosenByUser
        updated.photos = [photo] + group.photos.filter { $0.id != photo.id }
        replace(updated)
        // The rest get checked — except a photo that is the keeper of another group.
        let protected = protectedIDs
        for other in updated.photos {
            let isOn = other.id != photo.id && !protected.contains(other.id)
            setSelected(isOn, other, in: updated, protected: protected)
        }
        decisions.markReviewed(updated)
        decisions.save()
        DSHaptics.shared.play(.tap)
    }

    /// `SimilarGroup.id` is built from the members, so it survives reordering and a new best.
    private func replace(_ group: SimilarGroup) {
        if let index = duplicates.firstIndex(where: { $0.id == group.id }) { duplicates[index] = group }
        if let index = similar.firstIndex(where: { $0.id == group.id }) { similar[index] = group }
    }

    private func remove(_ group: SimilarGroup) {
        duplicates.removeAll { $0.id == group.id }
        similar.removeAll { $0.id == group.id }
    }

    // MARK: Delete

    /// Deletes what's checked in one group; whatever is left there stays for good.
    func delete(_ group: SimilarGroup) async {
        await delete(selectedPhotos(in: group), from: [group], id: group.id)
    }

    /// Bottom bar: everything checked in the groups it covers (see `bulkGroups`).
    func deleteSelected() async {
        let groups = bulkGroups
        await delete(groups.flatMap(selectedPhotos(in:)), from: groups, id: Self.bulkDeletionID)
    }

    private func delete(_ photos: [SimilarPhoto], from groups: [SimilarGroup], id: String) async {
        let photos = Self.sparingOneCopy(of: photos, in: groups)
        guard !photos.isEmpty, deletingID == nil else { return }
        deletingID = id
        defer { deletingID = nil }

        do {
            try await PhotoManager.shared.delete(assets: photos.map(\.asset))
        } catch {
            // «Не разрешать» in the system dialog — nothing changed.
            return
        }

        let deleted = Set(photos.map(\.id))
        deletedIDs.formUnion(deleted)
        // A group the user deleted from is decided: whatever is left in it stays.
        var resolved = 0
        for group in groups where group.photos.contains(where: { deleted.contains($0.id) }) {
            decisions.keep(group.photos.filter { !deleted.contains($0.id) })
            resolved += 1
        }
        decisions.forget(deleted)
        decisions.save()

        withAnimation(DS.Motion.standard) {
            duplicates = duplicates.compactMap(prepare)
            similar = similar.compactMap(prepare)
            syncSelection()
        }

        let freed = photos.reduce(0) { $0 + $1.bytes }
        DSHaptics.shared.play(.delete)
        toast = DSToastMessage(
            symbol: "trash.fill",
            text: resolved > 1
                ? "Удалено \(photos.count) фото · \(DS.Format.bytes(freed))"
                : "Группа разобрана · \(DS.Format.bytes(freed))",
            swatch: .delete
        )
    }

    /// Last line of defence: deleting from a duplicate group never takes every copy —
    /// its best stays, whatever ended up checked.
    private static func sparingOneCopy(of photos: [SimilarPhoto], in groups: [SimilarGroup]) -> [SimilarPhoto] {
        var ids = Set(photos.map(\.id))
        for group in groups where group.kind == .duplicate && group.photos.allSatisfy({ ids.contains($0.id) }) {
            ids.remove(group.bestID)
        }
        return photos.filter { ids.contains($0.id) }
    }

    func cancel() {
        scanTask?.cancel()
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
