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

    private init() {}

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
    func perform<T: Sendable>(
        _ kind: Kind,
        for owner: AnyObject,
        title: String,
        _ work: @escaping @MainActor () async -> T?
    ) async -> T? {
        let slot = Slot(token: UUID(), owner: ObjectIdentifier(owner), kind: kind, title: title)
        while true {
            guard await turn(for: slot) else { return nil }
            guard !Task.isCancelled else {
                done()
                return nil
            }
            let task = Task { await work() }
            stopRunning = { task.cancel() }
            let result = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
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
            Task { @MainActor in HeavyWork.shared.leaveQueue(slot.token) }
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
