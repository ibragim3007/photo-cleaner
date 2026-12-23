import Foundation
import Testing
@testable import photo_cleaner

/// Events wait for the server, survive a restart and don't repeat.
@MainActor
struct AppAnalyticsTests {
    /// Stands in for the server.
    final class Server {
        var answer = AppAnalytics.Delivery.accepted
        private(set) var batches: [AppAnalytics.Batch] = []
        func take(_ batch: AppAnalytics.Batch) -> AppAnalytics.Delivery {
            batches.append(batch)
            return answer
        }
    }

    private let defaults: UserDefaults
    private let file = FileManager.default.temporaryDirectory.appending(path: "analytics-\(UUID()).json")
    private let server = Server()

    init() {
        let suite = "analytics-\(UUID())"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    /// A new run of the app.
    private func launch() -> AppAnalytics {
        AppAnalytics(defaults: defaults, file: file, isEnabled: true, revenueCatID: { "$RCAnonymousID:test" }, isPremium: { true }) { [server] in server.take($0) }
    }

    @Test func eventsLeaveInOrderAndOnlyOnce() async {
        let analytics = launch()
        analytics.track("one", ["mode": "photos", "count": 3])
        analytics.track("two")
        await analytics.flush()
        await analytics.flush()
        #expect(server.batches.count == 1)
        #expect(server.batches[0].events.map(\.name) == ["one", "two"])
        #expect(server.batches[0].events.map(\.seq) == [1, 2])
        #expect(server.batches[0].events[0].params == ["mode": .text("photos"), "count": .number(3)])
        #expect(analytics.queue.isEmpty)
    }

    @Test func batchesSayWhoItIsInRevenueCat() async {
        let analytics = launch()
        analytics.track("one")
        await analytics.flush()
        let install = server.batches.first?.install
        #expect(install?.revenueCatId == "$RCAnonymousID:test")
        #expect(install?.id.uuidString.lowercased() == analytics.linkID, "the same ID goes to RevenueCat")
    }

    @Test func batchesSayWhatDeviceItIs() async throws {
        let analytics = launch()
        analytics.track("one")
        await analytics.flush()
        let install = try #require(server.batches.first?.install)
        #expect(install.deviceModel.hasPrefix("iPhone") || install.deviceModel.hasPrefix("iPad"))
        #expect(install.isPremium)
    }

    @Test func swipesGoTogetherBeforeTheNextEvent() {
        let analytics = launch()
        for number in 1...30 { analytics.countSwipe(of: "photos", toDelete: number <= 10) }
        analytics.countSwipe(of: "videos", toDelete: true)
        analytics.track("cleanup_done")
        #expect(analytics.queue.map(\.name) == ["swipes_done", "swipes_done", "swipes_done", "cleanup_done"])
        #expect(analytics.queue[0].params == ["mode": .text("photos"), "count": .number(25), "to_delete": .number(10)])
        #expect(analytics.queue[1].params == ["mode": .text("photos"), "count": .number(5), "to_delete": .number(0)])
        #expect(analytics.queue[2].params == ["mode": .text("videos"), "count": .number(1), "to_delete": .number(1)])
    }

    @Test func leavingTheAppSendsTheSwipes() {
        let analytics = launch()
        analytics.appDidOpen()
        analytics.countSwipe(of: "photos", toDelete: false)
        analytics.appDidLeave()
        #expect(analytics.queue.map(\.name) == ["session_start", "swipes_done", "app_background"])
    }

    @Test func offlineEventsWaitThroughARestart() async {
        server.answer = .failed
        let first = launch()
        first.appDidOpen()
        first.track("one")
        first.appDidLeave()

        server.answer = .accepted
        let second = launch()
        second.track("two")
        await second.flush()
        let events = server.batches.last?.events ?? []
        #expect(events.map(\.name) == ["session_start", "one", "app_background", "two"])
        #expect(events.map(\.seq) == [1, 2, 3, 4], "the count goes on after a restart")
        #expect(Set(server.batches.map(\.install.id)).count == 1)
    }

    @Test func aCrashDoesNotTurnTheTimeBack() async throws {
        let first = launch()
        first.appDidOpen()
        try await Task.sleep(for: .milliseconds(300))
        first.track("before")
        let before = try #require(first.queue.last?.activeSeconds)
        #expect(before >= 0.3)

        // Killed on the spot: no trip to the background.
        let second = launch()
        second.appDidOpen()
        second.track("after")
        #expect(try #require(second.queue.last?.activeSeconds) >= before)
    }

    @Test func aRefusedBatchDoesNotBlockTheRest() async {
        server.answer = .rejected
        let analytics = launch()
        analytics.track("bad")
        await analytics.flush()
        #expect(analytics.queue.isEmpty)
    }

    @Test func aLongQueueGoesInBatches() async {
        let analytics = launch()
        for _ in 0..<250 { analytics.track("swipe") }
        await analytics.flush()
        #expect(server.batches.map(\.events.count) == [100, 100, 50])
    }

    @Test func aShortBreakKeepsTheVisitALongOneStartsAnother() {
        let analytics = launch()
        analytics.appDidOpen()
        analytics.appDidLeave(at: .now)
        analytics.appDidOpen(at: .now + 60)
        analytics.track("same")
        analytics.appDidLeave(at: .now)
        analytics.appDidOpen(at: .now + AppAnalytics.sessionBreak + 1)
        analytics.track("new")
        let visits = Dictionary(analytics.queue.map { ($0.name, $0.sessionId) }, uniquingKeysWith: { first, _ in first })
        #expect(visits["same"] == visits["session_start"])
        #expect(visits["new"] != visits["same"])
        #expect(analytics.queue.count { $0.name == "session_start" } == 2)
    }

    @Test func resetMakesANewInstall() async {
        let analytics = launch()
        analytics.track("old")
        await analytics.flush()
        analytics.reset()
        await analytics.flush()
        #expect(server.batches.count == 2)
        #expect(server.batches[0].install.id != server.batches[1].install.id)
        #expect(server.batches[1].events.map(\.seq) == [1])
    }
}
