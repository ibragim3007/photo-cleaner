package com.cleanme.core.analysis

import com.cleanme.core.analysis.BestPhotos.Shot
import java.time.LocalDateTime
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class BestPhotosTest {
    private fun at(month: Int, day: Int, hour: Int = 12) = LocalDateTime.of(2026, month, day, hour, 0).toInstant(ZoneOffset.UTC).toEpochMilli()
    private fun best(vararg shots: Shot) = BestPhotos.best(shots.toList(), ZoneOffset.UTC).map { it.id }

    @Test
    fun `favorites go first, then the prettiest`() =
        assertEquals(listOf(3L, 1L, 2L), best(Shot(1, at(1, 1), score = 0.9f), Shot(2, at(2, 1), score = 0.8f), Shot(3, at(3, 1), isFavorite = true, score = 0.6f)))

    @Test
    fun `one photo a shoot, another month first`() =
        assertEquals(listOf(1L, 4L, 3L), best(Shot(1, at(1, 1), score = 0.9f), Shot(2, at(1, 1, 13), score = 0.89f), Shot(3, at(1, 9), score = 0.8f), Shot(4, at(2, 1), score = 0.7f)))

    @Test
    fun `plain photos only fill up to a fan`() {
        assertEquals(3, best(*Array(6) { Shot(it.toLong(), at(it + 1, 1), score = 0.4f) }).size)
        assertTrue(best(Shot(1, at(1, 1), score = 0.1f)).isEmpty())
    }

    @Test
    fun `a sample keeps both ends`() {
        assertEquals(listOf(0, 3, 6, 9), BestPhotos.spread((0..9).toList(), 4))
        assertEquals(listOf(1, 2), BestPhotos.spread(listOf(1, 2), 5))
    }

    @Test
    fun `scopes exist from the very start`() = assertEquals(3, SimilarScope.Choices.filterNotNull().size)

    @Test
    fun `a series is a chain of look-alikes`() {
        val series = SeriesSplitter.chain(listOf(1, 2, 3, 10, 20, 21, 22, 23), limit = 3) { a, b -> b - a == 1 }
        assertEquals(listOf(listOf(1, 2, 3), listOf(20, 21, 22)), series)
    }
}
