import Foundation
import Observation

/// Photos and videos the user decided to keep. They don't come back in later swipe sessions.
///
/// Kept as a small JSON list of Photos local identifiers in Application Support:
/// read once on first use, written in the background after each change.
/// Observable, so views showing the count update on their own.
@MainActor
@Observable
final class KeptMediaStore {
    static let photos = KeptMediaStore(fileName: "kept-photos.json")
    static let videos = KeptMediaStore(fileName: "kept-videos.json")
    /// «Похожие»: groups kept whole with «Оставить все», by `SimilarGroup.id`.
    static let similarGroups = KeptMediaStore(fileName: "kept-similar-groups.json")

    private(set) var ids: Set<String>
    @ObservationIgnored private let url: URL

    var count: Int { ids.count }

    /// One serial queue for every store: writes land in the order they were made.
    private static let writeQueue = DispatchQueue(label: "KeptMediaStore.write", qos: .utility)

    private init(fileName: String) {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = folder.appending(path: fileName)
        if let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([String].self, from: data) {
            ids = Set(list)
        } else {
            ids = []
        }
    }

    func contains(_ id: String) -> Bool {
        ids.contains(id)
    }

    func insert(_ id: String) {
        guard ids.insert(id).inserted else { return }
        save()
    }

    func remove(_ id: String) {
        guard ids.remove(id) != nil else { return }
        save()
    }

    /// Everything kept comes back into future decks.
    func removeAll() {
        guard !ids.isEmpty else { return }
        ids.removeAll()
        save()
    }

    private func save() {
        let snapshot = ids.sorted()
        let url = url
        Self.writeQueue.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
