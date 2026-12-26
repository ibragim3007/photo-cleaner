package com.cleanme.core.ui.gift

import androidx.compose.animation.core.withInfiniteAnimationFrameMillis
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import kotlin.math.sin

/** Seconds since the composable appeared, ticking with the frames. Still when animations are off. */
@Composable
fun rememberSeconds(isRunning: Boolean = true): State<Float> {
    val reduceMotion = LocalReduceMotion.current
    if (reduceMotion || !isRunning) return remember { mutableFloatStateOf(0f) }
    return produceState(0f) {
        var start = -1L
        while (true) withInfiniteAnimationFrameMillis { now ->
            if (start < 0) start = now
            value = (now - start) / 1000f
        }
    }
}

/**
 * A flat gift box with a gold ribbon and bow: solid fills only, like the app icon. [openness] lifts
 * the lid off: 0 closed, 1 flown away.
 */
@Composable
fun GiftBox(size: Dp, modifier: Modifier = Modifier, paper: Swatch = Swatch.Sunset, isGray: Boolean = false, openness: () -> Float = { 0f }) {
    val paperColor = if (isGray) Swatch.Neutral.fill else paper.fill
    val ribbon = if (isGray) Color.White.copy(alpha = 0.75f) else Swatch.Gold.fill
    Canvas(modifier.size(size)) { giftBox(paperColor, ribbon, openness()) }
}

private fun DrawScope.giftBox(paper: Color, ribbon: Color, openness: Float) {
    val s = size.width
    val middle = Offset(s / 2, s / 2)
    val band = s * 0.15f

    fun piece(center: Offset, piece: Size, radius: Float, alpha: Float) {
        val origin = center - Offset(piece.width / 2, piece.height / 2)
        val shape = Path().apply { addRoundRect(RoundRect(Rect(origin, piece), CornerRadius(radius))) }
        clipPath(shape) {
            drawRect(paper, origin, piece, alpha)
            drawRect(ribbon, Offset(center.x - band / 2, origin.y), Size(band, piece.height), alpha)
        }
    }
    piece(middle + Offset(0f, s * 0.2f), Size(s * 0.74f, s * 0.5f), s * 0.07f, 1f)

    val fade = 1 - ((openness - 0.55f).coerceAtLeast(0f) * 2.4f).coerceAtMost(1f)
    if (fade <= 0f) return
    val lid = Size(s * 0.86f, s * 0.18f)
    // A small gap between lid and box draws the seam.
    val lidCenter = middle + Offset(0f, -s * 0.165f - openness * s * 0.95f)
    rotate(-28 * openness, lidCenter + Offset(lid.width / 2, lid.height / 2)) {
        val knot = lidCenter - Offset(0f, lid.height * 0.5f + s * 0.08f)
        val loop = Size(s * 0.26f, s * 0.187f)
        for (side in floatArrayOf(-1f, 1f)) {
            translate(knot.x + side * loop.width * 0.42f - loop.width / 2, knot.y - loop.height / 2) {
                val pivot = Offset(loop.width / 2, loop.height / 2)
                rotate(18 * side, pivot) { scale(-side, 1f, pivot) { drawPath(bowLoop(loop), ribbon, fade) } }
            }
        }
        drawCircle(ribbon, s * 0.06f, knot, fade)
        piece(lidCenter, lid, s * 0.05f, fade)
    }
}

/** One loop of the bow: a teardrop lying on its side, the point at the knot. */
private fun bowLoop(size: Size) = Path().apply {
    val (w, h) = size
    moveTo(w, h / 2)
    cubicTo(w * 0.75f, -h * 0.15f, w * 0.25f, -h * 0.05f, w * 0.05f, h * 0.2f)
    cubicTo(-w * 0.08f, h * 0.45f, -w * 0.08f, h * 0.55f, w * 0.05f, h * 0.8f)
    cubicTo(w * 0.25f, h * 1.05f, w * 0.75f, h * 1.15f, w, h / 2)
    close()
}

/** A box that bobs and every few seconds wiggles to be opened. */
@Composable
fun WigglingGiftBox(size: Dp, modifier: Modifier = Modifier, bob: Dp = 4.dp, isGray: Boolean = false) {
    val time = rememberSeconds(!isGray)
    GiftBox(
        size,
        modifier.graphicsLayer {
            val t = time.value
            val cycle = t % 3f
            rotationZ = if (cycle < 0.6f) sin(cycle * 30) * 9 * (1 - cycle / 0.6f) else 0f
            translationY = sin(t * 2.05f) * bob.toPx()
            transformOrigin = TransformOrigin(0.5f, 1f)
        },
        isGray = isGray,
    )
}
