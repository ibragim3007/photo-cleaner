package com.cleanme.core.data.advice

import com.cleanme.core.model.AppMode
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable

/**
 * What the user did with past suggestions, so the card on Home stops repeating itself:
 * - “Not now” hides one, longer with each repeat: till tomorrow, 3 days, a week;
 * - ignored: one that led for a few visits and was never opened steps to the back for two days;
 * - opened: the mode was used, so its suggestions start with a clean slate.
 */
@Serializable
data class RecommendationHistory(private val entries: Map<HomeRecommendation.Kind, Entry> = emptyMap()) {
    @Serializable
    data class Entry(
        val snoozedUntil: Long = 0,
        /** Times it was put off: the next “Not now” hides it longer. */
        val skips: Int = 0,
        val lastSkip: Long = 0,
        /** Visits it led the deck without being opened. */
        val ignoredVisits: Int = 0,
        val restingUntil: Long = 0,
    )

    enum class Length { UntilMorning, UntilTomorrow, ThreeDays, Week }

    /** One “Not now”: how long, and what was there before, for “Bring back”. */
    data class Snooze(val until: Long, val length: Length, val previous: Entry) {
        val isRepeated: Boolean get() = length >= Length.ThreeDays
    }

    private fun entry(kind: HomeRecommendation.Kind) = entries[kind] ?: Entry()
    private fun with(kind: HomeRecommendation.Kind, entry: Entry) = copy(entries = entries + (kind to entry))

    fun isSnoozed(kind: HomeRecommendation.Kind, now: Long) = entry(kind).snoozedUntil > now
    fun isResting(kind: HomeRecommendation.Kind, now: Long) = entry(kind).restingUntil > now

    fun snoozed(kind: HomeRecommendation.Kind, now: Long, zone: ZoneId): Pair<RecommendationHistory, Snooze> {
        val previous = entry(kind)
        val skips = if (now - previous.lastSkip > SKIP_MEMORY_DAYS * DAY) 0 else previous.skips
        val (until, length) = when (skips) {
            0 -> {
                // Till the next 5 am that's at least a few hours away: late in the evening that's
                // tomorrow morning, past midnight this one.
                val today = Instant.ofEpochMilli(now).atZone(zone)
                var date = today.toLocalDate().atTime(5, 0).atZone(zone)
                while (date.toInstant().toEpochMilli() - now < 3 * HOUR) date = date.plusDays(1)
                date.toInstant().toEpochMilli() to if (date.toLocalDate() == today.toLocalDate()) Length.UntilMorning else Length.UntilTomorrow
            }
            1 -> now + 3 * DAY to Length.ThreeDays
            else -> now + 7 * DAY to Length.Week
        }
        return with(kind, Entry(until, skips + 1, now)) to Snooze(until, length, previous)
    }

    /** “Bring back”: as if “Not now” was never tapped. */
    fun restored(kind: HomeRecommendation.Kind, entry: Entry) = with(kind, entry)

    /** Led the deck on a new visit; too many in a row and it steps back for a while. */
    fun led(kind: HomeRecommendation.Kind, now: Long): RecommendationHistory {
        val entry = entry(kind)
        return with(
            kind,
            if (entry.ignoredVisits + 1 >= IGNORED_VISITS_LIMIT) entry.copy(ignoredVisits = 0, restingUntil = now + REST_DAYS * DAY)
            else entry.copy(ignoredVisits = entry.ignoredVisits + 1),
        )
    }

    fun opened(mode: AppMode) = copy(
        entries = entries.mapValues { (kind, entry) -> if (kind.mode == mode) entry.copy(ignoredVisits = 0, restingUntil = 0, skips = 0) else entry },
    )

    companion object {
        const val IGNORED_VISITS_LIMIT = 3
        const val REST_DAYS = 2L
        const val SKIP_MEMORY_DAYS = 30L
        private const val HOUR = 3_600_000L
        private const val DAY = 24 * HOUR
    }
}
