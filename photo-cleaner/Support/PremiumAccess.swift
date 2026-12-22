import Foundation
import Observation
import RevenueCat

/// The RevenueCat setup of the Clean Me project.
nonisolated enum PremiumConfig {
    /// Public iOS SDK key of Clean Me in RevenueCat. Public by design: it ships inside the app
    /// and can only read offerings and make purchases. Never put a secret key here.
    static let apiKey = "appl_LyWCDfncTyNOZPgWWAKPCCxZnxu"
    /// The entitlement every Premium product unlocks.
    static let entitlementID = "clean_me_pro"
    /// Shown when RevenueCat has no current offering for the user.
    static let fallbackOfferingID = "default"
    /// How our own paywall is named in RevenueCat's impression events.
    static let paywallID = "cleanme_paywall"
    /// The customer attribute with our analytics install. The server reads it from RevenueCat's
    /// webhooks (`analytics/server/src/revenuecat.ts`).
    static let installAttribute = "analytics_install_id"
}

/// How a purchase ended.
enum PurchaseOutcome: Equatable {
    case unlocked
    /// The user closed the App Store sheet: nothing to say.
    case cancelled
    /// Ask to Buy or a bank confirmation: Premium turns on by itself once it goes through.
    case pending
    case failed(String)
}

/// How «Восстановить покупки» ended.
enum RestoreOutcome: Equatable {
    case unlocked
    case nothingFound
    case failed(String)
}

/// The paywall's plans as they load.
enum PremiumOfferState {
    case idle
    case loading
    case loaded(PremiumOffer)
    case failed(String)

    var offer: PremiumOffer? {
        if case .loaded(let offer) = self { offer } else { nil }
    }
}

/// Whether the user has Premium, and the one way to buy it.
///
/// Premium is the active `clean_me_pro` entitlement in RevenueCat. Every change (a purchase,
/// a renewal, an expiry, a refund, a restore, a purchase made on another device) arrives
/// through `customerInfoStream`, and `isPremium` follows it. The last known value is kept
/// so the app starts in the right mode before RevenueCat answers.
///
/// Premium lifts the daily swipe limit (the portion becomes a goal), opens the dated
/// periods in «Свайп фото», and deleting and compressing in the other modes.
@MainActor
@Observable
final class PremiumAccess {
    static let shared = PremiumAccess()

    private(set) var isPremium: Bool
    private(set) var offerState = PremiumOfferState.idle

    /// Whether RevenueCat is running. It isn't in previews and unit tests.
    private(set) var isConfigured = false

    @ObservationIgnored private let defaults: UserDefaults
    /// The entitlement as RevenueCat last reported it.
    @ObservationIgnored private var isEntitled: Bool
    /// Wins over the entitlement: `-premium` / `-free` in Debug, tester builds.
    @ObservationIgnored private var forced: Bool?
    @ObservationIgnored private var updates: Task<Void, Never>?
    private static let key = "premium.isActive"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isEntitled = defaults.bool(forKey: Self.key)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-premium") { forced = true }
        if arguments.contains("-free") { forced = false }
        #elseif FORCE_PREMIUM
        // Tester builds (archived with `FORCE_PREMIUM`) always run as Pro.
        forced = true
        #endif
        isPremium = forced ?? isEntitled
    }

    /// Whether buying can work in this build.
    var canPurchase: Bool { isConfigured }

    /// Starts RevenueCat and follows the entitlement. Call once, at launch.
    func start() {
        guard !isConfigured, !ProcessInfo.isPreviewOrTest else { return }
        #if DEBUG
        Purchases.logLevel = .debug
        #endif
        Purchases.configure(withAPIKey: PremiumConfig.apiKey)
        isConfigured = true
        linkAnalytics()

        let stream = Purchases.shared.customerInfoStream
        updates = Task { [weak self] in
            for await info in stream {
                self?.apply(info)
            }
        }
        // Warms the paywall up: it opens with prices, and the experiment enrolls the user
        // on this app open, as RevenueCat expects.
        Task { await loadOffer() }
    }

    // MARK: - Analytics

    /// RevenueCat's anonymous ID of this customer.
    var revenueCatID: String? { isConfigured ? Purchases.shared.appUserID : nil }

    /// Tells RevenueCat which install in our analytics this customer is. Its own ID stays as it
    /// is, so purchases and restoring aren't affected. Goes out with a purchase at the latest.
    /// Call again once the install changes.
    func linkAnalytics() {
        guard isConfigured, let installID = AppAnalytics.shared.linkID else { return }
        Purchases.shared.attribution.setAttributes([PremiumConfig.installAttribute: installID])
    }

    // MARK: - Entitlement

    /// Takes the entitlement from fresh customer info.
    func apply(_ info: CustomerInfo) {
        setEntitled(Self.hasPremium(info))
    }

    nonisolated static func hasPremium(_ info: CustomerInfo) -> Bool {
        info.entitlements[PremiumConfig.entitlementID]?.isActive == true
    }

    private func setEntitled(_ isOn: Bool) {
        isEntitled = isOn
        defaults.set(isOn, forKey: Self.key)
        let value = forced ?? isOn
        if value != isPremium { isPremium = value }
    }

    #if DEBUG
    /// Debug switch for trying both modes; the next launch goes back to the real entitlement.
    func setForTesting(_ isOn: Bool) {
        forced = isOn
        isPremium = isOn
    }
    #endif

    // MARK: - Offer

    /// Loads the plans of the offering RevenueCat chose for this user. The last good offer
    /// stays up if a refresh fails.
    @discardableResult
    func loadOffer() async -> PremiumOffer? {
        guard isConfigured else {
            offerState = .failed(String(localized: "Purchases aren't available in this build"))
            return nil
        }
        if offerState.offer == nil { offerState = .loading }
        do {
            let offerings = try await Purchases.shared.offerings()
            guard let offering = PremiumOffer.offeringToShow(current: offerings.current, all: offerings.all) else {
                return failOffer(String(localized: "Plans aren't available yet. Try again later"))
            }
            // A variant without a month borrows the gift month from `default`.
            let fallback = offerings.all[PremiumConfig.fallbackOfferingID]
            let eligible = await introEligibleProducts(in: offering.availablePackages + (fallback?.availablePackages ?? []))
            guard let offer = PremiumOffer(offering: offering, fallback: fallback, introEligibleProducts: eligible) else {
                return failOffer(String(localized: "Plans aren't available yet. Try again later"))
            }
            offerState = .loaded(offer)
            return offer
        } catch {
            return failOffer(Self.message(for: error))
        }
    }

    private func failOffer(_ message: String) -> PremiumOffer? {
        if let offer = offerState.offer { return offer }
        offerState = .failed(message)
        return nil
    }

    /// Products whose free trial or intro price this user can still get.
    private func introEligibleProducts(in packages: [Package]) async -> Set<String> {
        let packages = packages.filter { $0.storeProduct.introductoryDiscount != nil }
        guard !packages.isEmpty else { return [] }
        let eligibility = await Purchases.shared.checkTrialOrIntroDiscountEligibility(packages: packages)
        return Set(eligibility.compactMap { package, eligibility in
            eligibility.status == .eligible ? package.storeProduct.productIdentifier : nil
        })
    }

    /// Reports that the paywall with `offer` is on screen. Call once per presentation:
    /// RevenueCat counts each call as a view, and experiments compare conversions by them.
    func trackImpression(of offer: PremiumOffer) {
        guard isConfigured, let offering = offer.offering else { return }
        Purchases.shared.trackCustomPaywallImpression(
            CustomPaywallImpressionParams(paywallId: PremiumConfig.paywallID, offering: offering)
        )
    }

    // MARK: - Buying

    /// Buys `plan` through the App Store.
    func purchase(_ plan: PremiumPlan) async -> PurchaseOutcome {
        guard isConfigured, let package = plan.package else {
            return .failed(String(localized: "Purchases aren't available in this build"))
        }
        do {
            let result = try await Purchases.shared.purchase(package: package)
            apply(result.customerInfo)
            if result.userCancelled { return .cancelled }
            return Self.hasPremium(result.customerInfo)
                ? .unlocked
                : .failed(String(localized: "Payment went through, but Premium isn't active yet. Tap Restore Purchases"))
        } catch {
            return Self.outcome(for: error)
        }
    }

    /// Restores earlier purchases on this Apple ID.
    func restore() async -> RestoreOutcome {
        guard isConfigured else { return .failed(String(localized: "Purchases aren't available in this build")) }
        do {
            let info = try await Purchases.shared.restorePurchases()
            apply(info)
            return Self.hasPremium(info) ? .unlocked : .nothingFound
        } catch {
            return .failed(Self.message(for: error))
        }
    }

    // MARK: - Errors

    nonisolated static func outcome(for error: Error) -> PurchaseOutcome {
        switch errorCode(error) {
        case .purchaseCancelledError: .cancelled
        case .paymentPendingError: .pending
        default: .failed(message(for: error))
        }
    }

    nonisolated static func errorCode(_ error: Error) -> ErrorCode? {
        if let code = error as? ErrorCode { return code }
        let error = error as NSError
        guard error.domain == ErrorCode.errorDomain else { return nil }
        return ErrorCode(rawValue: error.code)
    }

    /// What to tell the user, in a line under the button.
    nonisolated static func message(for error: Error) -> String {
        switch errorCode(error) {
        case .networkError, .offlineConnectionError, .productRequestTimedOut:
            String(localized: "Can't connect to the App Store. Check your internet connection and try again")
        case .purchaseNotAllowedError:
            String(localized: "Purchases are blocked on this iPhone. Check your Screen Time restrictions")
        case .productNotAvailableForPurchaseError, .configurationError, .ineligibleError:
            String(localized: "This plan isn't available right now. Try again later")
        case .storeProblemError:
            String(localized: "The App Store didn't respond. Try again")
        case .operationAlreadyInProgressForProductError:
            String(localized: "Your purchase is already being processed. Please wait a moment")
        case .receiptAlreadyInUseError, .receiptInUseByOtherSubscriberError:
            String(localized: "This purchase is linked to a different account")
        default:
            String(localized: "Couldn't reach the App Store. Try again")
        }
    }
}
