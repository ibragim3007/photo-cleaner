package com.cleanme.core.data.swipe

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SwipeQuotaTest {
    private fun fresh(day: Long = 100, isPremium: Boolean = false) = SwipeQuota(SwipeLedger(day), SwipeLimits(), isPremium)

    @Test
    fun `no swipes until the gift is opened`() {
        val quota = fresh()
        assertTrue(quota.isPaused)
        assertFalse(quota.isExhausted)
        assertEquals(150, quota.collected().remaining)
    }

    @Test
    fun `the welcome bonus comes once and never burns`() {
        val first = fresh().collected().consumed(30)
        assertEquals(50, first.reserve)
        val second = first.rolledOver(101)
        assertEquals(50, second.remaining)
        assertEquals(0, second.pendingGift?.welcomeBonus)
        // The second day in a row brings a bigger portion.
        assertEquals(125 + 50, second.collected().remaining)
    }

    @Test
    fun `the portion goes first and undo returns a swipe where it came from`() {
        val quota = fresh().collected().consumed(101)
        assertEquals(49, quota.reserve)
        assertEquals(50, quota.refunded().reserve)
        assertEquals(100, quota.refunded().used)
    }

    @Test
    fun `a missed day starts the streak over`() {
        val swiped = fresh().collected().consumed()
        assertEquals(1, swiped.streak)
        assertEquals(1, swiped.rolledOver(101).ledger.streakBeforeToday)
        assertEquals(0, swiped.rolledOver(102).ledger.streakBeforeToday)
        // Opened, but not swiped: that's no day of a streak either.
        assertEquals(0, fresh().collected().rolledOver(101).streak)
    }

    @Test
    fun `everything used means waiting for tomorrow`() {
        val quota = fresh().collected().consumed(1000)
        assertEquals(150, quota.used)
        assertTrue(quota.isExhausted)
        assertFalse(quota.rolledOver(101).isExhausted)
    }

    @Test
    fun `premium has nothing to count`() {
        val quota = fresh(isPremium = true)
        assertFalse(quota.isPaused)
        assertNull(quota.pendingGift)
        assertEquals(50, SwipeQuota(fresh().collected().ledger, SwipeLimits(), true).consumed(500).reserve)
    }
}
