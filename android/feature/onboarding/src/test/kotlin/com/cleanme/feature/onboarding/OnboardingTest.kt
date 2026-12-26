package com.cleanme.feature.onboarding

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import com.cleanme.core.model.PhotoAccess
import com.cleanme.feature.onboarding.intro.CleanseGeometry
import com.cleanme.feature.onboarding.intro.CleanseScene
import com.cleanme.feature.onboarding.intro.CleanseScript
import com.cleanme.feature.onboarding.library.LoadingPace
import com.cleanme.feature.onboarding.privacy.PhotoFlight
import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OnboardingTest {
    private fun resume(saved: OnboardingStep?, access: PhotoAccess = PhotoAccess.Full, isPremium: Boolean = false) = OnboardingStep.resume(saved?.id, access, isPremium)

    @Test
    fun `carries on from where it was closed`() {
        assertEquals(OnboardingStep.Welcome, resume(null))
        assertEquals(OnboardingStep.Welcome, resume(OnboardingStep.Privacy))
        assertEquals(OnboardingStep.Tour, resume(OnboardingStep.Tour))
        assertEquals(OnboardingStep.Notifications, resume(OnboardingStep.Paywall, isPremium = true))
        assertEquals(OnboardingStep.Welcome, OnboardingStep.resume("gone in an update", PhotoAccess.Full, false))
    }

    @Test
    fun `photo access decides about the report`() {
        assertEquals(OnboardingStep.Library, resume(OnboardingStep.Photos))
        assertEquals(OnboardingStep.Photos, resume(OnboardingStep.Photos, PhotoAccess.Denied))
        assertEquals(OnboardingStep.Photos, resume(OnboardingStep.Tour, PhotoAccess.Denied))
    }

    @Test
    fun `the segments fill up to the last one`() {
        val steps = OnboardingStep.entries.filter { it.showsProgress }.map { it.progressIndex }
        assertEquals(steps.sorted(), steps)
        assertEquals(OnboardingStep.PROGRESS_COUNT - 1, steps.last())
    }

    @Test
    fun `the pace only goes forward and ends on time`() = repeat(20) { seed ->
        val pace = LoadingPace.random(4.6f, Random(seed))
        val steps = (0..460).map { pace.progress(it / 100f) }
        assertTrue(steps.zipWithNext().all { (a, b) -> b >= a - 0.0001f })
        assertEquals(1f, pace.progress(4.6f), 0f)
        assertTrue(pace.progress(2f) < 0.95f)
    }

    @Test
    fun `the intro is the same every launch and ends in neat rows`() {
        val scene = CleanseScene()
        assertEquals(scene.tiles.map { it.look }, CleanseScene().tiles.map { it.look })
        val slots = scene.kept.map { scene.tiles[it].target }.toSet()
        assertEquals((CleanseGeometry.ROWS - CleanseGeometry.FIRST_KEPT_ROW) * CleanseGeometry.COLUMNS, slots.size)
        for (index in scene.kept) {
            val pose = scene.tiles[index].pose(CleanseScript.END + 2)!!
            assertEquals(0f, (pose.center - scene.tiles[index].target!!).getDistance(), 0.5f)
        }
        assertNull(scene.tiles.first().pose(0f))
    }

    @Test
    fun `a photo bumps into the edge and comes home`() {
        val screen = Rect(-200f, -300f, 320f, 700f)
        for ((tile, targets) in PhotoFlight.program) {
            val home = Offset(20f + tile, 60f)
            val flight = PhotoFlight(tile, home, targets, screen, side = 62f)
            assertEquals(home, flight.pose(0f).center)
            assertEquals(home, flight.pose(flight.duration + 1).center)
            var time = 0f
            while (time < flight.duration) {
                val center = flight.pose(time).center
                assertTrue("$tile at $time: $center", center.x in screen.left..screen.right && center.y in screen.top..screen.bottom)
                time += 0.02f
            }
            assertEquals(targets.size * 2 + 1, flight.beats.size)
        }
    }
}
