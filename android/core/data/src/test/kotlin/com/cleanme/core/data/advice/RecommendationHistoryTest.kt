package com.cleanme.core.data.advice

import com.cleanme.core.data.advice.RecommendationHistory.Length
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RecommendationHistoryTest {
    private val zone = ZoneId.of("Europe/Moscow")
    private val kind = HomeRecommendation.Kind.entries.first()
    private val day = 86_400_000L
    private fun at(day: Int, hour: Int) = LocalDateTime.of(2026, 5, day, hour, 0).atZone(zone).toInstant().toEpochMilli()

    @Test
    fun `not now hides for longer each time`() {
        val (once, first) = RecommendationHistory().snoozed(kind, at(1, 14), zone)
        assertEquals(Length.UntilTomorrow, first.length)
        assertEquals(LocalDateTime.of(2026, 5, 2, 5, 0), LocalDateTime.ofInstant(Instant.ofEpochMilli(first.until), zone))
        val (twice, second) = once.snoozed(kind, at(3, 14), zone)
        assertEquals(Length.ThreeDays, second.length)
        assertEquals(Length.Week, twice.snoozed(kind, at(7, 14), zone).second.length)
        // A month without a tap, and it's all forgotten.
        assertEquals(Length.UntilTomorrow, twice.snoozed(kind, at(7, 14) + 31 * day, zone).second.length)
    }

    @Test
    fun `past midnight it's back this very morning`() {
        assertEquals(Length.UntilMorning, RecommendationHistory().snoozed(kind, at(2, 1), zone).second.length)
        // Too close to five: the next one.
        assertEquals(Length.UntilTomorrow, RecommendationHistory().snoozed(kind, at(2, 4), zone).second.length)
    }

    @Test
    fun `bring back undoes not now`() {
        val history = RecommendationHistory()
        val (snoozed, snooze) = history.snoozed(kind, at(1, 14), zone)
        assertTrue(snoozed.isSnoozed(kind, at(1, 15)))
        assertFalse(snoozed.restored(kind, snooze.previous).isSnoozed(kind, at(1, 15)))
    }

    @Test
    fun `an ignored one rests, an opened one starts clean`() {
        val now = at(1, 12)
        val ignored = (1..RecommendationHistory.IGNORED_VISITS_LIMIT).fold(RecommendationHistory()) { history, _ -> history.led(kind, now) }
        assertTrue(ignored.isResting(kind, now + day))
        assertFalse(ignored.isResting(kind, now + 3 * day))
        assertFalse(ignored.opened(kind.mode).isResting(kind, now + day))
    }
}
