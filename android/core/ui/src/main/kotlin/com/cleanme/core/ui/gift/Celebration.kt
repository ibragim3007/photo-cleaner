package com.cleanme.core.ui.gift

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.illustration.sparklePath
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin
import kotlin.random.Random

private class Confetto(random: Random) {
    val angle = random.nextFloat() * 2 * PI.toFloat()
    val speed = 260 + random.nextFloat() * 620
    val color = random.nextInt(5)
    val width = 6 + random.nextFloat() * 5
    val height = 9 + random.nextFloat() * 7
    val spin = (random.nextFloat() - 0.5f) * 900
    val flutter = 5 + random.nextFloat() * 8
    val isRound = random.nextInt(4) == 0
}

/** Flat confetti thrown from the center [seconds] ago. Nothing is drawn before it starts. */
@Composable
fun ConfettiBurst(seconds: () -> Float?, modifier: Modifier = Modifier, count: Int = 60) {
    val pieces = remember { Random(7).let { random -> List(count) { Confetto(random) } } }
    val colors = listOf(Swatch.Gold.fill, Swatch.Sunset.fill, Swatch.Ocean.fill, Swatch.Keep.fill, Swatch.Grape.fill)
    Canvas(modifier.fillMaxSize()) {
        val t = seconds() ?: return@Canvas
        if (t !in 0f..3.2f) return@Canvas
        // Air slows the pieces down while gravity takes over.
        val drag = (1 - exp(-2.6f * t)) / 2.6f
        for (piece in pieces) {
            val at = center + Offset(cos(piece.angle), sin(piece.angle)) * (piece.speed * density * drag) + Offset(0f, 230 * density * t * t)
            val alpha = ((3.2f - t) / 0.9f).coerceIn(0f, 1f)
            val w = piece.width * density * (0.25f + 0.75f * abs(cos(t * piece.flutter)))
            rotate(piece.spin * t, at) {
                if (piece.isRound) {
                    drawCircle(colors[piece.color], w / 2, at, alpha)
                } else {
                    drawRoundRect(colors[piece.color], at - Offset(w / 2, piece.height * density / 2), Size(w, piece.height * density), CornerRadius(2 * density), alpha = alpha)
                }
            }
        }
    }
}

/** Rays turning slowly, two flat discs and a few twinkles behind a gift; [glow] brightens them. */
@Composable
fun GiftHalo(time: State<Float>, glow: () -> Float, modifier: Modifier = Modifier, swatch: Swatch = Swatch.Gold) {
    val soft = swatch.soft
    val solid = swatch.fill
    Canvas(modifier) {
        val t = time.value
        val g = glow()
        rays(soft, 260.dp.toPx() * (1 + g * 0.25f), t * 7 + g * 120)
        drawCircle(soft, 140.dp.toPx() * (1 + g * 0.18f + sin(t * 1.4f) * 0.025f))
        drawCircle(soft, 95.dp.toPx() * (1 + g * 0.3f))
        for ((x, y, side, speed) in TWINKLES) {
            val pulse = (sin(t * speed + x) + 1) / 2
            val s = side * density * (0.55f + pulse * 0.45f)
            translate(center.x + x * density * (1 + g * 0.3f) - s / 2, center.y + y * density * (1 + g * 0.3f) - s / 2) {
                drawPath(sparklePath(Size(s, s)), solid, 0.25f + pulse * 0.75f)
            }
        }
    }
}

private val TWINKLES = listOf(
    listOf(-128f, -92f, 18f, 2.1f), listOf(134f, -60f, 13f, 2.7f), listOf(-150f, 54f, 11f, 3.1f),
    listOf(118f, 104f, 16f, 2.4f), listOf(22f, -140f, 10f, 3.4f),
)

private fun DrawScope.rays(color: Color, radius: Float, turn: Float) {
    val count = 14
    rotate(turn) {
        for (i in 0 until count) {
            val a = i * 2 * PI.toFloat() / count
            val half = PI.toFloat() / count / 2
            val ray = Path().apply {
                moveTo(center.x, center.y)
                lineTo(center.x + cos(a - half) * radius, center.y + sin(a - half) * radius)
                lineTo(center.x + cos(a + half) * radius, center.y + sin(a + half) * radius)
                close()
            }
            drawPath(ray, androidx.compose.ui.graphics.Brush.radialGradient(0.15f to color, 0.6f to color.copy(alpha = color.alpha * 0.5f), 1f to color.copy(alpha = 0f), center = center, radius = radius))
        }
    }
}
