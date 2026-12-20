import Foundation
import Observation

/// The prize at the end of the swipe bar: swiping through today's free portion earns
/// `size` compressions, opened on the «Удалено» screen after the next cleanup (or on the
/// «На сегодня всё» screen when nothing is left to delete).
///
/// One a day. Earned and not opened by midnight, it's gone. Premium compresses without
/// limits, so it never gets one. Stored in UserDefaults.
@MainActor
@Observable
final class CompressGift {
    static let shared = CompressGift()

    /// Compressions in the gift.
    static let size = 3

    /// The day the gift was earned / opened.
    private var earnedDay: Date?
    private var openedDay: Date?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let premium: PremiumAccess
    @ObservationIgnored private let credits: CompressCredits
    @ObservationIgnored private let calendar = Calendar.current
    private static let earnedKey = "compressGift.earnedDay"
    private static let openedKey = "compressGift.openedDay"

    init(
        defaults: UserDefaults = .standard,
        premium: PremiumAccess = .shared,
        credits: CompressCredits = .shared
    ) {
        self.defaults = defaults
        self.premium = premium
        self.credits = credits
        earnedDay = defaults.object(forKey: Self.earnedKey) as? Date
        openedDay = defaults.object(forKey: Self.openedKey) as? Date
        #if DEBUG
        // `-compressGiftReady` — today's gift is earned and waiting.
        if ProcessInfo.processInfo.arguments.contains("-compressGiftReady") {
            earnedDay = today
            openedDay = nil
        }
        #endif
    }

    private var today: Date { calendar.startOfDay(for: .now) }

    /// Shown on the bar at all: free users only.
    var isOffered: Bool { !premium.isPremium }

    /// Earned today and still closed.
    var isReady: Bool { isOffered && earnedDay == today && openedDay != today }

    /// Already opened today.
    var isOpenedToday: Bool { openedDay == today }

    /// Today's portion is swiped through. Safe to call again.
    func earn() {
        guard isOffered, earnedDay != today else { return }
        earnedDay = today
        save()
    }

    /// Opens the gift: the compressions go onto the balance. `nil` if there's nothing to open.
    @discardableResult
    func open() -> Int? {
        guard isReady else { return nil }
        openedDay = today
        credits.addGift(Self.size)
        save()
        return Self.size
    }

    private func save() {
        defaults.set(earnedDay, forKey: Self.earnedKey)
        defaults.set(openedDay, forKey: Self.openedKey)
    }
}
