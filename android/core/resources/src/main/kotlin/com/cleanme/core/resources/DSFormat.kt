package com.cleanme.core.resources

import android.content.res.Resources
import java.text.NumberFormat
import java.time.Instant
import java.time.LocalDate
import java.time.Month
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/** Formatters in the app's language, so numbers and dates look the same everywhere. */
class DSFormat(private val resources: Resources) {
    val locale: Locale get() = resources.configuration.locales[0]

    /** "0 MB", "840 KB", "4.2 MB", "128 MB", "1.3 GB". */
    fun bytes(bytes: Long): String {
        val value = bytes.coerceAtLeast(0).toDouble()
        val text = when {
            value == 0.0 -> resources.getString(R.string.mb, number(0.0, 0))
            value < 1e6 -> resources.getString(R.string.kb, number(value / 1e3, 0))
            value < 1e9 -> (value / 1e6).let { resources.getString(R.string.mb, number(it, if (it < 10) 1 else 0)) }
            else -> (value / 1e9).let { resources.getString(R.string.gb, number(it, if (it < 10) 1 else 0)) }
        }
        // The number and its unit never part at the end of a line.
        return text.replace(' ', '\u00A0')
    }

    /** "24 MP", "8.1 MP", "0.8 MP". */
    fun megapixels(value: Double): String {
        val digits = if (value < 10 && abs(value - value.roundToInt()) > 0.05) 1 else 0
        return resources.getString(R.string.mp, number(value, digits))
    }

    fun number(value: Double, digits: Int = 0): String = NumberFormat.getNumberInstance(locale).apply {
        minimumFractionDigits = digits
        maximumFractionDigits = digits
    }.format(value)

    fun number(value: Int): String = NumberFormat.getIntegerInstance(locale).format(value)

    /** "May 14, 2023" / "14 мая 2023". */
    fun date(date: LocalDate): String = formatter("d MMMM yyyy", "dMMMMyyyy").format(date)

    /** "May 14" this year, "May 14, 2023" before. */
    fun shortDate(date: LocalDate, today: LocalDate = LocalDate.now()): String =
        (if (date.year == today.year) formatter("d MMM", "dMMM") else formatter("d MMM yyyy", "dMMMyyyy")).format(date)

    fun shortDate(millis: Long): String =
        shortDate(Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()).toLocalDate())

    /** A standalone month name, 1-based: 11 → "November". */
    fun monthName(month: Int): String = Month.of(month)
        .getDisplayName(TextStyle.FULL_STANDALONE, locale)
        .replaceFirstChar { it.titlecase(locale) }

    /** "in 5 h 12 min", "in 40 min", "in less than a minute". */
    fun countdown(to: Instant, from: Instant = Instant.now()): String {
        val minutes = ((to.toEpochMilli() - from.toEpochMilli()) / 60_000).coerceAtLeast(0).toInt()
        val h = minutes / 60
        val m = minutes % 60
        return when {
            h == 0 && m == 0 -> resources.getString(R.string.in_less_than_a_minute)
            h == 0 -> resources.getString(R.string.in_min, m)
            m == 0 -> resources.getString(R.string.in_h, h)
            else -> resources.getString(R.string.in_h_min, h, m)
        }
    }

    private fun formatter(russian: String, skeleton: String): DateTimeFormatter =
        if (locale.language == "ru") {
            DateTimeFormatter.ofPattern(russian, locale)
        } else {
            DateTimeFormatter.ofPattern(android.text.format.DateFormat.getBestDateTimePattern(locale, skeleton), locale)
        }

    companion object {
        /** "0:42", "12:05", "1:02:03". */
        fun duration(millis: Long): String {
            val total = (millis / 1000.0).roundToLong().coerceAtLeast(0)
            val h = total / 3600
            val m = total % 3600 / 60
            val s = total % 60
            return if (h > 0) "%d:%02d:%02d".format(Locale.ROOT, h, m, s) else "%d:%02d".format(Locale.ROOT, m, s)
        }

        /** Video resolution by its short side: "4K", "1080p", "720p". */
        fun resolution(shortSide: Int): String = when {
            shortSide >= 2000 -> "4K"
            shortSide >= 1400 -> "1440p"
            else -> "${shortSide}p"
        }

        /** "−46%". */
        fun reduction(share: Double): String = "−${(share * 100).roundToInt()}%"

        /** A counted phrase without its number, for words set beside a big number. */
        fun unitWord(phrase: String): String = phrase.dropWhile { !it.isLetter() }
    }
}
