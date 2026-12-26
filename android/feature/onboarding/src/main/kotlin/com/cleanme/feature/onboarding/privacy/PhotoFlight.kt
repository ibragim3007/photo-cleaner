package com.cleanme.feature.onboarding.privacy

import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.feature.onboarding.intro.smoothstep
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin

/**
 * A photo that tries to leave the phone: it jumps out of the drawn gallery, flies to the edge of the
 * real screen, squashes against it and comes back. A function of time, so the picture and the haptic
 * track stay in step. All points are in the drawn phone's own coordinates.
 */
internal class PhotoFlight(val tile: Int, private val home: Offset, targets: List<Target>, screen: Rect, private val side: Float) {
    enum class Edge(val x: Int, val y: Int) { Left(-1, 0), Right(1, 0), Top(0, -1), Bottom(0, 1) }

    /** Where it bumps: a side of the screen and how far along it, 0…1. */
    data class Target(val edge: Edge, val along: Float)
    class Hit(val edge: Edge, val contact: Offset, val center: Offset, val angle: Float, val time: Float)
    class Pose(val center: Offset, val angle: Float = 0f, /** 0: its size in the gallery, 1: full size in the air. */ val growth: Float = 1f, val stretchX: Float = 1f, val stretchY: Float = 1f)

    val hits: List<Hit>
    val duration: Float
    private val legs: List<Float>

    init {
        var clock = LIFT
        var from = home
        val unit = side / 62
        val legs = mutableListOf<Float>()
        hits = targets.mapIndexed { index, target ->
            val angle = if (index % 2 == 0) 13f else -10f
            val radians = angle * PI.toFloat() / 180
            // Half of the tilted photo's bounding box: it touches the edge with its corner.
            val reach = side / 2 * (abs(cos(radians)) + abs(sin(radians)))
            val contact = when (target.edge) {
                Edge.Left -> Offset(screen.left, screen.top + screen.height * target.along)
                Edge.Right -> Offset(screen.right, screen.top + screen.height * target.along)
                Edge.Top -> Offset(screen.left + screen.width * target.along, screen.top)
                Edge.Bottom -> Offset(screen.left + screen.width * target.along, screen.bottom)
            }
            val center = contact - Offset(target.edge.x * reach, target.edge.y * reach)
            val leg = maxOf(0.28f, (center - from).getDistance() / unit / 1000)
            clock += leg
            legs += leg
            Hit(target.edge, contact, center, angle, clock).also { clock += PRESS; from = center }
        }
        val back = maxOf(0.5f, (home - from).getDistance() / unit / 620)
        legs += back
        this.legs = legs
        duration = clock + back
    }

    fun pose(time: Float): Pose {
        if (time <= 0) return Pose(home, growth = 0f)
        if (time < LIFT) {
            // Leans back a little before it jumps.
            val u = time / LIFT
            val way = hits.first().center - home
            val lean = 0.08f * side * sin(PI.toFloat() * u) / way.getDistance().coerceAtLeast(1f)
            return Pose(home - way * lean, growth = 1 - (1 - u) * (1 - u))
        }
        var t = time - LIFT
        legs.forEachIndexed { index, leg ->
            val isLast = index == hits.size
            val from = if (index == 0) home else hits[index - 1].center
            val to = if (isLast) home else hits[index].center
            if (t < leg) {
                val u = t / leg
                // Picks up speed on the way out, brakes on the way home, never slows before a hit.
                val e = if (index == 0) u.pow(1.5f) else if (isLast) 1 - (1 - u).pow(2.2f) else u
                val startAngle = if (index == 0) 0f else hits[index - 1].angle
                val endAngle = if (isLast) 0f else hits[index].angle
                // A slight arc, so the way back isn't the way out.
                val bow = if (index == 0 || isLast) 0.09f * sin(PI.toFloat() * e) else 0f
                return Pose(
                    Offset(from.x + (to.x - from.x) * e - (to.y - from.y) * bow, from.y + (to.y - from.y) * e + (to.x - from.x) * bow),
                    startAngle + (endAngle - startAngle) * e, if (isLast) 1 - smoothstep(0.35f, 1f, u) else 1f,
                )
            }
            t -= leg
            if (isLast) return@forEachIndexed
            if (t < PRESS) {
                val hit = hits[index]
                val force = sin(PI.toFloat() * t / PRESS)
                val across = 1 - 0.4f * force
                val along = 1 + 0.2f * force
                // Stays glued to the edge while it's flattened.
                val push = (hit.contact - hit.center).getDistance().coerceAtMost(side) * (1 - across) * 0.7f
                val isSide = hit.edge.x != 0
                return Pose(hit.center + Offset(hit.edge.x * push, hit.edge.y * push), hit.angle, 1f, if (isSide) across else along, if (isSide) along else across)
            }
            t -= PRESS
        }
        return Pose(home, growth = 0f)
    }

    /** A knock on glass at every hit, and a faint tick as the photo drops back into its place. */
    val beats: List<DSHaptics.Beat>
        get() = hits.flatMapIndexed { index, hit ->
            val strength = if (index == 0) 1f else 0.8f
            val at = (hit.time * 1000).toInt()
            listOf(DSHaptics.Beat(at, strength, 20), DSHaptics.Beat(at + 100, 0.4f * strength))
        } + DSHaptics.Beat((duration * 1000).toInt() - 60, 0.28f)

    companion object {
        /** How long an edge stays lit after a hit. */
        const val FLASH = 0.5f
        private const val LIFT = 0.2f
        private const val PRESS = 0.11f

        /** The flights in the order they're shown, over and over. */
        val program: List<Pair<Int, List<Target>>> = listOf(
            3 to listOf(Target(Edge.Left, 0.5f)),
            8 to listOf(Target(Edge.Right, 0.62f)),
            1 to listOf(Target(Edge.Top, 0.8f), Target(Edge.Right, 0.3f)),
            12 to listOf(Target(Edge.Bottom, 0.24f), Target(Edge.Left, 0.74f)),
            5 to listOf(Target(Edge.Right, 0.44f)),
            0 to listOf(Target(Edge.Top, 0.18f), Target(Edge.Left, 0.36f)),
            13 to listOf(Target(Edge.Bottom, 0.72f)),
        )
    }
}
