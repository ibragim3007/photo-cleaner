import Foundation

/// When the paywall comes up on its own, and when the gift follows it.
///
/// - **Every launch** opens the paywall over Home, except the first: that one ends
///   onboarding with the paywall already.
/// - **The gift** (the month, for a few minutes) follows the first closed paywall of every
///   third launch, starting with the second: launches 2, 5, 8, 11…
@MainActor
final class PaywallSchedule {
    static let shared = PaywallSchedule()

    /// The first launch with the gift.
    static let firstGiftLaunch = 2
    /// The gift comes back every this many launches.
    static let giftEveryLaunches = 3
    /// How long the gift lasts on screen before it burns.
    static let giftLifetime: Duration = .seconds(5 * 60)

    private(set) var launches: Int

    private let defaults: UserDefaults
    /// The launch paywall of this run was already claimed.
    private var launchPaywallClaimed = false
    /// The gift of this run was already shown.
    private var giftClaimed = false

    private static let launchesKey = "paywall.launches"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetPaywallSchedule") {
            defaults.removeObject(forKey: Self.launchesKey)
        }
        #endif
        launches = defaults.integer(forKey: Self.launchesKey)
    }

    /// Counts this launch. Call once, at launch.
    func recordLaunch() {
        launches += 1
        defaults.set(launches, forKey: Self.launchesKey)
    }

    /// Whether this launch has the gift: 2, 5, 8, 11…
    var isGiftLaunch: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-giftLaunch") { return true }
        #endif
        return launches >= Self.firstGiftLaunch && (launches - Self.firstGiftLaunch) % Self.giftEveryLaunches == 0
    }

    /// Whether Home opens the paywall now: once per launch, for someone past onboarding
    /// without Premium.
    func claimLaunchPaywall(onboardingCompleted: Bool, isPremium: Bool) -> Bool {
        guard !launchPaywallClaimed else { return false }
        launchPaywallClaimed = true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-noLaunchPaywall") { return false }
        #endif
        return onboardingCompleted && !isPremium
    }

    /// A paywall was closed without buying. Returns whether the gift comes next: on a gift
    /// launch, once. `giftAvailable` says whether there's a month to give.
    func claimGift(available giftAvailable: Bool) -> Bool {
        guard giftAvailable, isGiftLaunch, !giftClaimed else { return false }
        giftClaimed = true
        return true
    }
}
