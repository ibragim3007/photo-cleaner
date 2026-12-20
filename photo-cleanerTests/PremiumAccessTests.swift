import Foundation
import RevenueCat
import Testing
@testable import photo_cleaner

/// Premium follows the `clean_me_pro` entitlement, and purchase errors read right.
struct PremiumAccessTests {
    // MARK: - Entitlement

    @Test func onlyTheActiveCleanMeProEntitlementGivesPremium() {
        #expect(PremiumAccess.hasPremium(Self.info(["clean_me_pro": true])))
        #expect(!PremiumAccess.hasPremium(Self.info(["clean_me_pro": false])))
        #expect(!PremiumAccess.hasPremium(Self.info(["something_else": true])))
        #expect(!PremiumAccess.hasPremium(Self.info([:])))
    }

    @Test func premiumFollowsEveryCustomerInfoUpdateAndIsRemembered() {
        let defaults = Self.defaults()
        let premium = PremiumAccess(defaults: defaults)
        #expect(!premium.isPremium)

        premium.apply(Self.info(["clean_me_pro": true]))  // bought, renewed, restored
        #expect(premium.isPremium)
        #expect(PremiumAccess(defaults: defaults).isPremium, "the next launch starts as Pro")

        premium.apply(Self.info(["clean_me_pro": false]))  // expired, refunded
        #expect(!premium.isPremium)
        #expect(!PremiumAccess(defaults: defaults).isPremium)
    }

    @Test func storeQuotasReadTheSameEntitlement() {
        let premium = PremiumAccess(defaults: Self.defaults())
        let credits = CompressCredits(defaults: Self.defaults(), premium: premium)
        #expect(!credits.isPremium)
        premium.apply(Self.info(["clean_me_pro": true]))
        #expect(credits.isPremium)
    }

    // MARK: - Without RevenueCat

    @Test func nothingIsBoughtWhenTheSDKIsNotRunning() async {
        // Unit tests never configure RevenueCat, the same as previews.
        let premium = PremiumAccess(defaults: Self.defaults())
        #expect(!premium.canPurchase)
        #expect(await premium.loadOffer() == nil)
        guard case .failed = premium.offerState else {
            Issue.record("expected a failed offer, got \(premium.offerState)")
            return
        }
        #expect(await premium.purchase(.demo("$rc_weekly", .week, 599, "599 ₽")) == .failed("Покупки недоступны в этой сборке"))
        #expect(await premium.restore() == .failed("Покупки недоступны в этой сборке"))
        premium.trackImpression(of: .demo)  // no-op, no crash
        #expect(!premium.isPremium)
    }

    // MARK: - Purchase errors

    @Test func cancellingIsNotAnError() {
        #expect(PremiumAccess.outcome(for: ErrorCode.purchaseCancelledError) == .cancelled)
        #expect(PremiumAccess.outcome(for: Self.nsError(.purchaseCancelledError)) == .cancelled)
    }

    @Test func askToBuyIsPending() {
        #expect(PremiumAccess.outcome(for: ErrorCode.paymentPendingError) == .pending)
        #expect(PremiumAccess.outcome(for: Self.nsError(.paymentPendingError)) == .pending)
    }

    @Test func failuresSayWhatToDo() {
        #expect(PremiumAccess.outcome(for: Self.nsError(.networkError))
            == .failed("Нет связи с App Store. Проверьте интернет и попробуйте ещё раз"))
        #expect(PremiumAccess.outcome(for: Self.nsError(.offlineConnectionError))
            == .failed("Нет связи с App Store. Проверьте интернет и попробуйте ещё раз"))
        #expect(PremiumAccess.outcome(for: Self.nsError(.purchaseNotAllowedError))
            == .failed("Покупки на этом iPhone запрещены. Проверьте ограничения в «Экранном времени»"))
        #expect(PremiumAccess.outcome(for: Self.nsError(.productNotAvailableForPurchaseError))
            == .failed("Этот тариф сейчас недоступен. Попробуйте позже"))
        #expect(PremiumAccess.outcome(for: URLError(.notConnectedToInternet))
            == .failed("Не удалось связаться с App Store. Попробуйте ещё раз"))
    }

    // MARK: - Helpers

    private static func nsError(_ code: ErrorCode) -> NSError {
        NSError(domain: ErrorCode.errorDomain, code: code.rawValue)
    }

    private static func defaults() -> UserDefaults {
        let name = "PremiumAccessTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// Customer info as RevenueCat would report it, with these entitlements on or off.
    private static func info(_ entitlements: [String: Bool]) -> CustomerInfo {
        let infos = entitlements.mapValues { isActive in
            EntitlementInfo(
                identifier: "",
                isActive: isActive,
                willRenew: isActive,
                periodType: .normal,
                expirationDate: isActive ? .now.addingTimeInterval(86_400) : .now.addingTimeInterval(-86_400),
                store: .appStore,
                productIdentifier: Fixture.weekly,
                isSandbox: true,
                ownershipType: .purchased
            )
        }
        return CustomerInfo(
            entitlements: EntitlementInfos(entitlements: infos),
            requestDate: .now,
            firstSeen: .now,
            originalAppUserId: "$RCAnonymousID:test"
        )
    }
}
