package com.cleanme.core.analytics

import com.cleanme.core.model.AppMode
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PhotoAccess
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.model.SwipeGift
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton

/** Events of Home and what people go on to from there. */
class HomeEvents @Inject constructor(private val tracker: Tracker) {
    enum class Origin(val id: String) {
        Tile("tile"), Recommendation("recommendation"), Gift("gift"), Notification("notification"), EmptyMode("empty_mode")
    }

    enum class Button(val id: String) { Settings("settings"), Vault("vault") }
    enum class GiftPlace(val id: String) { Home("home"), Swipe("swipe") }
    enum class Media(val id: String) { Photos("photos"), Videos("videos") }

    fun shown(gift: SwipeGift?) = tracker.track(
        "home_shown", mapOf("gift" to if (gift == null) "none" else if (gift.isWelcome) "welcome" else "daily"),
    )

    fun giftClosed(startsSwiping: Boolean, place: GiftPlace) =
        tracker.track("gift_closed", mapOf("result" to if (startsSwiping) "start" else "closed", "place" to place.id))

    fun modeOpened(mode: AppMode, from: Origin) = tracker.track("mode_opened", mapOf("mode" to mode.id, "from" to from.id))

    fun tapped(button: Button) = tracker.track("home_action", mapOf("action" to button.id))

    /** The first swipe after opening the mode, not in the onboarding try-out. */
    fun swipingStarted(media: Media) = tracker.track("swipe_started", mapOf("mode" to media.id))

    /** Every swipe on one's own. Taking it back doesn't uncount it. */
    fun swiped(media: Media, direction: SwipeDirection) =
        tracker.countSwipe(media.id, toDelete = direction == SwipeDirection.Left)

    /** [cup] is its size, `null` for a series of similar shots. */
    fun tournament(finished: Boolean, cup: Int?) = tracker.track(
        if (finished) "tournament_finished" else "tournament_started",
        buildMap {
            put("kind", if (cup == null) "series" else "cup")
            if (cup != null) put("size", cup)
        },
    )
}

/** Events of the first-launch flow, one per step and per answer. */
class OnboardingEvents @Inject constructor(private val tracker: Tracker) {
    enum class NotificationsAnswer(val id: String) { Allowed("allowed"), Denied("denied"), Skipped("skipped") }

    /** Where photo access was answered. */
    enum class AccessOrigin(val id: String) { Prompt("prompt"), Settings("settings"), Earlier("earlier") }

    fun shown(step: String) = tracker.track("onboarding_step", mapOf("step" to step))
    fun demoDone(mode: AppMode) = tracker.track("onboarding_demo_done", mapOf("demo" to mode.id))

    fun photoAccessAnswered(access: PhotoAccess, origin: AccessOrigin) = tracker.track(
        "photo_access_answer",
        mapOf(
            "status" to when (access) {
                PhotoAccess.Full -> "full"
                PhotoAccess.Limited -> "limited"
                else -> "denied"
            },
            "via" to origin.id,
        ),
    )

    /** A card of the try-out; [number] counts from 1. */
    fun tourSwiped(number: Int, direction: SwipeDirection) =
        tracker.track("tour_swipe", mapOf("number" to number, "direction" to direction.id))

    fun tourCompleted(swiped: Int) {
        if (swiped > 0) tracker.track("tour_completed", mapOf("swiped" to swiped))
    }

    /** Premium was already on, so the flow went around the paywall. */
    fun paywallSkipped() = tracker.track("onboarding_paywall_skipped")
    fun notificationsAnswered(answer: NotificationsAnswer) =
        tracker.track("notifications_answer", mapOf("answer" to answer.id))

    fun finished() = tracker.track("onboarding_finished")
}

/** Events of the swipe limit and the paywall. */
@Singleton
class PaywallEvents @Inject constructor(private val tracker: Tracker) {
    /** Where on the paywall the buy button was. */
    enum class Place(val id: String) { Page("page"), OtherPlans("other_plans"), Gift("gift") }

    enum class Purchase(val event: String) {
        Tapped("premium_purchase_tapped"),
        Cancelled("premium_purchase_cancelled"),
        Done("premium_purchased"),

        /** A pending payment: Premium turns on once it goes through. */
        Pending("premium_purchase_pending"),
        Failed("premium_purchase_failed"),
    }

    /** Ties together the events of one presentation: only one paywall is up at a time. */
    private var presentation = UUID.randomUUID()

    /** A paywall came up; the events from here on are about it. */
    fun begin() {
        presentation = UUID.randomUUID()
    }

    fun limitReached(mode: String, limit: Int, isWelcomeDay: Boolean) = tracker.track(
        "swipe_limit_reached", mapOf("mode" to mode, "limit" to limit, "welcome_day" to if (isWelcomeDay) 1 else 0),
    )

    fun giftCollected(gift: SwipeGift) = tracker.track(
        "swipe_gift_collected",
        mapOf("total" to gift.total, "streak_day" to gift.streakDay, "welcome" to if (gift.isWelcome) 1 else 0),
    )

    /** A tap on the Home pill, with what it said, so the hooks can be compared. */
    fun homeButtonTapped(hook: String) = tracker.track("premium_button_tap", mapOf("hook" to hook))

    fun shown(source: PaywallSource) = log("paywall_shown", source)

    /** A step of the onboarding paywall came up: `found`, `result` or `plans`. */
    fun step(name: String, source: PaywallSource) = log("paywall_step", source, "step" to name)
    fun otherPlansShown(source: PaywallSource) = log("paywall_other_plans", source)
    fun accessGateShown(source: PaywallSource, access: PhotoAccess) =
        log("paywall_access_gate_shown", source, "access" to accessName(access))

    fun accessGranted(source: PaywallSource) = log("paywall_access_granted", source)
    fun accessGateDismissed(source: PaywallSource, access: PhotoAccess) =
        log("paywall_access_gate_dismissed", source, "access" to accessName(access))

    fun giftShown(source: PaywallSource, productId: String, offering: String) =
        log("paywall_gift_shown", source, "plan" to productId, "offering" to offering)

    fun giftOpened(source: PaywallSource) = log("paywall_gift_opened", source)
    fun giftExpired(source: PaywallSource) = log("paywall_gift_expired", source)
    fun plansShown(source: PaywallSource, offering: String) = log("paywall_plans_shown", source, "offering" to offering)

    fun purchase(step: Purchase, source: PaywallSource, productId: String, offering: String, place: Place) =
        log(step.event, source, "plan" to productId, "offering" to offering, "place" to place.id)

    fun restored(source: PaywallSource) = log("premium_restored", source)

    /** Closed without buying; [gift] says whether it was on the gift. */
    fun dismissed(source: PaywallSource, gift: Boolean) = log("paywall_dismissed", source, "gift" to if (gift) 1 else 0)

    private fun log(name: String, source: PaywallSource, vararg params: Pair<String, Any>) =
        tracker.track(name, mapOf("source" to source.id, *params, "paywall_id" to presentation.toString()))

    private fun accessName(access: PhotoAccess) = when (access) {
        PhotoAccess.NotDetermined -> "notDetermined"
        PhotoAccess.Denied -> "denied"
        PhotoAccess.Limited -> "limited"
        PhotoAccess.Full -> "authorized"
    }
}

/** Cleanups, the review question and feedback. */
class AppEvents @Inject constructor(private val tracker: Tracker) {
    fun cleanupDone(count: Int, isTour: Boolean) =
        tracker.track("cleanup_done", mapOf("count" to count, "tour" to if (isTour) 1 else 0))

    fun reviewShown() = tracker.track("review_question_shown")
    fun reviewAnswered(answer: String) = tracker.track("review_question_answered", mapOf("answer" to answer))

    fun feedback(reasons: List<String>, text: String) {
        val words = clip(text.trim())
        val params = buildMap<String, Any> {
            if (reasons.isNotEmpty()) put("reasons", reasons.joinToString(","))
            if (words.isNotEmpty()) put("text", words)
        }
        // Someone's own words go to our server only.
        tracker.track("feedback_sent", params, notForFirebase = setOf("text"))
    }

    companion object {
        /** The server refuses longer values, and the whole batch with them. */
        const val TEXT_LIMIT = 200

        /** Cut between characters, never inside an emoji. */
        fun clip(text: String): String {
            if (text.length <= TEXT_LIMIT) return text
            val breaks = java.text.BreakIterator.getCharacterInstance().apply { setText(text) }
            return text.take(if (breaks.isBoundary(TEXT_LIMIT)) TEXT_LIMIT else breaks.preceding(TEXT_LIMIT))
        }
    }
}
