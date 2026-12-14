// Standalone regression test. Run from the repository root with
// swiftc -O photo-cleaner/Features/Swipe/SwipeReviewSession.swift scripts/SwipeReviewSessionTests.swift -o /tmp/swipe-review-tests && /tmp/swipe-review-tests
import Foundation
import Synchronization

// The app's direction also has SwiftUI drawing properties. Only the cases matter here.
enum SwipeDirection: Equatable { case left, right, up, down }

private struct Card: Identifiable, Sendable {
    let value: Int
    var version = 0
    static let reads = Mutex(0)
    var id: String {
        Self.reads.withLock { $0 += 1 }
        return String(value)
    }
}

@main
struct SwipeReviewSessionTests {
    @MainActor
    static func main() async {
        let session = SwipeReviewSession<Card>()
        let initial = SwipeReviewSource(key: "all", revision: 1)
        func visible() -> [Int] { session.visible(limit: 4).map(\.value) }
        await session.prepare(for: initial) { [1, 2, 2, 3, 4, 5].map { Card(value: $0) } }
        precondition(visible() == [1, 2, 3, 4] && session.total == 5)
        precondition(session.record("1", .right, wasSelected: false))
        precondition(!session.record("1", .right, wasSelected: false))
        precondition(session.record("2", .left, wasSelected: true))
        await session.prepare(for: initial) { fatalError("Returning from the grid rebuilt the deck") }
        precondition(visible() == [3, 4, 5] && session.done == 2)

        // Same count, new order, one removed swipe and one removed pending item.
        await session.prepare(for: .init(key: "all", revision: 2)) {
            [6, 5, 2, 4, 7, 7].map { Card(value: $0, version: 1) }
        }
        precondition(visible() == [4, 5, 6, 7] && session.total == 5 && session.done == 1)
        let undo = session.popLast()!
        precondition(undo.item.value == 2 && undo.item.version == 1)
        precondition(undo.direction == .left && undo.wasSelected)
        precondition(!session.canUndo && session.popLast() == nil)
        precondition(visible() == [2, 4, 5, 6])
        session.restart()
        precondition(visible() == [6, 5, 2, 4])
        precondition(session.record("6", .right, wasSelected: false))

        await session.prepare(for: .init(key: "live", revision: 2)) { [Card(value: 9)] }
        precondition(session.done == 0 && !session.canUndo && visible() == [9])
        precondition(session.record("9", .left, wasSelected: false))
        precondition(session.done == session.total && visible().isEmpty)
        precondition(session.popLast()?.wasSelected == false && visible() == [9])
        await session.prepare(for: .init(key: "live", revision: 2, allowance: 0)) { [] }
        precondition(session.total == 0 && !session.canUndo)
        let cancelled = Task { @MainActor in
            await session.prepare(for: initial) { fatalError("Cancelled source was loaded") }
        }
        cancelled.cancel()
        await cancelled.value
        precondition(session.source?.allowance == 0)

        // One ID read per throw. Regressions that rebuild a dictionary or scan the tail fail
        // independently of the machine's speed. Also exercise undo after a long history.
        for count in [1_000, 10_000, 50_000] {
            let cards = (0..<count).map { Card(value: $0) }
            await session.prepare(for: .init(key: "all", revision: count)) { cards }
            Card.reads.withLock { $0 = 0 }
            let start = ContinuousClock.now
            for i in 0..<count {
                let window = session.visible(limit: 4)
                precondition(window.count == min(4, count - i) && window.first?.value == i)
                precondition(session.done == i && session.total == count)
                precondition(session.record(String(i), .right, wasSelected: false))
            }
            let elapsed = start.duration(to: .now)
            precondition(visible().isEmpty && session.canUndo)
            for i in (0..<count).reversed() { precondition(session.popLast()?.item.value == i) }
            let reads = Card.reads.withLock { $0 }
            precondition(reads <= count && session.done == 0)
            print(count, "swipes:", elapsed, "ID reads:", reads)
        }
        print("Swipe review tests passed")
    }
}
