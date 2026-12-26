package com.cleanme.core.data.reminders

import com.cleanme.core.common.AppTime
import com.cleanme.core.data.cleanup.TrashLedger
import com.cleanme.core.data.library.LibraryDigest
import com.cleanme.core.data.swipe.SwipeQuota
import com.cleanme.core.media.DeviceStorage
import com.cleanme.core.model.AppMode
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime

/** One notification to send later. */
data class Reminder(
    val id: String,
    val title: String,
    val body: String,
    val at: Instant,
    /** What a tap opens; `null` is Home. */
    val mode: AppMode? = null,
    /** Opens the deck of old screenshots. */
    val opensOldScreenshots: Boolean = false,
)

/**
 * Reminds free users that a new gift of swipes is waiting:
 * - 10:00 today (if today's gift is still closed), tomorrow and the day after;
 * - 21:00 on the same days: the day's gift burns at midnight;
 * - 19:00 today, only with a streak at stake and no swipe yet.
 *
 * Replaced every time the app is left or a gift is opened, so they always match the real numbers.
 */
internal class GiftReminders(private val strings: Strings, private val time: AppTime) {
    fun make(quota: SwipeQuota): List<Reminder> {
        if (quota.isPremium) return emptyList()
        val limits = quota.limits
        val today = time.today()
        val gift = quota.pendingGift
        return buildList {
            if (gift != null) {
                add(reminder("today", portion(gift.daily), strings.get(R.string.your_gift_is_waiting_open_it), today, MORNING))
                add(lastCall("lastCall.today", gift.total, today))
            }
            // The streak goes on only if today had a swipe.
            val day = if (quota.hasSwipedToday) quota.streak + 1 else 1
            val tomorrow = limits.dailyPortion(day)
            add(
                if (day > 1) {
                    reminder(
                        "tomorrow", strings.plural(R.plurals.day_swipes, tomorrow, day, tomorrow),
                        strings.get(R.string.your_streak_is_growing_and_a), today.plusDays(1), MORNING,
                    )
                } else {
                    reminder("tomorrow", portion(tomorrow), strings.get(R.string.a_new_gift_is_waiting_open), today.plusDays(1), MORNING)
                },
            )
            add(lastCall("lastCall.tomorrow", tomorrow, today.plusDays(1)))
            add(
                reminder(
                    "dayAfter", strings.get(R.string.your_swipes_are_waiting),
                    strings.plural(R.plurals.swipes_for_today_open_your_gift, limits.freeDaily), today.plusDays(2), MORNING,
                ),
            )
            add(lastCall("lastCall.dayAfter", limits.freeDaily, today.plusDays(2)))
            // Unless the gift reminder above already calls the user back.
            if (gift == null && !quota.hasSwipedToday && quota.streakDay > 1) {
                add(
                    reminder(
                        "evening", strings.plural(R.plurals.your_day_streak_ends_at_midnight, quota.streakDay - 1),
                        strings.plural(R.plurals.one_swipe_and_tomorrow_youll_get, limits.dailyPortion(quota.streakDay + 1)), today, EVENING,
                    ),
                )
            }
        }.filter { it.at > time.now() }
    }

    private fun portion(swipes: Int) = strings.plural(R.plurals.swipes_for_today, swipes)

    private fun lastCall(id: String, swipes: Int, day: LocalDate) = reminder(
        id, strings.plural(R.plurals.swipes_are_waiting_in_your_gift, swipes), strings.get(R.string.hurry_and_open_it_before_midnight), day, LAST_CALL,
    )

    private fun reminder(id: String, title: String, body: String, day: LocalDate, hour: Int) =
        Reminder("swipeGift.$id", title, body, time.at(day.atTime(hour, 0)))

    private companion object {
        const val MORNING = 10
        const val EVENING = 19
        const val LAST_CALL = 21
    }
}

/** Tidying tips with real numbers and one clear next step. Most useful first, two at most. */
internal class CleanupTips(private val strings: Strings, private val time: AppTime) {
    fun make(digest: LibraryDigest, storage: DeviceStorage?, trash: TrashLedger.Waiting?): List<Reminder> = buildList {
        val format = strings.format
        if (trash != null && trash.bytes >= 50_000_000) {
            add(
                tip(
                    TRASH, strings.get(R.string.not_freed_up_yet, format.bytes(trash.bytes)),
                    strings.get(R.string.theyre_waiting_in_trash_photos_collections),
                    time.dateOf(trash.latest).plusDays(1), LocalTime.of(20, 0),
                ),
            )
        }
        if (storage != null && storage.isLow) {
            // 4K at 30 fps is about 170 MB a minute: a number people can feel.
            val minutes = (storage.free / 170_000_000).toInt().coerceAtLeast(1)
            add(
                tip(
                    "lowStorage", strings.get(R.string.only_left, format.bytes(storage.free)),
                    strings.get(R.string.thats_about_min_of_4k_video, minutes),
                    time.today().plusDays(1), LocalTime.of(10, 0), AppMode.SwipeVideos,
                ),
            )
        }
        if (digest.heavyVideoBytes >= 300_000_000) {
            val count = digest.heavyVideos.size
            add(
                tip(
                    "heavyVideos", strings.get(R.string.you_can_free_up_2, format.bytes(digest.heavyVideoBytes)),
                    if (count == 1) {
                        strings.get(R.string.one_video_takes_up_more_space)
                    } else {
                        strings.plural(R.plurals.videos_take_up_the_most_space, count)
                    },
                    time.today().plusDays(2), LocalTime.of(19, 30), AppMode.SwipeVideos,
                ),
            )
        }
        if (digest.recentPhotos.size >= 60) {
            add(
                tip(
                    "freshPhotos", strings.plural(R.plurals.new_photos_in_a_couple_of, digest.recentPhotos.size),
                    strings.get(R.string.there_are_probably_bursts_of_similar),
                    time.today().plusDays(1), LocalTime.of(20, 0), AppMode.SimilarPhotos,
                ),
            )
        }
        if (digest.oldScreenshots.size >= 15) {
            add(
                tip(
                    "screenshots", strings.plural(R.plurals.old_screenshots, digest.oldScreenshots.size),
                    strings.get(R.string.of_stuff_you_usually_need_only, format.bytes(digest.oldScreenshotBytes)),
                    time.today().plusDays(3), LocalTime.of(11, 0), AppMode.SwipePhotos,
                ).copy(opensOldScreenshots = true),
            )
        }
    }.take(2)

    private fun tip(kind: String, title: String, body: String, day: LocalDate, at: LocalTime, mode: AppMode? = null): Reminder {
        val date = time.at(day.atTime(at))
        return Reminder("cleanup.$kind", title, body, if (date > time.now()) date else time.at(time.today().plusDays(1).atTime(at)), mode)
    }

    companion object {
        const val TRASH = "trash"
    }
}
