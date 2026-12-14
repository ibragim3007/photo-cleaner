import Foundation

/// What the user decided in «Похожие», by photo — so work can stop at any group
/// and pick up there later, even after a rescan regroups the library.
///
/// Decisions are kept per photo, not per group: when a new shot joins a series
/// the user already sorted, only the new shot needs a look.
nonisolated struct SimilarDecisions: Codable, Sendable {
    /// Photos the user chose to keep: a group made only of these is done.
    var kept: Set<String> = []
    /// Photos in groups the user has looked at.
    var reviewed: Set<String> = []
    /// Photos the user made the best of their group.
    var best: Set<String> = []
    /// Checked although the app suggested keeping them.
    var selected: Set<String> = []
    /// Unchecked although the app suggested deleting them.
    var unselected: Set<String> = []

    // MARK: Queries

    /// Every photo was kept — nothing left to decide.
    func isResolved(_ group: SimilarGroup) -> Bool {
        group.photos.allSatisfy { kept.contains($0.id) }
    }

    func isReviewed(_ group: SimilarGroup) -> Bool {
        group.photos.allSatisfy { reviewed.contains($0.id) }
    }

    /// The app suggests deleting everything but the best, minus what the user kept.
    ///
    /// `protected` is the best photo of every group on screen: a duplicate's keeper can
    /// also sit in a «Похожие» group, and the app must never suggest deleting a photo
    /// it suggests keeping elsewhere. A photo the user made the best is protected too.
    func suggestsDeleting(_ photo: SimilarPhoto, in group: SimilarGroup, protected: Set<String>) -> Bool {
        photo.id != group.bestID
            && !kept.contains(photo.id)
            && !best.contains(photo.id)
            && !protected.contains(photo.id)
    }

    func isSelected(_ photo: SimilarPhoto, in group: SimilarGroup, protected: Set<String>) -> Bool {
        if selected.contains(photo.id) { return true }
        if unselected.contains(photo.id) { return false }
        return suggestsDeleting(photo, in: group, protected: protected)
    }

    // MARK: Changes

    /// Stores the check mark as an override only when it differs from the suggestion.
    mutating func setSelected(_ isOn: Bool, _ photo: SimilarPhoto, in group: SimilarGroup, protected: Set<String>) {
        selected.remove(photo.id)
        unselected.remove(photo.id)
        guard isOn != suggestsDeleting(photo, in: group, protected: protected) else { return }
        if isOn {
            selected.insert(photo.id)
        } else {
            unselected.insert(photo.id)
        }
    }

    mutating func markReviewed(_ group: SimilarGroup) {
        reviewed.formUnion(group.photos.map(\.id))
    }

    mutating func makeBest(_ photo: SimilarPhoto, in group: SimilarGroup) {
        best.subtract(group.photos.map(\.id))
        best.insert(photo.id)
    }

    /// Keeps `photos` for good; their overrides no longer matter.
    mutating func keep(_ photos: [SimilarPhoto]) {
        let ids = photos.map(\.id)
        kept.formUnion(ids)
        reviewed.formUnion(ids)
        selected.subtract(ids)
        unselected.subtract(ids)
    }

    /// Deleted photos are gone from the library — nothing to remember about them.
    mutating func forget(_ ids: Set<String>) {
        kept.subtract(ids)
        reviewed.subtract(ids)
        best.subtract(ids)
        selected.subtract(ids)
        unselected.subtract(ids)
    }

    // MARK: Storage

    private static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "similar-decisions.json")
    }

    private static let writeQueue = DispatchQueue(label: "SimilarDecisions.write", qos: .utility)

    static func load() -> SimilarDecisions {
        guard let data = try? Data(contentsOf: url),
              let decisions = try? JSONDecoder().decode(SimilarDecisions.self, from: data)
        else { return SimilarDecisions() }
        return decisions
    }

    /// Writes in the background; writes land in the order they were made.
    func save() {
        let snapshot = self
        let url = Self.url
        Self.writeQueue.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
            LibraryMeasurements.savedAnalysisChanged()
        }
    }
}
