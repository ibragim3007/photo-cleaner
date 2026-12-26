package com.cleanme.core.premium

import com.cleanme.core.common.InMemoryStore
import com.cleanme.core.common.LaunchFlags
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PaywallScheduleTest {
    private val store = InMemoryStore()
    private fun launch() = PaywallSchedule(store, LaunchFlags()).apply { recordLaunch() }

    @Test
    fun `the gift comes on the second launch and every third after`() =
        assertEquals(listOf(2, 5, 8), (1..9).filter { launch().claimGift(isAvailable = true) })

    @Test
    fun `one gift a launch, and only if there is one`() {
        launch()
        val second = launch()
        assertFalse(second.claimGift(isAvailable = false))
        assertTrue(second.claimGift(isAvailable = true))
        assertFalse(second.claimGift(isAvailable = true))
    }

    @Test
    fun `opens by itself once a launch, past onboarding and without premium`() {
        assertFalse(launch().claimLaunchPaywall(onboardingCompleted = false, isPremium = false))
        assertFalse(launch().claimLaunchPaywall(onboardingCompleted = true, isPremium = true))
        val launch = launch()
        assertTrue(launch.claimLaunchPaywall(onboardingCompleted = true, isPremium = false))
        assertFalse(launch.claimLaunchPaywall(onboardingCompleted = true, isPremium = false))
    }
}
