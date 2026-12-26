package com.cleanme.core.premium

import com.cleanme.core.resources.R
import android.content.res.Resources
import java.math.BigDecimal
import java.math.RoundingMode
import java.text.NumberFormat
import java.util.Currency
import java.util.Locale

/** How long one billing period lasts. Read from the store's product, never hard-coded. */
data class PremiumPeriod(val value: Int, val unit: Unit) : Comparable<PremiumPeriod> {
    enum class Unit(internal val days: Double) { Day(1.0), Week(7.0), Month(30.4375), Year(365.25) }

    /** Length in days, for ordering and comparing prices: a month is a twelfth of a year. */
    val days: Double get() = unit.days * value

    override fun compareTo(other: PremiumPeriod) = days.compareTo(other.days)

    /** “Week”, “Month”, “Year”, “3 months”. */
    fun title(resources: Resources): String = if (value > 1) duration(resources) else resources.getString(
        when (unit) {
            Unit.Day -> R.string.day
            Unit.Week -> R.string.week
            Unit.Month -> R.string.month
            Unit.Year -> R.string.year
        },
    )

    /** “per week”, “per year”, “every 3 months”. */
    fun billingSuffix(resources: Resources): String = if (value > 1) {
        resources.getString(R.string.every, duration(resources))
    } else {
        resources.getString(
            when (unit) {
                Unit.Day -> R.string.per_day_2
                Unit.Week -> R.string.per_week_2
                Unit.Month -> R.string.per_month
                Unit.Year -> R.string.per_year
            },
        )
    }

    /** “3 days”, “1 week”, “6 months”. */
    fun duration(resources: Resources): String = resources.getQuantityString(
        when (unit) {
            Unit.Day -> R.plurals.days
            Unit.Week -> R.plurals.weeks
            Unit.Month -> R.plurals.months
            Unit.Year -> R.plurals.years
        },
        value, value,
    )

    companion object {
        val Week = PremiumPeriod(1, Unit.Week)
        val Month = PremiumPeriod(1, Unit.Month)
        val Year = PremiumPeriod(1, Unit.Year)
    }
}

/** A free trial or a lower first price this user can still get. */
sealed interface PremiumIntro {
    data class FreeTrial(val period: PremiumPeriod) : PremiumIntro
    data class Paid(val priceText: String, val period: PremiumPeriod, val cycles: Int) : PremiumIntro
}

/** One subscription the paywall sells. Name, price and period all come from Google Play. */
data class PremiumPlan(
    /** The package identifier in the offering, e.g. `$rc_weekly`. */
    val id: String,
    /** The store's product, e.g. `photo_cleaner_weekly_regular`. */
    val productId: String,
    val period: PremiumPeriod,
    /** Price for one billing period, in millionths of the store's currency. */
    val priceMicros: Long,
    /** The price exactly as Google Play formats it. */
    val priceText: String,
    val currency: String,
    val intro: PremiumIntro? = null,
) {
    val hasFreeTrial: Boolean get() = intro is PremiumIntro.FreeTrial

    /** What one week costs on this plan, in millionths. */
    val weeklyMicros: Double get() = priceMicros * 7 / period.days

    /** How much cheaper a week is here than on [reference]: 0.94 for a year against a week. */
    fun saving(reference: PremiumPlan): Double =
        if (reference.weeklyMicros > 0) (1 - weeklyMicros / reference.weeklyMicros).coerceAtLeast(0.0) else 0.0

    fun weeklyPriceText(locale: Locale): String = format(weeklyMicros, locale)

    /**
     * An amount in the product's currency. Stores that price in whole units get whole per-week
     * amounts too; “$4.99” keeps its cents.
     */
    fun format(micros: Double, locale: Locale): String {
        val format = NumberFormat.getCurrencyInstance(locale)
        runCatching { format.currency = Currency.getInstance(currency) }
        val digits = if (priceMicros % 1_000_000 == 0L) 0 else format.currency?.defaultFractionDigits?.coerceAtLeast(0) ?: 2
        format.minimumFractionDigits = digits
        format.maximumFractionDigits = digits
        return format.format(BigDecimal(micros / 1_000_000).setScale(digits, RoundingMode.HALF_UP))
    }

    /** “$4.99 per week”. */
    fun billingText(resources: Resources): String = "$priceText ${period.billingSuffix(resources)}"

    /** “3 days free”, “$0.99 for 1 month”. */
    fun introText(resources: Resources): String? = when (intro) {
        null -> null
        is PremiumIntro.FreeTrial -> resources.getString(R.string.free, intro.period.duration(resources))
        is PremiumIntro.Paid -> {
            val total = intro.period.copy(value = intro.period.value * intro.cycles)
            if (intro.cycles <= 1) {
                resources.getString(R.string.text_for, intro.priceText, total.duration(resources))
            } else {
                "${intro.priceText} ${intro.period.billingSuffix(resources)} · ${total.duration(resources)}"
            }
        }
    }

    /** The line under the buy button: “3 days free, then $4.99 per week”. */
    fun termsText(resources: Resources): String {
        val intro = introText(resources) ?: return billingText(resources)
        return resources.getString(R.string.then, intro, billingText(resources))
    }
}

/**
 * The plans of one offering, as the paywall lays them out.
 *
 * The paywall offers the shortest and the longest. A month that isn't among them is kept for the
 * gift: a one-time offer after the paywall closes. Which plans there are is up to RevenueCat; a
 * variant without a month borrows the gift month from `default`.
 */
class PremiumOffer private constructor(
    /** The RevenueCat offering, e.g. `default` or `ab_weekly_yearly`. */
    val offeringId: String,
    /** Every subscription of the offering, shortest first. Never empty. */
    val plans: List<PremiumPlan>,
    giftFallback: List<PremiumPlan>,
) {
    /** The paywall's plans, shortest first: one or two. */
    val paywallPlans: List<PremiumPlan> = if (plans.size <= 2) plans else listOf(plans.first(), plans.last())

    /** The month offered once after the paywall closes; `null` when the paywall already sells it. */
    val giftPlan: PremiumPlan? = (plans + giftFallback).firstOrNull { plan ->
        plan.period == PremiumPeriod.Month && paywallPlans.none { it.productId == plan.productId }
    }

    /** What the savings are measured against. */
    val lead: PremiumPlan get() = paywallPlans.first()

    /** The plan the paywall starts on: the cheapest week, the longer plan on a tie. */
    val best: PremiumPlan = paywallPlans.reduce { best, plan -> if (plan.weeklyMicros <= best.weeklyMicros) plan else best }

    val yearly: PremiumPlan? get() = plans.firstOrNull { it.period == PremiumPeriod.Year }

    fun saving(plan: PremiumPlan): Double = plan.saving(lead)

    companion object {
        fun of(offeringId: String, plans: List<PremiumPlan>, giftFallback: List<PremiumPlan> = emptyList()): PremiumOffer? =
            plans.sorted { it.period }.takeIf { it.isNotEmpty() }?.let { PremiumOffer(offeringId, it, giftFallback) }

        private inline fun List<PremiumPlan>.sorted(crossinline by: (PremiumPlan) -> PremiumPeriod) = sortedBy { by(it) }

        /** The default offering at made-up prices, for previews and the `demoPaywall` launch flag. */
        val Demo: PremiumOffer = of(
            "default",
            listOf(
                PremiumPlan("\$rc_weekly", "demo_weekly", PremiumPeriod.Week, 6_990_000, "$6.99", "USD"),
                PremiumPlan("\$rc_monthly", "demo_monthly", PremiumPeriod.Month, 12_990_000, "$12.99", "USD"),
                PremiumPlan("\$rc_annual", "demo_yearly", PremiumPeriod.Year, 39_990_000, "$39.99", "USD"),
            ),
        )!!
    }
}
