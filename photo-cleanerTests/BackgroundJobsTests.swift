import Foundation
import Testing
@testable import photo_cleaner

/// Which job the app-wide snackbar speaks for.
@MainActor
@Suite(.serialized)
struct BackgroundJobsTests {
    private final class Job: BackgroundJob {
        let jobMode = AppMode.compressVideos
        var jobStatus: BackgroundJobStatus?
        init(isQueued: Bool) {
            jobStatus = BackgroundJobStatus(title: "", detail: "", progress: 0, isQueued: isQueued)
        }
        func cancelJob() {}
    }

    @Test func queuedJobDoesNotHideTheRunningOne() {
        let jobs = BackgroundJobs.shared
        let running = Job(isQueued: false), queued = Job(isQueued: true)
        jobs.track(running)
        jobs.track(queued)
        defer { jobs.release(running); jobs.release(queued) }

        #expect(jobs.offScreen === running)
        // The running one has its own screen up: the snackbar is free for the queued one.
        jobs.appeared(running)
        #expect(jobs.offScreen === queued)
        jobs.disappeared(running)
        #expect(jobs.offScreen === running)
        // Its turn came.
        jobs.release(running)
        #expect(jobs.offScreen === queued)
    }
}

/// The number on the opened gift is the number the swipe screen starts from.
@MainActor
struct SwipeGiftTests {
    @Test(arguments: [0, 50]) func giftShowsWhatTheSwipeScreenCounts(saved: Int) throws {
        let defaults = try #require(UserDefaults(suiteName: "SwipeGiftTests.\(UUID().uuidString)"))
        defaults.set(Date.distantPast, forKey: "test.welcomeDay")
        defaults.set(saved, forKey: "test.reserve")
        let quota = DailySwipeQuota(key: "test", kind: .photos, premium: PremiumAccess(defaults: defaults), defaults: defaults)
        let gift = try #require(quota.collectGift())
        #expect(gift.available == quota.limit)
        #expect(gift.savedBonus == saved)
    }

    @Test func bonusSpentBeforeOpeningStillCounts() throws {
        let defaults = try #require(UserDefaults(suiteName: "SwipeGiftTests.\(UUID().uuidString)"))
        defaults.set(Date.distantPast, forKey: "test.welcomeDay")
        defaults.set(50, forKey: "test.reserve")
        let quota = DailySwipeQuota(key: "test", kind: .photos, premium: PremiumAccess(defaults: defaults), defaults: defaults)
        quota.consume(10)
        let gift = try #require(quota.collectGift())
        #expect(gift.available == quota.limit)
    }
}
