import Foundation
import Observation

/// Lets one heavy job at a time work the phone: compressing, scanning the library.
///
/// Two at once (compressing videos while «Похожие» scans) heat the phone, drain the battery
/// and can get the app killed for memory. So every heavy job waits its turn here:
/// - a job the person started (compression, a scan with its progress screen) runs strictly
///   one after another, in the order they were started;
/// - a quiet refresh (a rescan behind results already on screen, the storage breakdown)
///   waits for every job, and one already running steps aside when a job arrives —
///   it is stopped and starts over once the job is done.
///
/// Work that only reads (`Patience.scan`) can't hold the line forever: told to stop and not
/// stopping, or silent for too long, it is left behind and the next one goes.
///
/// Swipe decks and other screens never wait here: they're what the person is doing right now.
@MainActor
@Observable
final class HeavyWork {
    static let shared = HeavyWork()

    enum Kind: Equatable {
        /// Started by the person; the queue keeps their order.
        case job
        /// Nobody waits on it; gives way to any job.
        case refresh
    }

    /// How long to put up with work that doesn't respond, in seconds of the app running.
    /// The work itself can't be killed, only no longer waited for, so this is just for work
    /// that is harmless when it wakes up late. Compression isn't: it writes files.
    struct Patience {
        /// From being told to stop to being left behind.
        var toStop: Int
        /// Without a `progressed(_:)` call; `nil` — as long as it takes.
        var silence: Int?

        /// Reads the library, reports progress every batch.
        static let scan = Patience(toStop: 10, silence: 60)
        /// Reads the library, but may honestly stay silent for long.
        static let quietScan = Patience(toStop: 10, silence: nil)
    }

    private struct Slot: Equatable {
        let token: UUID
        let owner: ObjectIdentifier
        let kind: Kind
        /// What it does, in the genitive: «после **сжатия видео**».
        let title: String
    }

    private var running: Slot?
    /// Jobs first, then refreshes; each in the order they asked.
    private var queue: [Slot] = []

    @ObservationIgnored private var turns: [UUID: CheckedContinuation<Bool, Never>] = [:]
    @ObservationIgnored private var stopRunning: (() -> Void)?
    /// The running refresh was told to step aside for a job.
    @ObservationIgnored private var preempted = false
    /// Grows with every sign of life from the running work.
    @ObservationIgnored private var beats = 0
    /// One «second» of `Patience`; shorter in tests.
    @ObservationIgnored private let tick: Duration

    init(tick: Duration = .seconds(1)) {
        self.tick = tick
    }

    // MARK: Reading

    /// While `owner` waits its turn: what it waits for, in the genitive («сжатия видео»).
    func waitingBehind(_ owner: AnyObject) -> String? {
        let id = ObjectIdentifier(owner)
        guard queue.contains(where: { $0.owner == id }) else { return nil }
        return running?.title
    }

    // MARK: Running

    /// Runs `work` once nothing else heavy is running.
    ///
    /// Returns `nil` when the calling task is cancelled, waiting or running. A refresh
    /// pushed aside by a job runs `work` again from the start once its turn comes back,
    /// so `work` must cope with being cancelled and called anew.
    ///
    /// With `patience`, `nil` from a caller that isn't cancelled means the work hung.
    func perform<T: Sendable>(
        _ kind: Kind,
        for owner: AnyObject,
        title: String,
        patience: Patience? = nil,
        _ work: @escaping @MainActor () async -> T?
    ) async -> T? {
        let slot = Slot(token: UUID(), owner: ObjectIdentifier(owner), kind: kind, title: title)
        while true {
            guard await turn(for: slot) else { return nil }
            guard !Task.isCancelled else {
                done()
                return nil
            }
            let attempt = Attempt<T>()
            let task = Task { attempt.end(with: await work()) }
            stopRunning = { task.cancel() }
            let watch = patience.map { patience in
                Task { await self.watch(task, patience) { attempt.end(with: nil) } }
            }
            let result = await withTaskCancellationHandler {
                await attempt.value()
            } onCancel: {
                task.cancel()
            }
            watch?.cancel()
            let steppedAside = preempted && !Task.isCancelled
            done()
            if steppedAside { continue }
            return Task.isCancelled ? nil : result
        }
    }

    /// `perform` for work with no result.
    func perform(
        _ kind: Kind,
        for owner: AnyObject,
        title: String,
        _ work: @escaping @MainActor () async -> Void
    ) async {
        let _: Bool? = await perform(kind, for: owner, title: title) {
            await work()
            return true
        }
    }

    /// The running work of `owner` moved on: it's slow, not stuck.
    func progressed(_ owner: AnyObject) {
        guard running?.owner == ObjectIdentifier(owner) else { return }
        beats &+= 1
    }

    /// Calls `giveUp` once `task` runs out of `patience`. Counts ticks, not time on the clock:
    /// an app put to sleep in the middle isn't a job that hung.
    private func watch(_ task: Task<Void, Never>, _ patience: Patience, giveUp: () -> Void) async {
        var stopping = 0
        var silent = 0
        var seen = beats
        while true {
            do { try await Task.sleep(for: tick) } catch { return }
            if task.isCancelled {
                stopping += 1
                if stopping >= patience.toStop { return giveUp() }
            } else if beats != seen {
                seen = beats
                silent = 0
            } else if let limit = patience.silence {
                silent += 1
                if silent >= limit {
                    task.cancel()
                    return giveUp()
                }
            }
        }
    }

    /// One run of the work: over when the work ends or when nobody waits for it any more,
    /// whichever comes first.
    @MainActor
    private final class Attempt<T: Sendable> {
        private var isOver = false
        private var result: T?
        private var waiter: CheckedContinuation<T?, Never>?

        func end(with result: T?) {
            guard !isOver else { return }
            isOver = true
            self.result = result
            waiter?.resume(returning: result)
            waiter = nil
        }

        func value() async -> T? {
            if isOver { return result }
            return await withCheckedContinuation { waiter = $0 }
        }
    }

    /// Waits until `slot` may run; `false` if the caller was cancelled first.
    private func turn(for slot: Slot) async -> Bool {
        guard !Task.isCancelled else { return false }
        if running == nil, queue.isEmpty {
            running = slot
            return true
        }
        if slot.kind == .job, running?.kind == .refresh, !preempted {
            preempted = true
            stopRunning?()
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { turn in
                turns[slot.token] = turn
                let index = slot.kind == .job
                    ? queue.firstIndex { $0.kind == .refresh } ?? queue.endIndex
                    : queue.endIndex
                queue.insert(slot, at: index)
            }
        } onCancel: {
            Task { @MainActor in self.leaveQueue(slot.token) }
        }
    }

    /// The running slot is over: the next one in line goes.
    private func done() {
        running = nil
        stopRunning = nil
        preempted = false
        guard !queue.isEmpty else { return }
        let next = queue.removeFirst()
        running = next
        turns.removeValue(forKey: next.token)?.resume(returning: true)
    }

    private func leaveQueue(_ token: UUID) {
        guard let index = queue.firstIndex(where: { $0.token == token }) else { return }
        queue.remove(at: index)
        turns.removeValue(forKey: token)?.resume(returning: false)
    }
}
