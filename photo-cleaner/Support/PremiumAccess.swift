import Foundation
import Observation

/// Whether the user has Premium.
///
/// Premium lifts the daily swipe limit (the portion becomes a goal) and opens
/// the dated periods in «Свайп фото».
///
/// TODO: StoreKit. Until products exist in App Store Connect, `purchase()` and
/// `restore()` only switch the flag in Debug builds; Release builds stay free.
@MainActor
@Observable
final class PremiumAccess {
    static let shared = PremiumAccess()

    private(set) var isPremium: Bool

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "premium.isActive"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var stored = defaults.bool(forKey: Self.key)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-premium") { stored = true }
        if arguments.contains("-free") { stored = false }
        #elseif FORCE_PREMIUM
        // Tester builds (archived with `FORCE_PREMIUM`) always run as Pro.
        stored = true
        #else
        stored = false
        #endif
        isPremium = stored
    }

    /// Whether purchases actually work in this build.
    var canPurchase: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    /// Buys Premium on `plan`. Returns whether it is active afterwards.
    @discardableResult
    func purchase(_ plan: PremiumPlan) async -> Bool {
        #if DEBUG
        try? await Task.sleep(for: .milliseconds(600))
        set(true)
        #endif
        return isPremium
    }

    /// Restores an earlier purchase. Returns whether Premium is active afterwards.
    @discardableResult
    func restore() async -> Bool {
        try? await Task.sleep(for: .milliseconds(400))
        return isPremium
    }

    #if DEBUG
    /// Debug switch for trying both modes.
    func setForTesting(_ isOn: Bool) { set(isOn) }
    #endif

    private func set(_ isOn: Bool) {
        isPremium = isOn
        defaults.set(isOn, forKey: Self.key)
    }
}
