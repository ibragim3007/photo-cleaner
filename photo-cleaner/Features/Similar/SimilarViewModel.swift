import Observation
import Photos
import SwiftUI
import UIKit

@MainActor
@Observable
final class SimilarViewModel {
    /// One for the app: a scan keeps going after the screen is left and is there on return.
    static let shared = SimilarViewModel()

    enum LibraryState: Equatable {
        case loading, denied, ready
        /// A big library before its first scan: the user picks where to start.
        case choosingScope
    }

    enum Tab: Hashable, CaseIterable {
        case duplicates, similar

        var title: String {
            switch self {
            case .duplicates: String(localized: "Duplicates")
            case .similar: String(localized: "Similar")
            }
        }
    }

    private(set) var libraryState: LibraryState = .loading
    private(set) var progress = SimilarScanProgress()
    /// A fresh scan is running behind groups restored from the last one.
    private(set) var isRefreshing = false
    private(set) var swipeRevision = 0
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

    private(set) var decisions: SimilarDecisions
    private let saveDecisions: (SimilarDecisions) -> Void
    /// The quota is shared with the grid. Currently all series are open.
    let quota: DailySwipeQuota

    init(
        decisions: SimilarDecisions = .load(),
        quota: DailySwipeQuota? = nil,
        snapshot: SimilarScanResult? = nil,
        saveDecisions: @escaping (SimilarDecisions) -> Void = { $0.save() }
    ) {
        self.decisions = decisions
        self.quota = quota ?? .similarGroups
        self.saveDecisions = saveDecisions
        if let snapshot {
            apply(snapshot, keepingOrder: false)
            libraryState = .ready
        }
    }

    /// Deleted this session — a scan that started earlier may still list them.
    @ObservationIgnored private var deletedIDs: Set<String> = []
    @ObservationIgnored private var scanTask: Task<SimilarScanResult, Never>?
    /// The scan in flight. Owned here, not by the screen, so leaving doesn't stop it.
    private var scanRun: Task<Void, Never>?
    /// Bumped by every scan, so an older one that was replaced can't apply its result.
    @ObservationIgnored private var scanGeneration = 0

    // MARK: Scope

    /// Which photos the scan looks at closely.
    private(set) var scope: SimilarScope = .all
    /// What the picker offers, with photo counts and time estimates.
    private(set) var scopeOptions: [SimilarScopeOption] = []
    /// «Проверить ещё»: the next stretch back in time, `nil` once the scope holds every photo.
    private(set) var nextScope: SimilarScopeOption?
    private(set) var libraryCount = 0

    /// Small libraries scan whole and never see the scope at all.
    var showsScope: Bool {
        libraryCount > SimilarScope.promptThreshold || scope != .all
    }

    // MARK: Derived

    func groups(for tab: Tab) -> [SimilarGroup] {
        tab == .duplicates ? duplicates : similar
    }

    var visibleGroups: [SimilarGroup] { groups(for: tab) }
    var isEmpty: Bool { duplicates.isEmpty && similar.isEmpty }

    // MARK: Free limit

    /// Groups the user can see and clean: the first ones left in today's portion.
    /// Everything else is scanned, counted and locked — see `lockedSummary(for:)`.
    func openGroups(for tab: Tab) -> [SimilarGroup] {
        let groups = groups(for: tab)
        return quota.isUnlimited ? groups : Array(groups.prefix(quota.remaining))
    }

    var openVisibleGroups: [SimilarGroup] { openGroups(for: tab) }

    private func openGroup(matching group: SimilarGroup) -> SimilarGroup? {
        let id = group.id
        return openGroups(for: group.kind == .duplicate ? .duplicates : .similar).first { $0.id == id }
    }

    /// What's behind the paywall in a tab.
    struct LockedSummary {
        var groups = 0
        /// Every photo in the locked groups.
        var photos = 0
        /// What cleaning them would free: all but the best of each group.
        var bytes: Int64 = 0
        /// Best shots of the first locked groups — blurred previews for the block.
        var covers: [SimilarPhoto] = []

        var isEmpty: Bool { groups == 0 }
    }

    func lockedSummary(for tab: Tab) -> LockedSummary {
        let locked = groups(for: tab).dropFirst(openGroups(for: tab).count)
        var summary = LockedSummary()
        for group in locked {
            summary.groups += 1
            summary.photos += group.photos.count
            summary.bytes += group.reclaimableBytes
            if summary.covers.count < 6, let best = group.best { summary.covers.append(best) }
        }
        return summary
    }

    /// Photos in the open groups of a tab — locked ones are counted by `lockedSummary(for:)`.
    func photoCount(for tab: Tab) -> Int {
        openGroups(for: tab).reduce(0) { $0 + $1.photos.count }
    }

    func isReviewed(_ group: SimilarGroup) -> Bool {
        decisions.isReviewed(group)
    }

    func selectedPhotos(in group: SimilarGroup) -> [SimilarPhoto] {
        group.photos.filter { selection.contains($0.id) }
    }

    /// Everything checked in the open groups of the current tab — what cleaning it all would free.
    var selectedBytes: Int64 {
        openVisibleGroups.flatMap(selectedPhotos(in:)).reduce(0) { $0 + $1.bytes }
    }

    /// Groups the bottom button works on: every open duplicate group (copies are safe
    /// to delete), but only open similar groups the user has looked at.
    /// Locked groups are never touched, whatever their check marks say.
    private var bulkGroups: [SimilarGroup] {
        openVisibleGroups.filter { tab == .duplicates || decisions.isReviewed($0) }
    }

    var deletablePhotos: [SimilarPhoto] { bulkGroups.flatMap(selectedPhotos(in:)) }
    var deletableBytes: Int64 { deletablePhotos.reduce(0) { $0 + $1.bytes } }

    /// The best photo of every group in both tabs — never suggested for deletion anywhere.
    private var protectedIDs: Set<String> = []

    private func groupsChanged() {
        protectedIDs = Set(duplicates.lazy.map(\.bestID)).union(similar.lazy.map(\.bestID))
        swipeRevision &+= 1
    }

    var allSuggestedSelected: Bool {
        let groups = openVisibleGroups
        let protected = protectedIDs
        let suggested = groups.flatMap { group in
            group.photos.filter { decisions.suggestsDeleting($0, in: group, protected: protected) }
        }
        return !suggested.isEmpty && suggested.allSatisfy { selection.contains($0.id) }
    }

    /// The first scan is running (a quiet rescan over shown results doesn't count): Home says «Ищем…».
    var isSearching: Bool { scanRun != nil && libraryState == .loading }

    // MARK: Loading

    func load() async {
        quota.rollOverIfNeeded()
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

        SimilarScopeStore.migrateIfNeeded()
        let saved = SimilarScopeStore.scope
        scope = saved ?? .all
        await refreshScopeOptions()

        // Before the first scan of a big library, ask where to start.
        if saved == nil, SimilarScopeStore.covered == nil, libraryCount > SimilarScope.promptThreshold {
            libraryState = .choosingScope
            return
        }

        // Show where the user left off right away; the scan below only refreshes it.
        var hasResult = libraryState == .ready
        if isEmpty, let restored = await Task.detached(priority: .userInitiated, operation: { SimilarSnapshot.restore() }).value {
            apply(restored, keepingOrder: false)
            hasResult = true
            if !isEmpty { libraryState = .ready }
        }

        // Nothing added or edited since the last scan of this scope: its groups still hold.
        // «Проверить снова» and pull-to-refresh still scan on demand.
        let current = scope
        if hasResult, await Task.detached(priority: .utility, operation: { SimilarScanStamp.isCurrent(for: current) }).value {
            libraryState = .ready
            return
        }
        await scan()
    }

    /// Full scan with the progress screen the first time, quietly in the background after.
    /// A scan already in flight is joined, not restarted.
    func scan() async {
        if let scanRun {
            await scanRun.value
            return
        }
        guard libraryState != .choosingScope, libraryState != .denied else { return }
        let run = Task { await performScan() }
        scanRun = run
        await run.value
        if scanRun == run { scanRun = nil }
    }

    private func performScan() async {
        let inBackground = libraryState == .ready
        isRefreshing = inBackground
        if !inBackground {
            libraryState = .loading
            // The progress screen's scan carries on in the snackbar if the screen is left.
            BackgroundJobs.shared.track(self)
        }

        scanGeneration += 1
        let generation = scanGeneration
        defer { if generation == scanGeneration { isRefreshing = false } }

        scanTask?.cancel()
        let scannedScope = scope
        let start = scannedScope.start()
        // Taken before the scan, so photos added while it runs are picked up next time.
        let token = PHPhotoLibrary.shared().currentChangeToken
        // A compression or another scan may be running: this one waits its turn. A quiet
        // rescan also steps aside for a compression started meanwhile, then starts over.
        let scanned = await HeavyWork.shared.perform(inBackground ? .refresh : .job, for: self, title: String(localized: "the similar photos search"), patience: .quietScan) { [self] () -> SimilarScanResult? in
            let task = Task.detached(priority: inBackground ? .utility : .userInitiated) { [self] in
                SimilarScanner.scan(since: start) { progress in
                    Task { @MainActor in self.progress = progress }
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
        // Left the screen, or a newer scan (another scope) took over.
        guard let result = scanned, !Task.isCancelled, generation == scanGeneration else { return }

        SimilarScopeStore.markScanned(from: start)
        // The stamp goes in after the snapshot: a stamp must never vouch for an older result.
        let stampToken = token
        Task.detached(priority: .utility) {
            SimilarSnapshot(result).save()
            SimilarScanStamp.save(stampToken, scope: scannedScope)
        }
        withAnimation(DS.Motion.standard) {
            apply(result, keepingOrder: inBackground)
        }
        libraryState = .ready
        if scanRun != nil { scanRun = nil }
        BackgroundJobs.shared.finished(self)
        await refreshScopeOptions()
    }

    /// Picked in the picker, the toolbar sheet or «Проверить ещё»: scans the new scope
    /// with the progress screen — a wider scope can take minutes.
    func choose(_ newScope: SimilarScope) async {
        SimilarScopeStore.scope = newScope
        let isSame = newScope == scope && libraryState == .ready
        scope = newScope
        guard !isSame else { return }
        progress = SimilarScanProgress()
        libraryState = .loading
        // A scan of the old scope gives way.
        scanRun?.cancel()
        scanRun = nil
        await scan()
    }

    /// Photo counts for the picker and the next stretch back — cheap PhotoKit counts, off the main thread.
    private func refreshScopeOptions() async {
        let current = scope
        let (total, options, next) = await Task.detached(priority: .utility) {
            let covered = SimilarScopeStore.covered
            var choices = SimilarScope.choices
            if !choices.contains(current) { choices.insert(current, at: choices.count - 1) }
            return (
                SimilarLibrary.count(),
                choices.map { SimilarLibrary.option(for: $0, covered: covered) },
                SimilarLibrary.next(after: current, covered: covered)
            )
        }.value
        libraryCount = total
        scopeOptions = options
        nextScope = next
    }

    /// The scope a big library should start with: the widest one with about a few minutes of work.
    var recommendedScope: SimilarScope {
        let budget = SimilarScope.promptThreshold
        return scopeOptions.last { $0.newPhotos <= budget }?.scope
            ?? scopeOptions.first?.scope
            ?? .recent(months: 3)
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
        // A fresh list opens on the tab with more to clean; a background refresh leaves it be.
        if !keepingOrder { tab = fullerTab }
    }

    /// The tab with more photos to clean (everything but each group's keeper).
    /// Duplicates win a tie: they're the safer place to start.
    private var fullerTab: Tab {
        func extra(_ groups: [SimilarGroup]) -> Int {
            groups.reduce(0) { $0 + max(0, $1.photos.count - 1) }
        }
        return extra(similar) > extra(duplicates) ? .similar : .duplicates
    }

    /// Rebuilds the check marks from the decisions for the groups as they are now —
    /// after a rescan or a deletion the best of a group can change.
    private func syncSelection() {
        groupsChanged()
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
        saveDecisions(decisions)
    }

    /// Header «Выбрать»: checks what the app suggests deleting.
    func selectSuggested(in group: SimilarGroup) {
        let protected = protectedIDs
        for photo in group.photos where decisions.suggestsDeleting(photo, in: group, protected: protected) {
            setSelected(true, photo, in: group, protected: protected)
        }
        decisions.markReviewed(group)
        saveDecisions(decisions)
    }

    /// Toolbar: «Выбрать все» trusts the suggestions for the open groups of the tab (and counts
    /// as a look at each), «Снять все» clears them.
    func toggleAll() {
        let selectAll = !allSuggestedSelected
        let protected = protectedIDs
        for group in openVisibleGroups {
            for photo in group.photos {
                let isOn = selectAll
                    ? (selection.contains(photo.id) || decisions.suggestsDeleting(photo, in: group, protected: protected))
                    : false
                setSelected(isOn, photo, in: group, protected: protected)
            }
            if selectAll { decisions.markReviewed(group) }
        }
        saveDecisions(decisions)
    }

    private func setSelected(_ isOn: Bool, _ photo: SimilarPhoto, in group: SimilarGroup, protected: Set<String>) {
        if isOn {
            selection.insert(photo.id)
        } else {
            selection.remove(photo.id)
        }
        decisions.setSelected(isOn, photo, in: group, protected: protected)
    }

    // MARK: Swipes

    /// Retain only the last decision. A rescan, deletion or vault move invalidates it.
    struct ReviewUndo {
        let revision: Int
        let group: SimilarGroup
        let index: Int
        let decisions: SimilarDecisions
        let keptAll: Bool
    }

    func review(_ group: SimilarGroup, keeping photo: SimilarPhoto?) -> ReviewUndo? {
        let id = group.id
        guard deletingID == nil, let index = openVisibleGroups.firstIndex(where: { $0.id == id }) else { return nil }
        let current = visibleGroups[index]
        let previous = decisions
        if let photo {
            guard let keeper = current.photos.first(where: { $0.id == photo.id }) else { return nil }
            makeBest(keeper, in: current)
        } else {
            keepAll(current, announce: false)
        }
        return ReviewUndo(revision: swipeRevision, group: current, index: index, decisions: previous, keptAll: photo == nil)
    }

    func undoReview(_ step: ReviewUndo) -> Bool {
        guard step.revision == swipeRevision, deletingID == nil,
              step.group.kind == (tab == .similar ? .similar : .duplicate) else { return false }
        if step.keptAll {
            if tab == .similar { similar.insert(step.group, at: step.index) }
            else { duplicates.insert(step.group, at: step.index) }
            quota.refund()
        } else {
            if tab == .similar { similar[step.index] = step.group }
            else { duplicates[step.index] = step.group }
        }
        decisions = step.decisions
        saveDecisions(decisions)
        syncSelection()
        DSHaptics.shared.play(.undo)
        return true
    }

    /// A partial pass includes only confirmed series, even in the Duplicates tab.
    private func reviewedGroups(in completed: Set<String>) -> [SimilarGroup] {
        openVisibleGroups.filter { completed.contains($0.id) && decisions.isReviewed($0) }
    }

    func reviewedPhotos(in completed: Set<String>) -> [SimilarPhoto] {
        let groups = reviewedGroups(in: completed)
        return Self.sparingOneCopy(of: groups.flatMap(selectedPhotos(in:)), in: groups)
    }

    func isMarked(_ photo: SimilarPhoto) -> Bool {
        selection.contains(photo.id)
    }

    /// From the deletion review: checks or unchecks one photo in the open group that holds it.
    func setMarked(_ isOn: Bool, _ photo: SimilarPhoto) {
        guard deletingID == nil,
              let group = openVisibleGroups.first(where: { $0.photos.contains { $0.id == photo.id } }) else { return }
        setSelected(isOn, photo, in: group, protected: protectedIDs)
        saveDecisions(decisions)
    }

    func deleteReviewed(_ preview: [SimilarPhoto], in completed: Set<String>) async {
        guard preview.map(\.id) == reviewedPhotos(in: completed).map(\.id) else { return }
        await deleteSelection(in: reviewedGroups(in: completed), id: Self.bulkDeletionID)
    }

    /// A photo went into the vault from a swipe card: it leaves its group, and a group of one is over.
    func forgetHidden(_ id: String) { forgetDeleted([id]) }

    /// Photos gone from the library by another screen's hand.
    func forgetDeleted(_ ids: Set<String>) {
        deletedIDs.formUnion(ids)
        selection.subtract(ids)
        func pruned(_ groups: [SimilarGroup]) -> [SimilarGroup] {
            groups.compactMap { group in
                var group = group
                group.photos.removeAll { ids.contains($0.id) }
                guard group.photos.count > 1 else { return nil }
                if ids.contains(group.bestID), let first = group.photos.first { group.bestID = first.id }
                return group
            }
        }
        duplicates = pruned(duplicates)
        similar = pruned(similar)
        syncSelection()
    }

    /// The photo tournament picked `winner` over `others`: it's the best of its group here too.
    func adopt(winner: String, over others: [String]) {
        decisions.best.subtract(others)
        decisions.best.insert(winner)
        decisions.selected.remove(winner)
        saveDecisions(decisions)
        duplicates = duplicates.compactMap(prepare)
        similar = similar.compactMap(prepare)
        syncSelection()
    }

    /// The other tab, while it still has groups to go through.
    var nextTab: Tab? {
        Tab.allCases.first { $0 != tab && !openGroups(for: $0).isEmpty }
    }

    /// «Оставить все»: nothing from this group gets deleted, now or after a rescan.
    func keepAll(_ group: SimilarGroup, announce: Bool = true) {
        guard let group = openGroup(matching: group) else { return }
        decisions.keep(group.photos)
        saveDecisions(decisions)
        selection.subtract(group.photos.map(\.id))
        remove(group)
        quota.consume()
        DSHaptics.shared.play(.keep)
        if announce { toast = DSToastMessage(symbol: "checkmark", text: String(localized: "Group sorted"), swatch: .keep) }
    }

    /// Makes `photo` the keeper: it moves to the front and the rest get checked.
    func makeBest(_ photo: SimilarPhoto, in group: SimilarGroup) {
        decisions.makeBest(photo, in: group)
        var updated = group
        updated.bestID = photo.id
        updated.reason = .chosenByUser
        updated.photos = [photo] + group.photos.filter { $0.id != photo.id }
        replace(updated)
        // Keep earlier explicit protections, including keepers in the other tab.
        let protected = protectedIDs
        for other in updated.photos {
            let isOn = decisions.suggestsDeleting(other, in: updated, protected: protected)
            setSelected(isOn, other, in: updated, protected: protected)
        }
        decisions.markReviewed(updated)
        saveDecisions(decisions)
        DSHaptics.shared.play(.tap)
    }

    /// `SimilarGroup.id` is built from the members, so it survives reordering and a new best.
    private func replace(_ group: SimilarGroup) {
        let id = group.id
        if group.kind == .duplicate {
            if let index = duplicates.firstIndex(where: { $0.id == id }) { duplicates[index] = group }
        } else if let index = similar.firstIndex(where: { $0.id == id }) {
            similar[index] = group
        }
        groupsChanged()
    }

    private func remove(_ group: SimilarGroup) {
        let id = group.id
        if group.kind == .duplicate { duplicates.removeAll { $0.id == id } }
        else { similar.removeAll { $0.id == id } }
        groupsChanged()
    }

    // MARK: Delete

    /// Deletes what's checked in one group; whatever is left there stays for good.
    func delete(_ group: SimilarGroup) async {
        guard let current = openGroup(matching: group) else { return }
        await deleteSelection(in: [current], id: current.id)
    }

    /// Bottom bar: everything checked in the groups it covers (see `bulkGroups`).
    func deleteSelected() async {
        await deleteSelection(in: bulkGroups, id: Self.bulkDeletionID)
    }

    /// Both entry points resolve the currently open groups before the first suspension.
    /// Derive the targets only from those groups, without searching the full list for each one.
    private func deleteSelection(in groups: [SimilarGroup], id: String) async {
        guard deletingID == nil else { return }
        let photos = Self.sparingOneCopy(of: groups.flatMap(selectedPhotos(in:)), in: groups)
        guard !photos.isEmpty else { return }
        let freed = photos.reduce(Int64(0)) { $0 + $1.bytes }
        deletingID = id
        defer { deletingID = nil }

        do {
            try await PhotoManager.shared.delete(assets: photos.map(\.asset), knownBytes: freed)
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
        quota.consume(resolved)
        decisions.forget(deleted)
        saveDecisions(decisions)

        withAnimation(DS.Motion.standard) {
            duplicates = duplicates.compactMap(prepare)
            similar = similar.compactMap(prepare)
            syncSelection()
        }

        DSHaptics.shared.play(.delete)
        toast = DSToastMessage(
            symbol: "trash.fill",
            text: resolved > 1
                ? String(localized: "Deleted \(photos.count) photos · \(DS.Format.bytes(freed))")
                : String(localized: "Group sorted · \(DS.Format.bytes(freed))"),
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

extension SimilarViewModel: BackgroundJob {
    var jobMode: AppMode { .similarPhotos }

    var jobStatus: BackgroundJobStatus? {
        switch libraryState {
        case .loading where scanRun != nil:
            if let waitingBehind {
                return BackgroundJobStatus(title: String(localized: "Similar search is queued"), detail: String(localized: "Starts after \(waitingBehind)"), progress: 0, isQueued: true)
            }
            return BackgroundJobStatus(title: String(localized: "Looking for similar photos"), detail: progress.snackbarDetail, progress: progress.overall)
        case .ready where scanRun == nil:
            let groups = duplicates.count + similar.count
            guard groups > 0 else {
                return BackgroundJobStatus(title: String(localized: "No similar photos"), detail: String(localized: "Your library is in good shape"), progress: nil)
            }
            let bytes = (duplicates + similar).reduce(Int64(0)) { $0 + $1.reclaimableBytes }
            return BackgroundJobStatus(
                title: String(localized: "Found \(groups) groups"),
                detail: String(localized: "You can free up \(DS.Format.bytes(bytes))"),
                progress: nil
            )
        default:
            return nil
        }
    }

    func cancelJob() { cancel() }

    /// The scan's progress screen is still in line behind a compression or another scan.
    var waitingBehind: String? { HeavyWork.shared.waitingBehind(self) }
}

private extension SimilarScanProgress {
    var snackbarDetail: String {
        if isCooling { return String(localized: "Your phone is cooling down, so it's a bit slower") }
        switch phase {
        case .reading: return String(localized: "Reading your library")
        case .fingerprinting: return total > 0 ? String(localized: "Analyzing photos · \(done) of \(total)") : String(localized: "Analyzing photos")
        case .comparing: return String(localized: "Comparing shots")
        case .ranking: return String(localized: "Picking the best ones")
        }
    }
}
