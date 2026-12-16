import Observation

/// The tab/filter defines the pass. A new revision or quota updates its available cards.
struct SwipeReviewSource: Equatable {
    let key: String
    let revision: Int
    var allowance: Int = .max
}

/// A grid and its deck share selection. Only the order and undo history belong to this session.
@MainActor
@Observable
final class SwipeReviewSession<Item: Identifiable & Sendable> where Item.ID == String {
    private struct Step: Sendable {
        let direction: SwipeDirection
        let wasSelected: Bool
    }

    private(set) var source: SwipeReviewSource?
    private var items: [Item] = []
    /// Indices into the current snapshot. The prefix of length history.count was already seen.
    private var order: [Int] = []
    private var restartOrder: [Int] = []
    private var history: [Step] = []

    var done: Int { history.count }
    var total: Int { order.count }
    var canUndo: Bool { !history.isEmpty }

    func visible(limit: Int) -> [Item] {
        order.dropFirst(done).prefix(limit).map { items[$0] }
    }

    /// Evaluating the source can itself involve filtering a whole library.
    func prepare(for next: SwipeReviewSource, items load: () -> [Item]) async {
        guard source != next, !Task.isCancelled else { return }
        let fresh = load()
        let continuing = source?.key == next.key
        guard let result = await Self.index(
            fresh, previous: continuing ? items : [], order: continuing ? order : [],
            history: continuing ? history : []
        ), !Task.isCancelled else { return }
        items = fresh
        restartOrder = result.original
        order = result.order
        history = result.history
        source = next
    }

    /// Build once per snapshot, off the UI thread. Only retain integer offsets between swipes.
    @concurrent
    private static func index(
        _ items: [Item], previous: [Item], order: [Int], history: [Step]
    ) async -> (original: [Int], order: [Int], history: [Step])? {
        var offsets = [String: Int](minimumCapacity: items.count)
        var original: [Int] = []
        original.reserveCapacity(items.count)
        for (index, item) in items.enumerated() {
            if Task.isCancelled { return nil }
            let id = item.id
            guard offsets[id] == nil else { continue }
            offsets[id] = index
            original.append(index)
        }
        guard !order.isEmpty else { return (original, original, []) }

        // Preserve the pass through a rescan, replacing models even when the count is unchanged.
        // Lost cards also lose their undo steps. Newly eligible cards go at the end.
        var updated: [Int] = []
        updated.reserveCapacity(original.count)
        var retained: [Step] = []
        for (position, oldIndex) in order.enumerated() {
            if Task.isCancelled { return nil }
            guard let index = offsets.removeValue(forKey: previous[oldIndex].id) else { continue }
            updated.append(index)
            if position < history.count { retained.append(history[position]) }
        }
        if !offsets.isEmpty {
            for index in original where offsets[items[index].id] != nil { updated.append(index) }
        }
        return (original, updated, retained)
    }

    func restart() {
        order = restartOrder
        history.removeAll()
    }

    /// A card left the library mid-pass (hidden in the vault): it goes at once, without a step,
    /// so the deck doesn't flash it back while the screen's list catches up.
    func drop(_ id: String) {
        guard let position = order.firstIndex(where: { items[$0].id == id }) else { return }
        if position < history.count { history.remove(at: position) }
        order.remove(at: position)
        restartOrder.removeAll { items[$0].id == id }
    }

    /// Ignore a second throw from the same outgoing card.
    func record(_ id: String, _ direction: SwipeDirection, wasSelected: Bool) -> Bool {
        guard done < total, items[order[done]].id == id else { return false }
        history.append(Step(direction: direction, wasSelected: wasSelected))
        return true
    }

    func popLast() -> (item: Item, direction: SwipeDirection, wasSelected: Bool)? {
        guard let step = history.popLast() else { return nil }
        return (items[order[done]], step.direction, step.wasSelected)
    }
}
