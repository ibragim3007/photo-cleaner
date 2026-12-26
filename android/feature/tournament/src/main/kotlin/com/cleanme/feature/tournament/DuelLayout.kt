package com.cleanme.feature.tournament

import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.ui.geometry.Size

/**
 * How two photos share the screen: one above the other or side by side, whichever shows the smaller
 * of them bigger. Photos are never cropped: the whole shot is judged.
 */
data class DuelLayout(val isStacked: Boolean, val first: Size, val second: Size) {
    companion object {
        /** [first] and [second] are width-to-height ratios. */
        fun of(area: Size, first: Float, second: Float, spacing: Float): DuelLayout {
            val a = first.coerceAtLeast(0.05f)
            val b = second.coerceAtLeast(0.05f)
            val (h1, h2) = share((area.height - spacing).coerceAtLeast(1f), area.width / a, area.width / b)
            val stacked = Size(h1 * a, h1) to Size(h2 * b, h2)
            val (w1, w2) = share((area.width - spacing).coerceAtLeast(1f), area.height * a, area.height * b)
            val beside = Size(w1, w1 / a) to Size(w2, w2 / b)
            fun smaller(pair: Pair<Size, Size>) = minOf(pair.first.width * pair.first.height, pair.second.width * pair.second.height)
            val isStacked = smaller(stacked) >= smaller(beside)
            val chosen = if (isStacked) stacked else beside
            return DuelLayout(isStacked, chosen.first, chosen.second)
        }

        /** Halves, unless one needs less: then the other gets what's left. */
        private fun share(total: Float, a: Float, b: Float): Pair<Float, Float> {
            val half = total / 2
            return when {
                a + b <= total -> a to b
                a < half -> a to total - a
                b < half -> total - b to b
                else -> half to half
            }
        }
    }
}
