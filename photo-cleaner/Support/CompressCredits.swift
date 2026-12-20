import Foundation
import Observation

/// Free compressions: one more arrives every day, up to seven saved. One compression is
/// one photo or video replaced by its lighter copy — a batch bigger than what's saved
/// (and any batch past it) is Premium's.
///
/// Gifts (`CompressGift`) add on top and may go past the cap; daily ones stop at it.
///
/// Spent only for files that really got lighter: skipped, failed and cancelled ones are free.
/// Stored in UserDefaults; call `refresh()` when a compress screen appears.
@MainActor
@Observable
final class CompressCredits {
    static let shared = CompressCredits()

    /// Added each day.
    static let perDay = 1
    /// Most that can be saved up.
    static let cap = 7

    /// Free compressions saved up.
    private(set) var balance: Int
    /// The last day a compression was added.
    private var lastAccrual: Date

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let premium: PremiumAccess
    @ObservationIgnored private let calendar = Calendar.current
    private static let balanceKey = "compressCredits.balance"
    private static let accrualKey = "compressCredits.lastAccrual"

    init(defaults: UserDefaults = .standard, premium: PremiumAccess = .shared) {
        self.defaults = defaults
        self.premium = premium
        let today = Calendar.current.startOfDay(for: .now)
        if let stored = defaults.object(forKey: Self.accrualKey) as? Date {
            lastAccrual = stored
            // A gift may have taken it past the cap.
            balance = max(0, defaults.integer(forKey: Self.balanceKey))
        } else {
            // The first day already has one.
            lastAccrual = today
            balance = Self.perDay
        }
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-compressCredits"), index + 1 < arguments.count,
           let value = Int(arguments[index + 1]) {
            balance = min(Self.cap, max(0, value))
            lastAccrual = today
        }
        #endif
        refresh()
    }

    var isPremium: Bool { premium.isPremium }

    /// Whether `count` files can be compressed right now.
    func allows(_ count: Int) -> Bool {
        isPremium || count <= balance
    }

    /// The jar is full — another day adds nothing until some are spent.
    var isFull: Bool { balance >= Self.cap }

    /// When the next free compression arrives.
    var nextAt: Date {
        let today = calendar.startOfDay(for: .now)
        return calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
    }

    /// Adds a compression for every day since the last one, up to the cap.
    func refresh() {
        let today = calendar.startOfDay(for: .now)
        let days = calendar.dateComponents([.day], from: lastAccrual, to: today).day ?? 0
        guard days > 0 else {
            save()
            return
        }
        // Daily ones stop at the cap, but never take away what a gift put over it.
        balance = max(balance, min(Self.cap, balance + days * Self.perDay))
        lastAccrual = today
        save()
    }

    /// A gift's compressions: on top of the balance, past the cap if need be.
    func addGift(_ count: Int) {
        guard count > 0 else { return }
        refresh()
        balance += count
        save()
    }

    /// `count` files were compressed. Premium spends nothing.
    func spend(_ count: Int) {
        guard !isPremium, count > 0 else { return }
        refresh()
        balance = max(0, balance - count)
        save()
    }

    private func save() {
        defaults.set(balance, forKey: Self.balanceKey)
        defaults.set(lastAccrual, forKey: Self.accrualKey)
    }
}
