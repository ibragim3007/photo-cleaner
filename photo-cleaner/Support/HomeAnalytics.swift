import Foundation

/// Events of Home and what people go on to from there.
enum HomeAnalytics {
    enum ModeOrigin: String { case tile, recommendation, gift, notification, emptyMode = "empty_mode" }
    enum Button: String { case settings, vault }
    enum GiftPlace: String { case home, swipe }
    enum Media: String { case photos, videos }

    /// Home came up; `gift` is the one waiting to be opened.
    static func shown(gift: SwipeGift?) {
        let kind = gift.map { $0.isWelcome ? "welcome" : "daily" } ?? "none"
        log("home_shown", ["gift": kind])
    }

    /// The opened gift was closed: with «Начать свайпать» or the cross.
    static func giftClosed(startsSwiping: Bool, place: GiftPlace) {
        log("gift_closed", ["result": startsSwiping ? "start" : "closed", "place": place.rawValue])
    }

    static func modeOpened(_ mode: AppMode, from origin: ModeOrigin) {
        log("mode_opened", ["mode": mode.rawValue, "from": origin.rawValue])
    }

    static func tapped(_ button: Button) {
        log("home_action", ["action": button.rawValue])
    }

    /// The first swipe after opening the mode — on one's own, not in the onboarding try-out.
    static func swipingStarted(_ media: Media) {
        log("swipe_started", ["mode": media.rawValue])
    }

    /// Every swipe on one's own. Taking it back with «Вернуть» doesn't uncount it.
    static func swiped(_ media: Media, _ direction: SwipeDirection) {
        AppAnalytics.shared.countSwipe(of: media.rawValue, toDelete: direction == .left)
    }

    /// A match of the photo tournament: `cup` is its size, `nil` for a series of similar shots.
    static func tournament(finished: Bool, cup: Int?) {
        var parameters: [String: any AnalyticsValue] = ["kind": cup == nil ? "series" : "cup"]
        parameters["size"] = cup
        log(finished ? "tournament_finished" : "tournament_started", parameters)
    }

    private static func log(_ name: String, _ parameters: [String: any AnalyticsValue] = [:]) {
        AppAnalytics.shared.track(name, parameters)
    }
}
