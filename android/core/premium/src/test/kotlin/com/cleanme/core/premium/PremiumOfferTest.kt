package com.cleanme.core.premium

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PremiumOfferTest {
    private fun plan(period: PremiumPeriod, dollars: Double, id: String = period.toString()) =
        PremiumPlan(id, id, period, (dollars * 1_000_000).toLong(), "$$dollars", "USD")

    private val week = plan(PremiumPeriod.Week, 4.99)
    private val month = plan(PremiumPeriod.Month, 12.99)
    private val year = plan(PremiumPeriod.Year, 39.99)

    @Test
    fun `shows the shortest and the longest, keeps the month for the gift`() {
        val offer = PremiumOffer.of("default", listOf(year, week, month))!!
        assertEquals(listOf(week, year), offer.paywallPlans)
        assertEquals(month, offer.giftPlan)
        assertEquals(year, offer.best)
    }

    @Test
    fun `a month already on the paywall is no gift`() = assertNull(PremiumOffer.of("ab", listOf(week, month))!!.giftPlan)

    @Test
    fun `borrows the gift from the default offering`() = assertEquals(month, PremiumOffer.of("ab", listOf(week, year), giftFallback = listOf(week, month, year))!!.giftPlan)

    @Test
    fun `nothing to sell without plans`() = assertNull(PremiumOffer.of("empty", emptyList()))

    @Test
    fun `counts the saving by the week`() {
        assertEquals(0.846, year.saving(week), 0.001)
        assertEquals(0.0, week.saving(year), 0.0)
        assertEquals("$0.77", year.weeklyPriceText(Locale.US))
    }

    @Test
    fun `whole prices stay whole`() {
        val yen = PremiumPlan("y", "y", PremiumPeriod.Year, 5_200_000_000, "¥5,200", "JPY")
        assertEquals("¥100", yen.weeklyPriceText(Locale.US))
    }
}
