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

    var id: String { rawValue }
}

/// Firebase Analytics events for the swipe limit and the paywall.
enum PaywallAnalytics {
    static func limitReached(limit: Int, isWelcomeDay: Bool) {
        log("swipe_limit_reached", ["limit": limit, "welcome_day": isWelcomeDay ? 1 : 0])
    }

    static func shown(_ source: PaywallSource) {
        log("paywall_shown", ["source": source.rawValue])
    }

    static func purchased(_ source: PaywallSource) {
        log("premium_purchased", ["source": source.rawValue])
    }

    private static func log(_ name: String, _ parameters: [String: Any]) {
        guard FirebaseApp.app() != nil else { return }
        Analytics.logEvent(name, parameters: parameters)
    }
}
