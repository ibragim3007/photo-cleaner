package com.cleanme.core.data.library

import com.cleanme.core.media.LibrarySnapshot
import com.cleanme.core.media.MotionPhoto
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.photo
import com.cleanme.core.model.screenshot
import com.cleanme.core.model.video
import java.time.LocalDateTime
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Test

class LibraryEstimateTest {
    private fun measure(vararg items: MediaItem, motion: List<MotionPhoto> = emptyList()) =
        LibraryEstimate.measure(LibrarySnapshot(1, items.sortedByDescending { it.takenAt }), motion, LocalDateTime.of(2026, 12, 25, 0, 0), ZoneOffset.UTC)

    @Test
    fun `adds up what can go`() {
        val estimate = measure(
            video(1, 150_000_000), video(2, 40_000_000), video(3, 5_000_000), screenshot(4),
            // Three frames of one moment: the biggest stays.
            photo(5, 1_000, bytes = 3_000_000), photo(6, 2_000, bytes = 5_000_000), photo(7, 3_500, bytes = 4_000_000),
        )
        assertEquals(LibraryEstimate.Group(1, 150_000_000), estimate.heavyVideos)
        assertEquals(LibraryEstimate.Group(1, 20_000_000), estimate.compressibleVideos)
        assertEquals(LibraryEstimate.Group(2, 7_000_000), estimate.series)
        assertEquals(150_000_000L + 20_000_000 + 7_000_000 + 1_000_000, estimate.bytes)
        assertEquals(4, estimate.photoCount)
    }

    @Test
    fun `the motion of an extra frame isn't counted twice`() {
        val kept = photo(1, 1_000, bytes = 5_000_000)
        val extra = photo(2, 2_000, bytes = 3_000_000)
        val estimate = measure(kept, extra, motion = listOf(MotionPhoto(kept, 2_000_000), MotionPhoto(extra, 1_000_000)))
        assertEquals(LibraryEstimate.Group(1, 2_000_000), estimate.motionPhotos)
        assertEquals(LibraryEstimate.Group(2, 3_000_000), estimate.allMotionPhotos)
        assertEquals(5_000_000, estimate.bytes)
    }

    @Test
    fun `rounds the photos it's worth`() {
        assertEquals(2_600, LibraryEstimate.photosWorth(2_613 * 2_500_000L))
        assertEquals(260, LibraryEstimate.photosWorth(262 * 2_500_000L))
        assertEquals(61, LibraryEstimate.photosWorth(154_000_000))
    }

    @Test
    fun `shares of the library read well`() {
        val breakdown = LibraryBreakdown.of(listOf(video(1, 996_000_000), photo(2, bytes = 4_000_000)), emptySet())
        assertEquals(">99%", breakdown.share(breakdown[LibraryBreakdown.Kind.Videos].bytes))
        assertEquals("<1%", breakdown.share(breakdown[LibraryBreakdown.Kind.Photos].bytes))
        assertEquals("0%", LibraryBreakdown().share(5))
    }
}
