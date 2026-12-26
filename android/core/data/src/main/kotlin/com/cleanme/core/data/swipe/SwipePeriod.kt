package com.cleanme.core.data.swipe

import android.content.res.Resources
import com.cleanme.core.media.LibrarySnapshot
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.YearMonth
import java.time.ZoneId
import java.util.Locale
import kotlinx.serialization.Serializable

/**
 * Which photos the swipe deck deals: the whole library shuffled, only the screenshots, a recent
 * stretch, or one calendar month (all but the first newest first).
 */
@Serializable
sealed interface SwipePeriod {
    @Serializable
    data object All : SwipePeriod

    @Serializable
    data object Screenshots : SwipePeriod

    /** Older than a week: the fresh ones may still be needed. Home's suggestion opens it. */
    @Serializable
    data object OldScreenshots : SwipePeriod

    @Serializable
    data object LastWeek : SwipePeriod

    @Serializable
    data object LastMonth : SwipePeriod

    @Serializable
    data class Month(val year: Int, val month: Int) : SwipePeriod {
        internal val id: Int get() = year * 100 + month
    }

    val isScreenshots: Boolean get() = this == Screenshots || this == OldScreenshots

    /** Dated periods are a Premium feature; the whole library and screenshots are open to everyone. */
    val requiresPremium: Boolean get() = this is LastWeek || this is LastMonth || this is Month

    /** Moments the period covers; `null` for the whole library and for screenshots of any date. */
    fun interval(now: LocalDateTime, zone: ZoneId): LongRange? {
        fun millis(date: LocalDateTime) = date.atZone(zone).toInstant().toEpochMilli()
        return when (this) {
            All, Screenshots -> null
            OldScreenshots -> 0 until millis(now.minusDays(OLD_SCREENSHOT_DAYS))
            LastWeek -> millis(now.minusDays(7))..millis(now)
            LastMonth -> millis(now.minusDays(30))..millis(now)
            is Month -> YearMonth.of(year, month).let { millis(it.atDay(1).atStartOfDay()) until millis(it.plusMonths(1).atDay(1).atStartOfDay()) }
        }
    }

    fun matches(item: MediaItem, interval: LongRange?): Boolean =
        (!isScreenshots || item.isScreenshot) && (interval == null || item.takenAt in interval)

    /** “All Photos”, “Last 7 Days”, “November 2026”. */
    fun title(resources: Resources): String = when (this) {
        All -> resources.getString(R.string.all_photos)
        Screenshots -> resources.getString(R.string.screenshots_3)
        OldScreenshots -> resources.getString(R.string.old_screenshots_2)
        LastWeek -> resources.getString(R.string.last_7_days)
        LastMonth -> resources.getString(R.string.last_30_days)
        is Month -> "${DSFormat(resources).monthName(month)} $year"
    }

    /** Fits the toolbar pill: “Week”, “November”, “November ’24”. */
    fun shortTitle(resources: Resources): String = when (this) {
        LastWeek -> resources.getString(R.string.week)
        LastMonth -> resources.getString(R.string.month)
        is Month -> DSFormat(resources).monthName(month) +
            if (year == LocalDate.now().year) "" else " ’%02d".format(Locale.ROOT, year % 100)
        else -> title(resources)
    }

    fun finishedMessage(resources: Resources): String = when (this) {
        All -> resources.getString(R.string.youve_gone_through_all_your_photos)
        Screenshots -> resources.getString(R.string.all_your_screenshots_are_sorted)
        OldScreenshots -> resources.getString(R.string.all_your_old_screenshots_are_sorted)
        LastWeek -> resources.getString(R.string.photos_from_the_last_7_days)
        LastMonth -> resources.getString(R.string.photos_from_the_last_30_days)
        is Month -> resources.getString(R.string.is_all_sorted, title(resources))
    }

    companion object {
        const val OLD_SCREENSHOT_DAYS = 7L

        /** Made on demand: a list kept here would be filled before the objects in it exist. */
        val Quick: List<SwipePeriod> get() = listOf(All, Screenshots, LastWeek, LastMonth)
    }
}

/** How much of a period is still waiting to be swiped. */
data class SwipePeriodStats(
    val total: Int = 0,
    /** Not kept and not queued yet. */
    val remaining: Int = 0,
    /** Newest photo still waiting (or just the newest one): the period's cover. */
    val cover: MediaItem? = null,
) {
    val reviewedShare: Float get() = if (total == 0) 0f else (total - remaining).toFloat() / total
    val isDone: Boolean get() = total > 0 && remaining == 0
}

/** Photo counts for the quick periods and every month that has photos. */
data class SwipePeriodCatalog(
    val quick: Map<SwipePeriod, SwipePeriodStats>,
    /** Newest month first. */
    val months: List<Pair<SwipePeriod.Month, SwipePeriodStats>>,
) {
    val years: List<Pair<Int, List<Pair<SwipePeriod.Month, SwipePeriodStats>>>>
        get() = months.groupBy { it.first.year }.toList()

    fun stats(period: SwipePeriod): SwipePeriodStats? = quick[period] ?: months.firstOrNull { it.first == period }?.second

    /**
     * What to offer once [period] is sorted: the next month on the calendar that still has photos
     * waiting (an older one if every later month is done). After a recent stretch: the latest 30
     * days, then the newest unfinished month.
     */
    fun next(period: SwipePeriod): SwipePeriod? {
        val open = months.filter { it.second.remaining > 0 && it.first != period }.map { it.first }
        return when (period) {
            SwipePeriod.All -> null
            SwipePeriod.LastWeek ->
                if ((quick[SwipePeriod.LastMonth]?.remaining ?: 0) > 0) SwipePeriod.LastMonth else open.firstOrNull()
            is SwipePeriod.Month -> open.lastOrNull { it.id > period.id } ?: open.firstOrNull { it.id < period.id }
            else -> open.firstOrNull()
        }
    }

    companion object {
        /** One pass over the library, newest first. [handled] are photos already kept or queued. */
        fun build(snapshot: LibrarySnapshot, handled: Set<Long>, now: LocalDateTime, zone: ZoneId): SwipePeriodCatalog {
            fun stats(items: List<MediaItem>): SwipePeriodStats {
                val waiting = items.filter { it.id !in handled }
                return SwipePeriodStats(items.size, waiting.size, waiting.firstOrNull() ?: items.firstOrNull())
            }
            val photos = snapshot.photos
            val quick = (SwipePeriod.Quick + SwipePeriod.OldScreenshots).associateWith { period ->
                val interval = period.interval(now, zone)
                stats(photos.filter { period.matches(it, interval) })
            }
            val months = photos.groupBy { YearMonth.from(Instant.ofEpochMilli(it.takenAt).atZone(zone)) }
                .toSortedMap(reverseOrder())
                .map { (month, items) -> SwipePeriod.Month(month.year, month.monthValue) to stats(items) }
            return SwipePeriodCatalog(quick, months)
        }
    }
}
