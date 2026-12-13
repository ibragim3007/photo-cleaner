import Foundation

/// What the paywall sells.
///
/// The paywall leads with the full-price week. Closing it once opens the offer:
/// a discounted week and the year.
///
/// TODO: StoreKit. Prices are placeholders until the products exist in App Store Connect —
/// then they come from `Product.displayPrice`, and `rawValue` is the product id.
enum PremiumPlan: String, CaseIterable, Identifiable {
    /// Main offer: the expensive week.
    case weekly = "premium.weekly"
    /// Second chance: the same week, cheaper.
    case weeklyOffer = "premium.weekly.offer"
    /// Second chance: the year, cheapest per week.
    case yearly = "premium.yearly"

    var id: String { rawValue }

    /// Price for one billing period, in rubles.
    var price: Decimal {
        switch self {
        case .weekly: 599
        case .weeklyOffer: 199
        case .yearly: 1_990
        }
    }

    /// Weeks in one billing period.
    var weeks: Int { self == .yearly ? 52 : 1 }

    /// «Неделя», «Год».
    var title: String { self == .yearly ? "Год" : "Неделя" }

    /// «599 ₽».
    var priceText: String { Self.rubles(price) }

    /// «38 ₽» — what one week costs on this plan.
    var weeklyPriceText: String { Self.rubles(price / Decimal(weeks)) }

    /// «599 ₽ в неделю», «1 990 ₽ в год».
    var billingText: String { "\(priceText) \(self == .yearly ? "в год" : "в неделю")" }

    /// How much cheaper a week is than on the full-price week: 0.94 for the year.
    var saving: Double {
        let full = NSDecimalNumber(decimal: PremiumPlan.weekly.price).doubleValue
        let perWeek = NSDecimalNumber(decimal: price / Decimal(weeks)).doubleValue
        guard full > 0 else { return 0 }
        return max(0, 1 - perWeek / full)
    }

    private static func rubles(_ value: Decimal) -> String {
        value.formatted(.currency(code: "RUB").precision(.fractionLength(0)).locale(DS.Format.locale))
    }
}
