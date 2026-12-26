package com.cleanme.core.model

/**
 * Why the paywall opened. Logged with every paywall event, so each limit can be judged by how many
 * people it brings to buy.
 */
enum class PaywallSource(val id: String) {
    /** The free daily portion just ran out. */
    DailyLimit("daily_limit"),

    /** “Remove the limit” on the “That's all for today” screen. */
    DailyDone("daily_done"),

    /** A locked period in the photo swiper. */
    Period("period"),
    VideoLimit("video_daily_limit"),
    VideoDone("video_daily_done"),

    /** The locked groups block in Similar. */
    Similar("similar"),

    /** The gold Premium pill on Home. */
    Home("home"),

    /** The end of onboarding, right after the try-out swipes. */
    Onboarding("onboarding"),

    /** Deleting in a mode that shows everything for free but deletes with Premium. */
    SimilarDelete("similar_delete"),
    JunkDelete("junk_delete"),
    VideoDelete("video_delete"),
    TournamentDelete("tournament_delete"),

    /** A batch bigger than the free compressions saved up. */
    Compress("compress"),

    /** Opened by itself over Home, on every launch after the first. */
    Launch("app_launch"),
    ;

    companion object {
        fun of(id: String?): PaywallSource = entries.firstOrNull { it.id == id } ?: Home
    }
}
