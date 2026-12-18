import Foundation
import UIKit

/// Where a swipe deck stopped: what waits to be deleted or compressed and the swipes undo
/// can still take back. Together with `KeptMediaStore` it lets the deck pick up exactly
/// where it was — after leaving the screen or restarting the app.
///
/// A small JSON file of Photos local identifiers in Application Support:
/// read once on first use, written in the background shortly after a change.
@MainActor
final class SwipeProgressStore {
    static let photos = SwipeProgressStore(fileName: "swipe-progress-photos.json")
    static let videos = SwipeProgressStore(fileName: "swipe-progress-videos.json")

    nonisolated struct Step: Codable, Equatable, Sendable {
        enum Direction: String, Codable, Sendable { case left, right, up, down }
        let id: String
        let direction: Direction
        /// The swipe changed something undo has to revert.
        let didChange: Bool
        /// Up: the album it went into. Missing in steps saved before the album sheet.
        var album: String? = nil
    }

    nonisolated struct Snapshot: Codable, Equatable, Sendable {
        var delete: [String] = []
        var compress: [String] = []
        /// Oldest first, as the deck dealt them.
        var history: [Step] = []

        var isEmpty: Bool { delete.isEmpty && compress.isEmpty && history.isEmpty }
    }

    /// Undo reaches back this far after a restart; older steps are simply settled.
    static let historyLimit = 200

    private(set) var snapshot: Snapshot
    private let url: URL
    private var pendingSave: Task<Void, Never>?
    private static let writeQueue = DispatchQueue(label: "SwipeProgressStore.write", qos: .utility)

    private init(fileName: String) {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        url = folder.appending(path: fileName)
        snapshot = (try? JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url))) ?? Snapshot()
        NotificationCenter.default.addObserver(
            self, selector: #selector(flushPendingSave(_:)), name: UIApplication.willResignActiveNotification, object: nil
        )
    }

    /// Kept in memory at once, so a deck opened right after sees it; written a moment later.
    func update(_ next: Snapshot) {
        var next = next
        if next.history.count > Self.historyLimit {
            next.history.removeFirst(next.history.count - Self.historyLimit)
        }
        guard next != snapshot else { return }
        snapshot = next
        scheduleSave()
    }

    func clear() {
        update(Snapshot())
        if pendingSave != nil { saveNow() }
    }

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
        let snapshot = snapshot
        let url = url
        Self.writeQueue.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if snapshot.isEmpty {
                try? FileManager.default.removeItem(at: url)
            } else if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}

extension SwipeProgressStore.Step.Direction {
    init(_ direction: SwipeDirection) {
        switch direction {
        case .left: self = .left
        case .right: self = .right
        case .up: self = .up
        case .down: self = .down
        }
    }

    var swipe: SwipeDirection {
        switch self {
        case .left: .left
        case .right: .right
        case .up: .up
        case .down: .down
        }
    }
}
