import Foundation
import RevenueCat

/// How long one billing period lasts. Read from the App Store product, never hard-coded.
struct PremiumPeriod: Hashable, Comparable {
    enum Unit: Int { case day, week, month, year }

    let value: Int
    let unit: Unit

    init(value: Int, unit: Unit) {
        self.value = max(1, value)
        self.unit = unit
    }

    init(_ period: SubscriptionPeriod) {
        let unit: Unit = switch period.unit {
        case .day: .day
        case .week: .week
        case .month: .month
        case .year: .year
        }
        self.init(value: period.value, unit: unit)
    }

    static let week = PremiumPeriod(value: 1, unit: .week)
    static let month = PremiumPeriod(value: 1, unit: .month)
    static let year = PremiumPeriod(value: 1, unit: .year)

    /// Length in days, for ordering and comparing prices: a month is a twelfth of a year.
    var days: Decimal {
        let perUnit: Decimal = switch unit {
        case .day: 1
        case .week: 7
        case .month: Decimal(string: "30.4375")!
        case .year: Decimal(string: "365.25")!
        }
        return perUnit * Decimal(value)
    }

    /// «Неделя», «Месяц», «Год», «3 месяца».
    var title: String {
        guard value > 1 else {
            return switch unit {
            case .day: String(localized: "Day", comment: "Subscription period")
            case .week: String(localized: "Week", comment: "Subscription period")
            case .month: String(localized: "Month", comment: "Subscription period")
            case .year: String(localized: "Year", comment: "Subscription period")
            }
        }
        return duration
    }

    /// «в неделю», «в месяц», «в год», «за 3 месяца».
    var billingSuffix: String {
        guard value > 1 else {
            return switch unit {
            case .day: String(localized: "per day")
            case .week: String(localized: "per week")
            case .month: String(localized: "per month")
            case .year: String(localized: "per year")
            }
        }
        return String(localized: "every \(duration)", comment: "Billing: \"$29.99 every 3 months\"")
    }

    /// «3 дня», «1 неделя», «6 месяцев».
    var duration: String {
        switch unit {
        case .day: String(localized: "\(value)\u{00A0}days")
        case .week: String(localized: "\(value)\u{00A0}weeks")
        case .month: String(localized: "\(value)\u{00A0}months")
        case .year: String(localized: "\(value)\u{00A0}years")
        }
    }

    static func < (lhs: PremiumPeriod, rhs: PremiumPeriod) -> Bool { lhs.days < rhs.days }
}

/// One subscription the paywall sells: a package of the offering RevenueCat chose for
/// this user. Name, price and period all come from the App Store product.
struct PremiumPlan: Identifiable {
    /// The package identifier in the offering, e.g. `$rc_weekly`.
    let id: String
    /// The App Store product, e.g. `photo_cleaner_weekly_regular`.
    let productID: String
    let period: PremiumPeriod
    /// Price for one billing period, in the store's currency.
    let price: Decimal
    /// «599 ₽», exactly as the App Store formats it.
    let priceText: String
    /// A free trial or intro price this user can still get, worded: «3 дня бесплатно».
    let introText: String?
    /// What gets bought. `nil` only in previews and tests.
    let package: Package?

    /// Formats other amounts (per week) in the product's currency and locale.
    private let formatter: NumberFormatter

    init(
        id: String,
        productID: String,
        period: PremiumPeriod,
        price: Decimal,
        priceText: String,
        formatter: NumberFormatter,
        introText: String? = nil,
        package: Package? = nil
    ) {
        self.id = id
        self.productID = productID
        self.period = period
        self.price = price
        self.priceText = priceText
        self.formatter = formatter
        self.introText = introText
        self.package = package
    }

    /// The plan for a subscription package; `nil` for anything that isn't a subscription.
    init?(package: Package, isIntroEligible: Bool = false) {
        let product = package.storeProduct
        guard let period = product.subscriptionPeriod else { return nil }
        self.init(
            id: package.identifier,
            productID: product.productIdentifier,
            period: PremiumPeriod(period),
            price: product.price,
            priceText: product.localizedPriceString,
            formatter: product.priceFormatter ?? Self.fallbackFormatter(currencyCode: product.currencyCode),
            introText: isIntroEligible ? product.introductoryDiscount.map { Self.introText($0) } : nil,
            package: package
        )
    }

    /// The first period costs nothing — unlike a paid intro price, which is still a price.
    var hasFreeTrial: Bool {
        introText != nil && package?.storeProduct.introductoryDiscount?.paymentMode == .freeTrial
    }

    /// What one week costs on this plan.
    var weeklyPrice: Decimal { price * 7 / period.days }

    /// «38 ₽», what one week costs on this plan.
    var weeklyPriceText: String { format(weeklyPrice) }

    /// «599 ₽ в неделю», «1 990 ₽ в год».
    var billingText: String { "\(priceText) \(period.billingSuffix)" }

    /// The line under the buy button: «3 дня бесплатно, затем 599 ₽ в неделю».
    var termsText: String {
        guard let introText else { return billingText }
        return String(localized: "\(introText), then \(billingText)")
    }

    /// How much cheaper a week is here than on `reference`: 0.94 for a year against a week.
    func saving(against reference: PremiumPlan) -> Double {
        let mine = NSDecimalNumber(decimal: weeklyPrice).doubleValue
        let theirs = NSDecimalNumber(decimal: reference.weeklyPrice).doubleValue
        guard theirs > 0 else { return 0 }
        return max(0, 1 - mine / theirs)
    }

    /// `amount` in the product's currency. Stores that price in whole units («599 ₽») get
    /// whole per-week amounts too; «$4.99» keeps its cents.
    func format(_ amount: Decimal) -> String {
        let formatter = formatter.copy() as! NumberFormatter
        if price == price.rounded(scale: 0) {
            formatter.maximumFractionDigits = 0
            formatter.minimumFractionDigits = 0
        }
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? priceText
    }

    private static func fallbackFormatter(currencyCode: String?) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = DS.Format.locale
        if let currencyCode { formatter.currencyCode = currencyCode }
        return formatter
    }

    /// «3 дня бесплатно», «99 ₽ за 1 месяц», «99 ₽ в неделю · 4 недели».
    static func introText(_ discount: StoreProductDiscount) -> String {
        let period = PremiumPeriod(discount.subscriptionPeriod)
        let total = PremiumPeriod(value: period.value * max(1, discount.numberOfPeriods), unit: period.unit)
        switch discount.paymentMode {
        case .freeTrial:
            return String(localized: "\(total.duration) free")
        case .payUpFront:
            return String(localized: "\(discount.localizedPriceString) for \(total.duration)")
        case .payAsYouGo:
            return "\(discount.localizedPriceString) \(period.billingSuffix) · \(total.duration)"
        }
    }
}

extension PremiumPlan: Equatable {
    static func == (lhs: PremiumPlan, rhs: PremiumPlan) -> Bool {
        lhs.id == rhs.id && lhs.productID == rhs.productID && lhs.price == rhs.price
            && lhs.priceText == rhs.priceText && lhs.introText == rhs.introText
    }
}

/// The plans of one offering, as the paywall lays them out.
///
/// The paywall offers two plans side by side: the shortest and the longest. A month that
/// isn't among them is kept for the gift: a one-time offer after the paywall closes.
///
/// Which plans there are is up to RevenueCat. `default` has a week, a month and a year:
/// week + year on the paywall, the month as the gift. The duration experiment swaps in two
/// plans per variant; a variant without a month borrows the gift month from `default`.
struct PremiumOffer {
    /// The RevenueCat offering, e.g. `default` or `ab_weekly_yearly`.
    let offeringID: String
    /// Every subscription of the offering, shortest first. Never empty.
    let plans: [PremiumPlan]
    /// The paywall's plans, shortest first: one or two.
    let paywallPlans: [PremiumPlan]
    /// The month offered once after the paywall closes; `nil` when the paywall already sells it.
    let giftPlan: PremiumPlan?
    /// What the impression is reported against. `nil` in previews and tests.
    let offering: Offering?

    /// - Parameter giftFallback: plans of another offering to take the gift month from
    ///   when this one has none to spare.
    init?(offeringID: String, plans: [PremiumPlan], giftFallback: [PremiumPlan] = [], offering: Offering? = nil) {
        let plans = plans.sorted { $0.period < $1.period }
        guard let first = plans.first, let last = plans.last else { return nil }
        self.offeringID = offeringID
        self.plans = plans
        self.offering = offering
        paywallPlans = plans.count <= 2 ? plans : [first, last]
        let shown = Set(paywallPlans.map(\.productID))
        giftPlan = (plans + giftFallback).first { $0.period == .month && !shown.contains($0.productID) }
    }

    /// The subscriptions of `offering`; `nil` when there are none.
    init?(offering: Offering, fallback: Offering? = nil, introEligibleProducts: Set<String> = []) {
        func plans(_ offering: Offering?) -> [PremiumPlan] {
            (offering?.availablePackages ?? []).compactMap {
                PremiumPlan(package: $0, isIntroEligible: introEligibleProducts.contains($0.storeProduct.productIdentifier))
            }
        }
        self.init(
            offeringID: offering.identifier,
            plans: plans(offering),
            giftFallback: fallback?.identifier == offering.identifier ? [] : plans(fallback),
            offering: offering
        )
    }

    /// The paywall's shorter plan: what the savings are measured against.
    var lead: PremiumPlan { paywallPlans[0] }

    /// The plan the paywall starts on: the cheapest week, the longer plan on a tie.
    var best: PremiumPlan {
        paywallPlans.reduce(lead) { best, plan in plan.weeklyPrice <= best.weeklyPrice ? plan : best }
    }

    /// How much a week of `plan` saves against the paywall's shorter plan.
    func saving(of plan: PremiumPlan) -> Double { plan.saving(against: lead) }

    func plan(id: String) -> PremiumPlan? { (plans + [giftPlan].compactMap { $0 }).first { $0.id == id } }

    /// The offering to show: the one RevenueCat made current for this user (the experiment
    /// variant, while one runs), else `default`. One with no subscription packages is skipped.
    static func offeringToShow(current: Offering?, all: [String: Offering]) -> Offering? {
        func sells(_ offering: Offering?) -> Offering? {
            guard let offering, offering.availablePackages.contains(where: { $0.storeProduct.subscriptionPeriod != nil })
            else { return nil }
            return offering
        }
        return sells(current) ?? sells(all[PremiumConfig.fallbackOfferingID])
    }
}

private extension Decimal {
    func rounded(scale: Int) -> Decimal {
        var source = self
        var result = Decimal()
        NSDecimalRound(&result, &source, scale, .plain)
        return result
    }
}

// MARK: - Previews

extension PremiumOffer {
    /// The default offering at App Store Russia prices, for previews.
    static let demo = PremiumOffer(offeringID: "default", plans: [
        .demo("$rc_weekly", .week, 599, "599 ₽"),
        .demo("$rc_monthly", .month, 999, "999 ₽"),
        .demo("$rc_annual", .year, 1_990, "1 990 ₽"),
    ])!
}

extension PremiumPlan {
    static func demo(_ id: String, _ period: PremiumPeriod, _ price: Decimal, _ priceText: String, introText: String? = nil) -> PremiumPlan {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = DS.Format.locale
        formatter.currencyCode = "RUB"
        return PremiumPlan(
            id: id, productID: id, period: period, price: price, priceText: priceText,
            formatter: formatter, introText: introText
        )
    }
}
