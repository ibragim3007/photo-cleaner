package com.cleanme.feature.onboarding.library

import kotlin.random.Random

/**
 * How fast the look-through may go: not a smooth curve but the way real work looks, with quick runs,
 * moments where it hangs on something and a last hold just short of the end. Made fresh each time.
 */
internal class LoadingPace private constructor(private val points: List<Pair<Float, Float>>) {
    /** Eased between the points, so each run speeds up and settles. */
    fun progress(elapsed: Float): Float {
        if (elapsed >= points.last().first) return 1f
        val index = points.indexOfFirst { it.first > elapsed }
        if (index <= 0) return 0f
        val (fromTime, from) = points[index - 1]
        val (toTime, to) = points[index]
        val t = (elapsed - fromTime) / (toTime - fromTime)
        return from + (to - from) * t * t * (3 - 2 * t)
    }

    companion object {
        fun random(duration: Float, random: Random = Random): LoadingPace {
            fun between(a: Float, b: Float) = a + (b - a) * random.nextFloat()
            val steps = mutableListOf(0f to 0f)
            fun step(to: Float, taking: Float) {
                steps += steps.last().first + taking to to.coerceAtMost(1f)
            }
            fun reached() = steps.last().second
            // A short warm-up: the first percent comes slowly.
            step(between(0.02f, 0.05f), between(0.35f, 0.5f))
            while (reached() < 0.88f) {
                val run = between(0.07f, 0.17f)
                step(minOf(0.88f, reached() + run), run * between(2.2f, 3.4f))
                // Now and then it hangs on something, creeping a percent at most.
                if (reached() < 0.86f && random.nextFloat() < 0.45f) step(reached() + between(0f, 0.01f), between(0.25f, 0.55f))
            }
            step(between(0.93f, 0.97f), between(0.2f, 0.3f))
            step(reached() + 0.005f, between(0.35f, 0.55f))
            step(1f, between(0.15f, 0.22f))
            val scale = duration / steps.last().first
            return LoadingPace(steps.map { (time, progress) -> time * scale to progress })
        }
    }
}
