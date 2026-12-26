package com.cleanme.feature.tournament

import com.cleanme.core.model.photo
import com.cleanme.feature.tournament.engine.CupMatch
import com.cleanme.feature.tournament.engine.Draw
import com.cleanme.feature.tournament.engine.SeriesMatch
import com.cleanme.feature.tournament.engine.TournamentRecords
import androidx.compose.ui.geometry.Size
import java.time.ZoneOffset
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MatchesTest {
    @Test
    fun `the winner of a series stays in its place`() {
        val match = SeriesMatch(listOf(1, 2, 3, 4)).picking(2)
        assertEquals(listOf(3L, 2L), match.standing.pair)
        val end = match.picking(2).picking(4)
        assertEquals(4L, end.standing.winner)
        assertEquals(listOf(1L, 3L, 2L), end.standing.lost)
        assertEquals(match, end.undone().undone())
    }

    @Test
    fun `both kept means nobody's lost`() {
        val end = SeriesMatch(listOf(1, 2)).keepingBoth()
        assertEquals(1L, end.standing.winner)
        assertEquals(listOf(2L), end.standing.spared)
        assertTrue(end.standing.lost.isEmpty())
    }

    @Test
    fun `a cup takes one duel less than it has shots`() {
        var cup = CupMatch((1L..32).toList())
        var duels = 0
        while (cup.standing.winner == null) {
            cup = cup.picking(cup.standing.pair.last())
            duels++
        }
        assertEquals(31, duels)
        assertEquals(32L, cup.standing.winner)
        assertEquals(2, cup.undone().standing.roundSize)
        // An answer after the end changes nothing.
        assertEquals(cup, cup.picking(32))
    }

    @Test
    fun `a series ends where time or the turn of the phone breaks it`() {
        val shots = listOf(photo(5, 200_000), photo(4, 101_000, width = 3000, height = 4000), photo(3, 100_000), photo(2, 90_000), photo(1, 80_000))
        assertEquals(listOf(listOf(1L, 2L, 3L)), Draw.runs(shots, emptySet()).map { run -> run.map { it.id } })
        assertEquals(listOf(listOf(1L, 2L)), Draw.runs(shots, setOf(3)).map { run -> run.map { it.id } })
    }

    @Test
    fun `a cup prefers new shots and one from each moment`() {
        val photos = (1L..40).map { photo(it) } + (1L..40).map { photo(100 + it, takenAt = it * 3_600_000 + 1000) }
        val draw = Draw.cup(32, photos, seen = (1L..4).toSet() + (101L..104), random = Random(3))!!
        assertEquals(32, draw.toSet().size)
        assertEquals(32, draw.map { it % 100 }.toSet().size)
        assertTrue(draw.none { it % 100 <= 4 })
        assertNull(Draw.cup(128, photos, emptySet()))
        assertEquals(listOf(1970), Draw.years(photos, ZoneOffset.UTC))
    }

    @Test
    fun `the hall and the winners are safe from deletion`() {
        val records = TournamentRecords().settling(SeriesMatch(listOf(1, 2, 3)).picking(1).picking(1))
        assertEquals(listOf(2L, 3L), records.marked)
        val crowned = records.crowning(2, 32, now = 5)
        assertEquals(listOf(3L), crowned.marked)
        // A smaller cup later doesn't take the bigger one away.
        assertEquals(64, crowned.crowning(2, 64, 6).crowning(2, 32, 7).hall.single().cup)
    }

    @Test
    fun `wide photos stack, tall ones stand side by side`() {
        val area = Size(360f, 640f)
        assertTrue(DuelLayout.of(area, 1.5f, 1.5f, 8f).isStacked)
        assertFalse(DuelLayout.of(area, 0.46f, 0.46f, 8f).isStacked)
        for (first in listOf(0.4f, 0.75f, 1f, 1.8f)) for (second in listOf(0.4f, 0.75f, 1f, 1.8f)) {
            val duel = DuelLayout.of(area, first, second, 8f)
            // Never cropped, never past the screen.
            assertEquals(first, duel.first.width / duel.first.height, 0.01f)
            val (width, height) = if (duel.isStacked) maxOf(duel.first.width, duel.second.width) to duel.first.height + duel.second.height + 8
            else duel.first.width + duel.second.width + 8 to maxOf(duel.first.height, duel.second.height)
            assertTrue(width <= area.width + 0.5f && height <= area.height + 0.5f)
        }
    }
}
