package com.cleanme.core.data.swipe

import com.cleanme.core.media.LibrarySnapshot
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.photo
import com.cleanme.core.model.screenshot
import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SwipePeriodTest {
    private val zone = ZoneId.of("Europe/Moscow")
    private val now = LocalDateTime.of(2026, 12, 25, 12, 0)
    private fun at(year: Int, month: Int, day: Int) = LocalDateTime.of(year, month, day, 12, 0).atZone(zone).toInstant().toEpochMilli()
    private fun catalog(items: List<MediaItem>, handled: Set<Long> = emptySet()) =
        SwipePeriodCatalog.build(LibrarySnapshot(1, items.sortedByDescending { it.takenAt }), handled, now, zone)

    private val library = listOf(
        photo(1, at(2026, 12, 24)), photo(2, at(2026, 12, 2)), screenshot(3, at(2026, 12, 23)), screenshot(4, at(2026, 11, 5)), photo(5, at(2026, 11, 4)), photo(6, at(2025, 3, 1)),
    )

    @Test
    fun `the quick periods exist from the very start`() {
        // They used to be read before they were made.
        assertTrue(SwipePeriod.Quick.none { @Suppress("SENSELESS_COMPARISON") (it == null) })
    }

    @Test
    fun `counts every period`() {
        val catalog = catalog(library)
        assertEquals(6, catalog.stats(SwipePeriod.All)?.total)
        assertEquals(2, catalog.stats(SwipePeriod.Screenshots)?.total)
        assertEquals(1, catalog.stats(SwipePeriod.OldScreenshots)?.total)
        assertEquals(2, catalog.stats(SwipePeriod.LastWeek)?.total)
        assertEquals(3, catalog.stats(SwipePeriod.LastMonth)?.total)
        assertEquals(listOf(2026, 2025), catalog.years.map { it.first })
    }

    @Test
    fun `handled photos are done`() {
        val catalog = catalog(library, handled = setOf(4, 5))
        assertTrue(catalog.stats(SwipePeriod.Month(2026, 11))!!.isDone)
        assertEquals(2, catalog.stats(SwipePeriod.Month(2026, 11))!!.total)
    }

    @Test
    fun `offers the later month first, then an older one`() {
        assertEquals(SwipePeriod.Month(2026, 12), catalog(library).next(SwipePeriod.Month(2026, 11)))
        assertEquals(SwipePeriod.Month(2025, 3), catalog(library, setOf(1, 2, 3)).next(SwipePeriod.Month(2026, 11)))
        assertNull(catalog(library).next(SwipePeriod.All))
    }

    @Test
    fun `only dated periods are premium`() {
        assertEquals(listOf(SwipePeriod.LastWeek, SwipePeriod.LastMonth), SwipePeriod.Quick.filter { it.requiresPremium })
        assertTrue(SwipePeriod.Month(2026, 1).requiresPremium)
    }
}
