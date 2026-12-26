package com.cleanme.feature.paywall

import com.cleanme.core.media.DeviceStorage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PaywallInsightsTest {
    private fun insights(freed: Long, free: Long, library: Long) = PaywallInsights(
        DeviceStorage(total = 128_000_000_000, free = free),
        listOf(ClutterCategory(ClutterCategory.Kind.Videos, "", "", freed)), libraryBytes = library,
    )

    @Test
    fun `leads with the number only when there's enough`() {
        assertTrue(insights(150_000_000, 1, 1).hasFindings)
        assertFalse(insights(149_999_999, 1, 1).hasFindings)
    }

    @Test
    fun `tells the gain where it can be seen`() {
        // 5 GB next to 10 GB free.
        assertEquals(PaywallInsights.Gain(true, 10_000_000_000, 15_000_000_000), insights(5_000_000_000, 10_000_000_000, 40_000_000_000).visibleGain)
        // Next to 100 GB free it's nothing, but a quarter of the library.
        assertEquals(PaywallInsights.Gain(false, 20_000_000_000, 15_000_000_000), insights(5_000_000_000, 100_000_000_000, 20_000_000_000).visibleGain)
        // Two equal bars either way.
        assertNull(insights(1_000_000_000, 100_000_000_000, 90_000_000_000).visibleGain)
    }
}
