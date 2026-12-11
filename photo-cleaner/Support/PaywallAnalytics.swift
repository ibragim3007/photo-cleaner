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

    static func shown(_ source: PaywallSource) {
        log("paywall_shown", ["source": source.rawValue])
    }

    /// A tap on the Home pill, with what it said — so the hooks can be compared.
    static func homeButtonTapped(_ hook: PremiumHook) {
        log("premium_button_tap", ["hook": hook.rawValue])
    }

    static func purchased(_ source: PaywallSource) {
        log("premium_purchased", ["source": source.rawValue])
    }

    private static func log(_ name: String, _ parameters: [String: Any]) {
        guard FirebaseApp.app() != nil else { return }
        Analytics.logEvent(name, parameters: parameters)
    }
}
