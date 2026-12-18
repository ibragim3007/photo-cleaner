import Foundation
import FirebaseCore
import FirebaseAnalytics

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
    /// «Похожие», «Мусорные фото», «Свайп видео».
    case similarDelete = "similar_delete"
    case junkDelete = "junk_delete"
    case videoDelete = "video_delete"
    /// «Сжать» — compressing is Premium's.
    case compress

    var id: String { rawValue }
}

/// Firebase Analytics events for the swipe limit and the paywall.
enum PaywallAnalytics {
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

    /// A tap on the Home pill, with what it said — so the hooks can be compared.
    static func homeButtonTapped(_ hook: PremiumHook) {
        log("premium_button_tap", ["hook": hook.rawValue])
    }

    /// The main offer was closed and the discounted plans came up.
    static func offerShown(_ source: PaywallSource) {
        log("paywall_offer_shown", ["source": source.rawValue])
    }

    static func purchased(_ source: PaywallSource, plan: PremiumPlan) {
        log("premium_purchased", ["source": source.rawValue, "plan": plan.rawValue])
    }

    /// Closed without buying; `offer` says whether it was on the discounted plans.
    static func dismissed(_ source: PaywallSource, offer: Bool) {
        log("paywall_dismissed", ["source": source.rawValue, "offer": offer ? 1 : 0])
    }

    private static func log(_ name: String, _ parameters: [String: Any]) {
        guard FirebaseApp.app() != nil else { return }
        Analytics.logEvent(name, parameters: parameters)
    }
}
