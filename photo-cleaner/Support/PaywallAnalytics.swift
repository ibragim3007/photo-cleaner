import Foundation

/// Why the paywall opened — logged with every paywall event, so each limit can be
/// judged by how many people it brings to buy.
enum PaywallSource: String, Identifiable {
    /// The free daily portion just ran out.
    case dailyLimit = "daily_limit"
    /// «Снять лимит» on the «На сегодня всё» screen.
    case dailyDone = "daily_done"
    /// A locked period (week, month, a calendar month) in «Свайп фото».
    case period
    /// The free daily videos in «Свайп видео» just ran out.
    case videoLimit = "video_daily_limit"
    /// «Снять лимит» on the «Свайп видео» limit screen.
    case videoDone = "video_daily_done"
    /// The locked groups block in «Похожие».
    case similar
    /// The gold Premium pill on Home.
    case home
    /// The end of onboarding, right after the try-out swipes.
    case onboarding
    /// «Удалить» in a mode that shows everything for free but deletes with Premium:
    /// «Похожие», «Мусорные фото», «Свайп видео», «Турнир фото».
    case similarDelete = "similar_delete"
    case junkDelete = "junk_delete"
    case videoDelete = "video_delete"
    case tournamentDelete = "tournament_delete"
    /// «Сжать» — compressing is Premium's.
    case compress
    /// Opened by itself over Home, on every launch after the first.
    case launch = "app_launch"

    var id: String { rawValue }
}

/// Events of the swipe limit and the paywall.
enum PaywallAnalytics {
    /// Where on the paywall the buy button was.
    enum PurchasePlace: String {
        case page
        /// The sheet with every plan.
        case otherPlans = "other_plans"
        /// The one-time gift month.
        case gift
    }

    /// Ties together the events of one presentation: only one paywall is up at a time.
    private static var presentation = UUID()

    /// A paywall came up; the events from here on are about it.
    static func begin() {
        presentation = UUID()
    }

    static func limitReached(_ quota: DailySwipeQuota) {
        let mode = switch quota.kind {
        case .photos: "photos"
        case .videos: "videos"
        case .similarGroups: "similar"
        }
        log("swipe_limit_reached", [
            "mode": mode,
            "limit": quota.limit,
            "welcome_day": quota.kind == .photos && quota.isWelcomeDay ? 1 : 0,
        ])
    }

    /// Today's gift was opened on Home or in «Свайп фото».
    static func giftCollected(_ gift: SwipeGift) {
        log("swipe_gift_collected", [
            "total": gift.total,
            "streak_day": gift.streakDay,
            "welcome": gift.isWelcome ? 1 : 0,
        ])
    }

    static func shown(_ source: PaywallSource) {
        log("paywall_shown", ["source": source.rawValue])
    }

    /// A step of the onboarding paywall came up: `found`, `result` or `plans`.
    static func step(_ name: String, source: PaywallSource) {
        log("paywall_step", ["source": source.rawValue, "step": name])
    }

    /// «Посмотреть другие предложения» on the onboarding paywall: the sheet with every plan.
    static func otherPlansShown(_ source: PaywallSource) {
        log("paywall_other_plans", ["source": source.rawValue])
    }

    /// The paywall opened without full photo access: the access gate is up instead of the plans.
    static func accessGateShown(_ source: PaywallSource, access: PhotoAuthorizationState) {
        log("paywall_access_gate_shown", ["source": source.rawValue, "access": "\(access)"])
    }

    /// Full access turned on at the gate; the plans come up next (with their own `paywall_shown`).
    static func accessGranted(_ source: PaywallSource) {
        log("paywall_access_granted", ["source": source.rawValue])
    }

    /// Closed at the gate, without giving full access.
    static func accessGateDismissed(_ source: PaywallSource, access: PhotoAuthorizationState) {
        log("paywall_access_gate_dismissed", ["source": source.rawValue, "access": "\(access)"])
    }

    /// A tap on the Home pill, with what it said — so the hooks can be compared.
    static func homeButtonTapped(_ hook: PremiumHook) {
        log("premium_button_tap", ["hook": hook.rawValue])
    }

    /// The paywall was closed and the one-time gift month came up.
    static func giftShown(_ source: PaywallSource, plan: PremiumPlan, offering: String) {
        log("paywall_gift_shown", ["source": source.rawValue, "plan": plan.productID, "offering": offering])
    }

    /// The gift box was opened: the month is on screen, its countdown running.
    static func giftOpened(_ source: PaywallSource) {
        log("paywall_gift_opened", ["source": source.rawValue])
    }

    /// The gift's countdown ran out on screen.
    static func giftExpired(_ source: PaywallSource) {
        log("paywall_gift_expired", ["source": source.rawValue])
    }

    /// The plans are on screen, loaded and ready to buy.
    static func plansShown(_ source: PaywallSource, offering: String) {
        log("paywall_plans_shown", ["source": source.rawValue, "offering": offering])
    }

    /// The buy button: the App Store sheet comes up next.
    static func purchaseTapped(_ source: PaywallSource, plan: PremiumPlan, offering: String, place: PurchasePlace) {
        logPurchase("premium_purchase_tapped", source, plan, offering, place)
    }

    /// The App Store sheet was closed without paying.
    static func purchaseCancelled(_ source: PaywallSource, plan: PremiumPlan, offering: String, place: PurchasePlace) {
        logPurchase("premium_purchase_cancelled", source, plan, offering, place)
    }

    /// `offering` is the RevenueCat offering the plan came from: `default` or an experiment variant.
    static func purchased(_ source: PaywallSource, plan: PremiumPlan, offering: String, place: PurchasePlace) {
        logPurchase("premium_purchased", source, plan, offering, place)
    }

    /// Ask to Buy or a bank confirmation: Premium turns on once it goes through.
    static func purchasePending(_ source: PaywallSource, plan: PremiumPlan, offering: String, place: PurchasePlace) {
        logPurchase("premium_purchase_pending", source, plan, offering, place)
    }

    /// The App Store refused the purchase (not a cancel).
    static func purchaseFailed(_ source: PaywallSource, plan: PremiumPlan, offering: String, place: PurchasePlace) {
        logPurchase("premium_purchase_failed", source, plan, offering, place)
    }

    /// «Восстановить покупки» brought Premium back.
    static func restored(_ source: PaywallSource) {
        log("premium_restored", ["source": source.rawValue])
    }

    /// Closed without buying; `gift` says whether it was on the gift.
    static func dismissed(_ source: PaywallSource, gift: Bool) {
        log("paywall_dismissed", ["source": source.rawValue, "gift": gift ? 1 : 0])
    }

    private static func logPurchase(
        _ name: String, _ source: PaywallSource, _ plan: PremiumPlan, _ offering: String, _ place: PurchasePlace
    ) {
        log(name, ["source": source.rawValue, "plan": plan.productID, "offering": offering, "place": place.rawValue])
    }

    private static func log(_ name: String, _ parameters: [String: any AnalyticsValue]) {
        var parameters = parameters
        // Not the limit, the gift or the Home button: those happen without a paywall.
        if parameters["source"] != nil { parameters["paywall_id"] = presentation.uuidString }
        AppAnalytics.shared.track(name, parameters)
    }
}
