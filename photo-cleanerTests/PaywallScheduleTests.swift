import Foundation
import Testing
@testable import photo_cleaner

/// The paywall on every launch, and the gift that follows it once.
struct PaywallScheduleTests {
    @Test func firstLaunchEndsOnboardingWithItsOwnPaywallNotAnother() {
        let schedule = PaywallSchedule(defaults: Self.defaults())
        schedule.recordLaunch()
        #expect(!schedule.claimLaunchPaywall(onboardingCompleted: false, isPremium: false))
    }

    @Test func everyLaterLaunchOpensThePaywallOnce() {
        let defaults = Self.defaults()
        for _ in 1...3 {
            let schedule = PaywallSchedule(defaults: defaults)  // a new run of the app
            schedule.recordLaunch()
            #expect(schedule.claimLaunchPaywall(onboardingCompleted: true, isPremium: false))
            #expect(!schedule.claimLaunchPaywall(onboardingCompleted: true, isPremium: false), "once per launch")
        }
    }

    @Test func premiumNeverSeesTheLaunchPaywall() {
        let schedule = PaywallSchedule(defaults: Self.defaults())
        schedule.recordLaunch()
        #expect(!schedule.claimLaunchPaywall(onboardingCompleted: true, isPremium: true))
    }

    @Test func giftComesOnLaunchesTwoFiveEightEleven() {
        let defaults = Self.defaults()
        var giftLaunches: [Int] = []
        for launch in 1...12 {
            let schedule = PaywallSchedule(defaults: defaults)  // a new run of the app
            schedule.recordLaunch()
            if schedule.claimGift(available: true) { giftLaunches.append(launch) }
        }
        #expect(giftLaunches == [2, 5, 8, 11])
    }

    @Test func giftComesOnceAGiftLaunchEvenIfThePaywallClosesAgain() {
        let defaults = Self.defaults()
        PaywallSchedule(defaults: defaults).recordLaunch()
        let second = PaywallSchedule(defaults: defaults)
        second.recordLaunch()
        #expect(second.claimGift(available: true))
        #expect(!second.claimGift(available: true), "the next paywall of the same launch closes plainly")
    }

    @Test func otherLaunchesHaveNoGiftHoweverOftenThePaywallCloses() {
        let schedule = PaywallSchedule(defaults: Self.defaults())
        schedule.recordLaunch()  // the first
        for _ in 1...5 { #expect(!schedule.claimGift(available: true)) }
    }

    @Test func noMonthToGiveMeansNoGiftButTheLaunchKeepsItsChance() {
        let defaults = Self.defaults()
        PaywallSchedule(defaults: defaults).recordLaunch()
        let second = PaywallSchedule(defaults: defaults)
        second.recordLaunch()
        // Variants B and C sell the month on the paywall itself.
        #expect(!second.claimGift(available: false))
        #expect(second.claimGift(available: true))
    }

    private static func defaults() -> UserDefaults {
        let name = "PaywallScheduleTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
