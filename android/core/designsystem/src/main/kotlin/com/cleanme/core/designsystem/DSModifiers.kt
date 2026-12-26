package com.cleanme.core.designsystem

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.floor
import kotlin.math.sin
import kotlin.math.tan
import kotlinx.coroutines.delay

/** Neutral card: flat fill and a hairline border. No shadow. */
@Composable
fun Modifier.dsSurface(radius: Dp = DS.Radius.l, fill: Color = DS.Palette.surface): Modifier {
    val shape = DS.Shape.of(radius)
    return clip(shape).background(fill).border(DS.Line.hairline, DS.Palette.hairline, shape)
}

/** Solid swatch tile. */
@Composable
fun Modifier.dsTile(swatch: Swatch, radius: Dp = DS.Radius.xl): Modifier =
    clip(DS.Shape.of(radius)).background(swatch.fill)

/** The standard flat screen ground. */
@Composable
fun Modifier.dsScreen(): Modifier = fillMaxSize().background(DS.Palette.background)

/**
 * A tap target that shrinks and fades a little under the finger. For cards, tiles and icons;
 * buttons have their own components.
 */
@Composable
fun Modifier.dsPressable(
    enabled: Boolean = true,
    pressedScale: Float = 0.97f,
    role: Role? = Role.Button,
    onClickLabel: String? = null,
    onClick: () -> Unit,
): Modifier {
    val source = remember { MutableInteractionSource() }
    val isPressed by source.collectIsPressedAsState()
    val press by animateFloatAsState(if (isPressed) 1f else 0f, DS.Motion.press(), label = "press")
    return graphicsLayer {
        val scale = 1 - (1 - pressedScale) * press
        scaleX = scale
        scaleY = scale
        alpha = 1 - 0.1f * press.coerceIn(0f, 1f)
    }.clickable(source, indication = null, enabled = enabled, role = role, onClickLabel = onClickLabel, onClick = onClick)
}

/** Fade and a slight rise on first appearance. [index] sets the order in a group. */
@Composable
fun Modifier.dsAppear(index: Int = 0): Modifier {
    // Saved, so coming back to a screen doesn't replay its entrance.
    var isVisible by rememberSaveable { mutableStateOf(false) }
    val progress = remember { Animatable(if (isVisible) 1f else 0f) }
    val reduceMotion = LocalReduceMotion.current
    LaunchedEffect(Unit) {
        if (isVisible) return@LaunchedEffect
        delay(index * DS.Motion.STAGGER.toLong())
        isVisible = true
        progress.animateTo(1f, DS.Motion.entrance())
    }
    return graphicsLayer {
        alpha = progress.value.coerceIn(0f, 1f)
        translationY = if (reduceMotion) 0f else (1 - progress.value) * 12.dp.toPx()
    }
}

/**
 * A soft band of light that sweeps across a view now and then: the one sheen the flat style allows,
 * kept for the single thing a screen wants noticed. Off when animations are off.
 */
fun Modifier.dsShimmer(
    shape: Shape,
    isActive: Boolean = true,
    sweepMs: Int = 1150,
    restMs: Int = 3200,
    strength: Float = 0.32f,
): Modifier = composed {
    if (!isActive || LocalReduceMotion.current) return@composed this
    val transition = rememberInfiniteTransition(label = "shimmer")
    val time by transition.animateFloat(
        0f, 1f,
        infiniteRepeatable(tween(sweepMs + restMs, easing = LinearEasing), RepeatMode.Restart),
        label = "shimmer",
    )
    clip(shape).drawWithContent {
        drawContent()
        val t = (time * (sweepMs + restMs) / sweepMs).coerceAtMost(1f)
        if (t >= 1f) return@drawWithContent
        val eased = t * t * (3 - 2 * t)
        val band = maxOf(size.width * 0.42f, 60.dp.toPx())
        // The tilted band is taller than its host, so its ends never show.
        val lean = size.height * tan(18f * PI.toFloat() / 180) / 2
        val travel = band + lean
        val center = -travel + (size.width + travel * 2) * eased
        clipRect {
            rotate(18f, Offset(center, size.height / 2)) {
                drawRect(
                    Brush.horizontalGradient(
                        listOf(Color.White.copy(alpha = 0f), Color.White.copy(alpha = strength), Color.White.copy(alpha = 0f)),
                        startX = center - band / 2, endX = center + band / 2,
                    ),
                    topLeft = Offset(center - band / 2, -size.height - band),
                    size = Size(band, size.height * 3 + band * 2),
                    blendMode = BlendMode.Plus,
                )
            }
        }
    }
}

/** A short horizontal “no-no” shake each time [trigger] changes. */
@Composable
fun Modifier.dsShake(trigger: Int, travel: Dp = 7.dp): Modifier {
    val shakes = remember { Animatable(0f) }
    val reduceMotion = LocalReduceMotion.current
    LaunchedEffect(trigger) {
        if (trigger == 0 || reduceMotion) return@LaunchedEffect
        shakes.snapTo(0f)
        shakes.animateTo(1f, tween(550))
    }
    return graphicsLayer {
        val phase = shakes.value - floor(shakes.value)
        // Three swings that fade out within one shake.
        translationX = travel.toPx() * sin(phase * PI.toFloat() * 6) * (1 - phase)
    }
}
