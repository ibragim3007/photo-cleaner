import Foundation
import Observation
import UIKit

/// Photos and videos the user decided to keep. They don't come back in later swipe sessions.
///
/// Kept as a small JSON list of Photos local identifiers in Application Support:
/// read once on first use, written in the background in short batches.
/// Observable, so views showing the count update on their own.
@MainActor
@Observable
final class KeptMediaStore {
    static let photos = KeptMediaStore(fileName: "kept-photos.json")
    static let videos = KeptMediaStore(fileName: "kept-videos.json")

    private(set) var ids: Set<String>
    @ObservationIgnored private let url: URL
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    var count: Int { ids.count }

    /// One serial queue for every store: writes land in the order they were made.
    private static let writeQueue = DispatchQueue(label: "KeptMediaStore.write", qos: .utility)

    private convenience init(fileName: String) {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(url: folder.appending(path: fileName))
    }

    init(url: URL) {
        self.url = url
        // Set uses the same JSON array format as the original sorted list.
        ids = (try? JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: url))) ?? []
        NotificationCenter.default.addObserver(
            self, selector: #selector(flushPendingSave(_:)), name: UIApplication.willResignActiveNotification, object: nil
        )
    }

    func contains(_ id: String) -> Bool {
        ids.contains(id)
    }

    func insert(_ id: String) {
        guard ids.insert(id).inserted else { return }
        scheduleSave()
    }

    func remove(_ id: String) {
        guard ids.remove(id) != nil else { return }
        scheduleSave()
    }

    /// Everything kept comes back into future decks.
    func removeAll() {
        guard !ids.isEmpty || pendingSave != nil else { return }
        ids.removeAll()
        saveNow()
    }

    /// Bound the wait from the first change even during a continuous run of swipes.
    private func scheduleSave() {
        guard pendingSave == nil else { return }
        pendingSave = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            self?.saveNow()
        }
    }

    @objc private func flushPendingSave(_ notification: Notification) {
        if pendingSave != nil { saveNow() }
    }

    private func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        let snapshot = ids
        let url = url
        Self.writeQueue.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
