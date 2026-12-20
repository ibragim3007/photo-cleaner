import Foundation
import RevenueCat
import Testing
@testable import photo_cleaner

/// The paywall's plans, built from real RevenueCat objects the way the dashboard sets them up:
/// `default` with a week, a month and a year, and the three variants of the duration test.
struct PremiumOfferTests {
    // MARK: - Default offering

    @Test func defaultOfferingSellsWeekAndYearAndKeepsTheMonthForTheGift() throws {
        let offer = try #require(PremiumOffer(offering: Fixture.offering("default", [.weekly, .monthly, .yearly])))

        #expect(offer.offeringID == "default")
        #expect(offer.plans.map(\.productID) == [Fixture.weekly, Fixture.monthly, Fixture.yearly])
        #expect(offer.paywallPlans.map(\.productID) == [Fixture.weekly, Fixture.yearly])
        #expect(offer.giftPlan?.productID == Fixture.monthly)
        #expect(offer.giftPlan?.package?.offeringIdentifier == "default")
        #expect(offer.lead.productID == Fixture.weekly)
        #expect(offer.best.productID == Fixture.yearly, "the paywall starts on the year")
        // 1 990 ₽ a year is ≈ 38 ₽ a week against 599 ₽: −94%.
        #expect(DS.Format.reduction(offer.saving(of: offer.best)) == "−94%")
        #expect(offer.saving(of: offer.lead) == 0)
    }

    @Test func packagesComeInAnyOrderAndAreSortedByPeriod() throws {
        let offer = try #require(PremiumOffer(offering: Fixture.offering("default", [.yearly, .weekly, .monthly])))
        #expect(offer.plans.map(\.period) == [.week, .month, .year])
        #expect(offer.paywallPlans.map(\.period) == [.week, .year])
    }

    // MARK: - Subscription duration test

    @Test func variantAWeekAndYearBorrowsTheGiftMonthFromDefault() throws {
        let fallback = Fixture.offering("default", [.weekly, .monthly, .yearly])
        let offer = try #require(PremiumOffer(
            offering: Fixture.offering("ab_weekly_yearly", [.weekly, .yearly]), fallback: fallback
        ))
        #expect(offer.offeringID == "ab_weekly_yearly")
        #expect(offer.paywallPlans.map(\.productID) == [Fixture.weekly, Fixture.yearly])
        #expect(offer.best.productID == Fixture.yearly)
        #expect(offer.giftPlan?.productID == Fixture.monthly)
        #expect(offer.giftPlan?.package?.offeringIdentifier == "default")
        // The paywall's own plans stay the variant's.
        #expect(offer.paywallPlans.allSatisfy { $0.package?.offeringIdentifier == "ab_weekly_yearly" })
    }

    @Test func variantAPrefersItsOwnMonthOnceTheOfferingHasOne() throws {
        let fallback = Fixture.offering("default", [.weekly, .monthly, .yearly])
        let offer = try #require(PremiumOffer(
            offering: Fixture.offering("ab_weekly_yearly", [.weekly, .monthly, .yearly]), fallback: fallback
        ))
        #expect(offer.paywallPlans.map(\.productID) == [Fixture.weekly, Fixture.yearly])
        #expect(offer.giftPlan?.package?.offeringIdentifier == "ab_weekly_yearly")
    }

    @Test func variantBWeekAndMonthHasNoGiftSinceTheMonthIsOnThePaywall() throws {
        let fallback = Fixture.offering("default", [.weekly, .monthly, .yearly])
        let offer = try #require(PremiumOffer(
            offering: Fixture.offering("ab_weekly_monthly", [.weekly, .monthly]), fallback: fallback
        ))
        #expect(offer.paywallPlans.map(\.productID) == [Fixture.weekly, Fixture.monthly])
        #expect(offer.best.productID == Fixture.monthly)
        #expect(offer.giftPlan == nil)
        // 999 ₽ over 30.4375 days is ≈ 229.75 ₽ a week against 599 ₽.
        let expected = 1 - (999.0 * 7 / 30.4375) / 599.0
        #expect(abs(offer.saving(of: offer.best) - expected) < 0.000_1)
    }

    @Test func variantCMonthAndYearMeasuresSavingsAgainstTheMonth() throws {
        let fallback = Fixture.offering("default", [.weekly, .monthly, .yearly])
        let offer = try #require(PremiumOffer(
            offering: Fixture.offering("ab_monthly_yearly", [.monthly, .yearly]), fallback: fallback
        ))
        #expect(offer.paywallPlans.map(\.productID) == [Fixture.monthly, Fixture.yearly])
        #expect(offer.lead.productID == Fixture.monthly)
        #expect(offer.best.productID == Fixture.yearly)
        #expect(offer.giftPlan == nil)
        let expected = 1 - (1_990.0 * 7 / 365.25) / (999.0 * 7 / 30.4375)
        #expect(abs(offer.saving(of: offer.best) - expected) < 0.000_1)
        #expect(offer.paywallPlans.allSatisfy { $0.package?.offeringIdentifier == "ab_monthly_yearly" })
    }

    @Test func singlePlanFillsThePaywallAlone() throws {
        let offer = try #require(PremiumOffer(offering: Fixture.offering("solo", [.weekly])))
        #expect(offer.paywallPlans.count == 1)
        #expect(offer.lead.id == offer.best.id)
        #expect(offer.giftPlan == nil)
    }

    @Test func giftSavesAgainstTheWeek() throws {
        let offer = try #require(PremiumOffer(offering: Fixture.offering("default", [.weekly, .monthly, .yearly])))
        let gift = try #require(offer.giftPlan)
        // 999 ₽ a month is ≈ 230 ₽ a week instead of 599 ₽.
        #expect(DS.Format.reduction(gift.saving(against: offer.lead)) == "−62%")
    }

    // MARK: - Which offering

    @Test func showsTheCurrentOfferingRevenueCatAssigned() {
        let variant = Fixture.offering("ab_weekly_monthly", [.weekly, .monthly])
        let fallback = Fixture.offering("default", [.weekly, .monthly, .yearly])
        let shown = PremiumOffer.offeringToShow(current: variant, all: ["default": fallback, "ab_weekly_monthly": variant])
        #expect(shown?.identifier == "ab_weekly_monthly")
    }

    @Test func fallsBackToDefaultWithoutACurrentOffering() {
        let fallback = Fixture.offering("default", [.weekly, .monthly, .yearly])
        #expect(PremiumOffer.offeringToShow(current: nil, all: ["default": fallback])?.identifier == "default")
    }

    @Test func fallsBackToDefaultWhenTheCurrentOfferingSellsNoSubscription() {
        let empty = Fixture.offering("broken", [])
        let lifetimeOnly = Fixture.offering("lifetime", [.lifetime])
        let fallback = Fixture.offering("default", [.weekly, .yearly])
        #expect(PremiumOffer.offeringToShow(current: empty, all: ["default": fallback])?.identifier == "default")
        #expect(PremiumOffer.offeringToShow(current: lifetimeOnly, all: ["default": fallback])?.identifier == "default")
    }

    @Test func nothingToShowWithoutAnyUsableOffering() {
        #expect(PremiumOffer.offeringToShow(current: nil, all: [:]) == nil)
        #expect(PremiumOffer.offeringToShow(current: Fixture.offering("broken", []), all: [:]) == nil)
        #expect(PremiumOffer(offering: Fixture.offering("lifetime", [.lifetime])) == nil)
    }

    // MARK: - Prices and periods from StoreKit

    @Test func pricesAndNamesComeFromTheProduct() throws {
        let offer = try #require(PremiumOffer(offering: Fixture.offering("default", [.weekly, .monthly, .yearly])))
        let week = offer.plans[0], month = offer.plans[1], year = offer.plans[2]

        #expect(week.priceText == "599 ₽")
        #expect(week.period.title == "Неделя")
        #expect(normalized(week.billingText) == "599 ₽ в неделю")
        #expect(normalized(month.billingText) == "999 ₽ в месяц")
        #expect(month.period.title == "Месяц")
        #expect(normalized(year.billingText) == "1 990 ₽ в год")
        #expect(year.period.title == "Год")
        // Whole-ruble prices give whole-ruble weeks.
        #expect(normalized(year.weeklyPriceText) == "38 ₽")
        #expect(normalized(week.weeklyPriceText) == "599 ₽")
    }

    @Test func centsStayForStoresThatUseThem() throws {
        let weekly = Fixture.package(.weekly, price: 4.99, priceText: "$4.99", currency: "USD", locale: "en_US")
        let yearly = Fixture.package(.yearly, price: 29.99, priceText: "$29.99", currency: "USD", locale: "en_US")
        let weeklyPlan = try #require(PremiumPlan(package: weekly))
        let yearlyPlan = try #require(PremiumPlan(package: yearly))
        let offer = try #require(PremiumOffer(offeringID: "default", plans: [weeklyPlan, yearlyPlan]))
        #expect(offer.lead.weeklyPriceText == "$4.99")
        #expect(offer.best.weeklyPriceText == "$0.57")
    }

    @Test func longerPeriodsAreNamedWithTheirLength() {
        let quarter = PremiumPeriod(value: 3, unit: .month)
        #expect(normalized(quarter.title) == "3 месяца")
        #expect(normalized(quarter.billingSuffix) == "за 3 месяца")
        #expect(normalized(PremiumPeriod(value: 6, unit: .month).title) == "6 месяцев")
        #expect(PremiumPeriod.week < PremiumPeriod.month && PremiumPeriod.month < quarter && quarter < PremiumPeriod.year)
    }

    // MARK: - Free trial

    @Test func freeTrialIsSpelledOutOnlyForThoseWhoCanGetIt() throws {
        let package = Fixture.package(.weekly, trialDays: 3)

        let eligible = try #require(PremiumPlan(package: package, isIntroEligible: true))
        #expect(normalized(eligible.introText ?? "") == "3 дня бесплатно")
        #expect(normalized(eligible.termsText) == "3 дня бесплатно, затем 599 ₽ в неделю")

        let used = try #require(PremiumPlan(package: package, isIntroEligible: false))
        #expect(used.introText == nil)
        #expect(normalized(used.termsText) == "599 ₽ в неделю")
    }

    @Test func eligibilityIsMatchedByProduct() throws {
        let offering = Fixture.offering("default", [.weekly, .yearly], trialDays: 7)
        let offer = try #require(PremiumOffer(offering: offering, introEligibleProducts: [Fixture.yearly]))
        #expect(offer.plan(id: "$rc_weekly")?.introText == nil)
        #expect(normalized(offer.plan(id: "$rc_annual")?.introText ?? "") == "7 дней бесплатно")
    }

    private func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }
}

/// Builds App Store products, packages and offerings the way RevenueCat hands them over.
enum Fixture {
    static let weekly = "photo_cleaner_weekly_regular"
    static let monthly = "photo_cleaner_monthly_regular"
    static let yearly = "photo_cleaner_yearly_regular"

    enum Kind { case weekly, monthly, yearly, lifetime }

    static func offering(_ id: String, _ kinds: [Kind], trialDays: Int? = nil) -> Offering {
        Offering(
            identifier: id,
            serverDescription: id,
            availablePackages: kinds.map { package($0, offering: id, trialDays: trialDays) },
            webCheckoutUrl: nil
        )
    }

    static func package(
        _ kind: Kind,
        offering: String = "default",
        price: Decimal? = nil,
        priceText: String? = nil,
        currency: String = "RUB",
        locale: String = "ru_RU",
        trialDays: Int? = nil
    ) -> Package {
        let (packageID, packageType, productID, period, defaultPrice): (String, PackageType, String, SubscriptionPeriod?, Decimal) = switch kind {
        case .weekly: ("$rc_weekly", .weekly, weekly, .init(value: 1, unit: .week), 599)
        case .monthly: ("$rc_monthly", .monthly, monthly, .init(value: 1, unit: .month), 999)
        case .yearly: ("$rc_annual", .annual, yearly, .init(value: 1, unit: .year), 1_990)
        case .lifetime: ("$rc_lifetime", .lifetime, "photo_cleaner_lifetime", nil, 4_990)
        }
        let price = price ?? defaultPrice
        let trial = trialDays.map {
            TestStoreProductDiscount(
                identifier: "trial", price: 0, localizedPriceString: "0 ₽", paymentMode: .freeTrial,
                subscriptionPeriod: .init(value: $0, unit: .day), numberOfPeriods: 1, type: .introductory
            )
        }
        let product = TestStoreProduct(
            localizedTitle: productID,
            price: price,
            currencyCode: currency,
            localizedPriceString: priceText ?? rubles(price),
            productIdentifier: productID,
            productType: period == nil ? .nonConsumable : .autoRenewableSubscription,
            localizedDescription: "Clean Me Pro",
            subscriptionGroupIdentifier: period == nil ? nil : "clean_me_pro",
            subscriptionPeriod: period,
            introductoryDiscount: trial,
            locale: Locale(identifier: locale)
        )
        return Package(
            identifier: packageID,
            packageType: packageType,
            storeProduct: product.toStoreProduct(),
            offeringIdentifier: offering,
            webCheckoutUrl: nil
        )
    }

    private static func rubles(_ value: Decimal) -> String {
        value.formatted(.currency(code: "RUB").precision(.fractionLength(0)).locale(Locale(identifier: "ru_RU")))
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
    }
}
