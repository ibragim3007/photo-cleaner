package com.cleanme.core.data.activity

import com.cleanme.core.common.AppTime
import com.cleanme.core.common.InMemoryStore
import com.cleanme.core.model.AppMode
import java.time.Clock
import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ActivityLogTest {
    private val zone = ZoneId.of("Europe/Moscow")
    private var now = LocalDateTime.of(2026, 3, 1, 12, 0)
    private val store = InMemoryStore()
    private val log = ActivityLog(store, AppTime { Clock.fixed(now.atZone(zone).toInstant(), zone) })
    private fun visit(day: Int, hour: Int = 12) {
        now = LocalDateTime.of(2026, 3, day, hour, 0)
        log.visited()
    }

    private fun unlocked(track: AchievementTrack) = log.activity.value.progress(0).let { progress -> Achievement.all(track).filter(progress::isUnlocked) }

    @Test
    fun `steps go up along each track`() {
        for (track in AchievementTrack.entries) {
            val goals = Achievement.all(track).map { it.goal }
            assertTrue(goals.isNotEmpty())
            assertEquals(goals.toSortedSet().toList(), goals)
        }
    }

    @Test
    fun `every achievement is in one section`() =
        assertEquals(Achievement.entries.toSet(), AchievementSection.entries.flatMap { it.achievements }.also { assertEquals(Achievement.entries.size, it.size) }.toSet())

    @Test
    fun `opens at the threshold`() {
        fun progress(bytes: Long) = AchievementProgress(mapOf(AchievementTrack.Space to bytes))
        assertFalse(progress(99_999_999).isUnlocked(Achievement.Feather))
        assertTrue(progress(100_000_000).isUnlocked(Achievement.Feather))
        assertEquals(Achievement.Plane, progress(100_000_000).next(AchievementTrack.Space))
        assertNull(progress(250_000_000_000).next(AchievementTrack.Space))
    }

    @Test
    fun `suggests the closest one`() {
        val all = Achievement.entries
        assertEquals(Achievement.Feather, AchievementProgress().nearest(all))
        val progress = AchievementProgress(mapOf(AchievementTrack.Space to 10_000_000, AchievementTrack.Albums to 7, AchievementTrack.Vault to 9))
        assertEquals(Achievement.Padlock, progress.nearest(all))
        assertEquals(Achievement.Stack, progress.nearest(AchievementSection.shown(isVaultHidden = true).flatMap { it.achievements }))
    }

    @Test
    fun `the streak grows once a day and stays earned`() {
        visit(1, 23)
        visit(2, 0)
        visit(2, 22)
        assertEquals(2, log.activity.value.streak)
        assertTrue(unlocked(AchievementTrack.Streak).isEmpty())
        visit(3)
        assertEquals(listOf(Achievement.Spark), unlocked(AchievementTrack.Streak))
        assertEquals(now.atZone(zone).toInstant().toEpochMilli(), log.activity.value.dates[Achievement.Spark.id])
        // Two days missed: back to the first day, the badge stays, the next one is counted anew.
        visit(6)
        assertEquals(1, log.activity.value.streak)
        assertEquals(listOf(Achievement.Spark), unlocked(AchievementTrack.Streak))
        assertEquals(1, log.activity.value.progress(0).reached(Achievement.Week))
    }

    @Test
    fun `the streak survives the clock going back`() {
        for (day in 1..3) visit(day)
        visit(2)
        assertEquals(3, log.activity.value.streak)
    }

    @Test
    fun `each mode counts once`() {
        repeat(2) { AppMode.entries.forEach(log::opened) }
        assertEquals(listOf(Achievement.Magnifier, Achievement.Compass, Achievement.Mosaic), unlocked(AchievementTrack.Modes))
    }

    @Test
    fun `undo takes the count back`() {
        repeat(10) { log.filed() }
        assertEquals(listOf(Achievement.Stack), unlocked(AchievementTrack.Albums))
        log.filed(-1)
        assertTrue(unlocked(AchievementTrack.Albums).isEmpty())
        log.playedTournament(-1)
        assertEquals(0, log.activity.value.tournaments)
    }

    @Test
    fun `everything is there after a restart`() {
        log.hidden(50)
        log.compressedFromShare(1)
        log.celebrated(listOf(Achievement.Key))
        assertEquals(log.activity.value, ActivityLog(store, AppTime()).activity.value)
    }
}
