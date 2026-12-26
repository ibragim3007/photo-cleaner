package com.cleanme.core.ui.showcase

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.designsystem.illustration.DSSparkle
import com.cleanme.core.ui.gift.rememberSeconds
import kotlin.math.PI
import kotlin.math.sin
import kotlinx.coroutines.delay

/**
 * “Great job”: a thumbs-up with two small sparkles, straight on the screen's background. It rises
 * into place, then gives a small nod now and then.
 */
@Composable
fun CheerIllustration(modifier: Modifier = Modifier, size: Dp = 148.dp) {
    val reduceMotion = LocalReduceMotion.current
    val time = rememberSeconds()
    val shown = remember { Animatable(if (reduceMotion) 1f else 0f) }
    LaunchedEffect(Unit) {
        delay(180)
        shown.animateTo(1f, DS.Motion.springOf(0.5f, 0.7f))
    }
    val color = DS.Palette.accent
    Box(modifier.size(size), Alignment.Center) {
        DSIcon(
            DSGlyph.ThumbUpFill,
            Modifier.graphicsLayer {
                val cycle = time.value % 3
                val nod = if (cycle < 0.5f) -sin(cycle / 0.5f * PI.toFloat()) * 7 else 0f
                rotationZ = -18 * (1 - shown.value) + nod * shown.value
                translationY = size.toPx() * 0.08f * (1 - shown.value)
                alpha = shown.value.coerceIn(0f, 1f)
                transformOrigin = TransformOrigin(0f, 1f)
            },
            size * 0.62f, color = color,
        )
        listOf(Triple(0.14f, 0.36f, -0.34f), Triple(0.08f, 0.46f, -0.18f)).forEachIndexed { index, (side, x, y) ->
            DSSparkle(
                size * side,
                Modifier.graphicsLayer {
                    translationX = size.toPx() * x
                    translationY = size.toPx() * y
                    // They breathe, each on its own beat.
                    val wave = (sin((time.value / 1.6f + index * 0.45f) * 2 * PI.toFloat()) + 1) / 2
                    scaleX = shown.value * (0.75f + 0.25f * wave)
                    scaleY = scaleX
                    alpha = shown.value.coerceIn(0f, 1f)
                },
                color,
            )
        }
    }
}
