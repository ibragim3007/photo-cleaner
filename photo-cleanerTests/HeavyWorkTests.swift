import Foundation
import Testing
@testable import photo_cleaner

/// One heavy job at a time, and a hung one doesn't hold the rest forever.
@MainActor
struct HeavyWorkTests {
    private final class Owner {}

    /// Work that never ends and ignores being cancelled, like a call stuck inside Vision.
    private final class Hang {
        private var waiter: CheckedContinuation<Void, Never>?
        private(set) var runs = 0
        func run() async -> Int? {
            runs += 1
            await withCheckedContinuation { waiter = $0 }
            return nil
        }
        func end() { waiter?.resume(); waiter = nil }
    }

    private let patience = HeavyWork.Patience(toStop: 5, silence: 20)

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    @Test(.timeLimit(.minutes(1))) func jobGetsPastAHungRefresh() async throws {
        let work = HeavyWork(tick: .milliseconds(10)), hang = Hang()
        let scan = Owner(), compression = Owner()
        let refresh = Task { () -> Int? in
            await work.perform(.refresh, for: scan, title: "scan", patience: HeavyWork.Patience(toStop: 5, silence: nil)) {
                hang.runs == 0 ? await hang.run() : 7
            }
        }
        try await until { hang.runs == 1 }

        let compressed = await work.perform(.job, for: compression, title: "compression") { () -> Int? in 1 }
        #expect(compressed == 1)
        // The refresh starts over once the job is done.
        #expect(await refresh.value == 7)
        hang.end()
    }

    @Test(.timeLimit(.minutes(1))) func silentJobIsLeftBehind() async throws {
        let work = HeavyWork(tick: .milliseconds(10)), hang = Hang()
        let scan = Owner(), next = Owner()
        let stuck = Task { await work.perform(.job, for: scan, title: "scan", patience: patience) { await hang.run() } }
        try await until { hang.runs == 1 }
        let after = await work.perform(.job, for: next, title: "next") { () -> Int? in 2 }
        #expect(after == 2)
        #expect(await stuck.value == nil)

        // Waking up late, it must not take the turn away from whoever is running now.
        var release: CheckedContinuation<Void, Never>?
        let current = Task {
            await work.perform(.job, for: next, title: "current") { () -> Int? in
                await withCheckedContinuation { release = $0 }
                return 3
            }
        }
        try await until { release != nil }
        let queued = Task { await work.perform(.job, for: scan, title: "queued") { () -> Int? in 4 } }
        try await until { work.waitingBehind(scan) != nil }
        hang.end()
        try await Task.sleep(for: .milliseconds(50))
        #expect(work.waitingBehind(scan) == "current")
        release?.resume()
        #expect(await current.value == 3)
        #expect(await queued.value == 4)
    }

    @Test(.timeLimit(.minutes(1))) func slowJobThatReportsIsNotCutShort() async {
        let work = HeavyWork(tick: .milliseconds(10)), scan = Owner()
        // Far longer than its patience for silence, but never silent.
        let result = await work.perform(.job, for: scan, title: "scan", patience: patience) { () -> Int? in
            for _ in 0..<100 {
                try? await Task.sleep(for: .milliseconds(10))
                work.progressed(scan)
            }
            return Task.isCancelled ? nil : 5
        }
        #expect(result == 5)
    }

    @Test(.timeLimit(.minutes(1))) func compressionIsWaitedForToTheEnd() async throws {
        let work = HeavyWork(tick: .milliseconds(1)), hang = Hang()
        let compression = Owner(), next = Owner()
        let run = Task { await work.perform(.job, for: compression, title: "compression") { await hang.run() } }
        try await until { hang.runs == 1 }
        run.cancel()
        let after = Task { await work.perform(.job, for: next, title: "next") { () -> Int? in 6 } }
        try await Task.sleep(for: .milliseconds(200))
        #expect(work.waitingBehind(next) == "compression")
        hang.end()
        #expect(await after.value == 6)
    }
}

/// Measurements saved midway speed up the next scan but aren't its result.
struct JunkCacheTests {
    private let metrics = JunkMetrics(modified: 0, sharpness: 1, mean: 1, spread: 1, blackShare: 1, whiteShare: 0, litShare: 0, highlight: 1)

    @Test func partialCacheHasNoFindings() {
        #expect(!JunkCache().hasFindings)
        #expect(JunkCache(entries: ["a": metrics]).hasFindings)
        #expect(!JunkCache(entries: ["a": metrics], isPartial: true).hasFindings)
    }

    @Test func cacheFromBeforeTheFlagStillLoads() throws {
        struct Old: Codable { var version: Int; var entries: [String: JunkMetrics] }
        let data = try PropertyListEncoder().encode(Old(version: JunkCache.version, entries: ["a": metrics]))
        #expect(try PropertyListDecoder().decode(JunkCache.self, from: data).hasFindings)
    }
}
