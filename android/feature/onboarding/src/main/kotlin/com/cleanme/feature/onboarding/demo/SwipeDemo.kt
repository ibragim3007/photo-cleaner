package com.cleanme.feature.onboarding.demo

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseInOut
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.resources.R
import com.cleanme.core.ui.deck.SwipeActionBadge
import com.cleanme.core.ui.deck.SwipeDeckStyle
import com.cleanme.core.ui.mode.swatch
import com.cleanme.feature.onboarding.GlyphChip
import com.cleanme.feature.onboarding.SolidBadge
import kotlin.math.abs
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private class DemoCard(val image: String, val bytes: Long)

private val cards = listOf(DemoCard("story_alley", 4_200_000), DemoCard("story_canoe", 3_600_000), DemoCard("story_pug", 2_900_000))

/**
 * A small live deck: drag the top card left to delete, right to keep, or use the buttons. Until the
 * first swipe a ghost finger nudges the card both ways to show the gesture.
 */
@Composable
internal fun SwipeDemo(onProgress: (Float) -> Unit) {
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val scope = rememberCoroutineScope()
    /** Where each card is; the thrown ones stay off the screen. */
    val offsets = remember { List(cards.size) { Animatable(Offset.Zero, Offset.VectorConverter) } }
    var swiped by remember { mutableIntStateOf(0) }
    var freed by remember { mutableLongStateOf(0L) }
    var isGone by remember { mutableStateOf(false) }
    var isTouching by remember { mutableStateOf(false) }
    var touches by remember { mutableIntStateOf(0) }
    val finger = remember { Animatable(0f) }
    var width by remember { mutableFloatStateOf(1f) }
    val threshold = maxOf(80 * LocalDensity.current.density, width * 0.34f)

    fun throwTop(direction: SwipeDirection) {
        val index = swiped
        if (index > cards.lastIndex) return
        haptics.play(if (direction == SwipeDirection.Left) DSHaptics.Pattern.SwipeDelete else DSHaptics.Pattern.SwipeKeep)
        swiped++
        if (direction == SwipeDirection.Left) freed += cards[index].bytes
        onProgress(swiped / cards.size.toFloat())
        scope.launch { finger.snapTo(0f) }
        scope.launch {
            val from = offsets[index].value
            offsets[index].animateTo(Offset((if (direction == SwipeDirection.Left) -1.8f else 1.8f) * width, from.y + 40), DS.Motion.springOf(0.42f, 0.9f))
            if (swiped == cards.size) isGone = true
        }
    }

    LaunchedEffect(swiped, touches, isTouching) {
        if (reduceMotion || swiped > 0 || isTouching) return@LaunchedEffect
        while (true) {
            delay(if (touches == 0) 900 else 2500)
            launch { finger.animateTo(1f, tween(250)) }
            delay(300)
            for (target in floatArrayOf(-0.62f, 0f, 0.62f, 0f)) {
                offsets[0].animateTo(Offset(target * threshold, 0f), tween(550, easing = EaseInOut))
                if (target != 0f) delay(300)
            }
            finger.animateTo(0f, tween(250))
            delay(2200)
        }
    }

    val top = offsets.getOrNull(swiped)
    fun progress(): Float = ((top?.value?.x ?: 0f) / threshold).coerceIn(-1f, 1f)
    val isFinished by animateFloatAsState(if (isGone) 1f else 0f, DS.Motion.springOf(0.5f, 0.85f), label = "finished")
    DemoLayout(
        chip = {
            // Just the minus: “freed” would read as if the user's own photos were gone.
            val shown by animateFloatAsState(if (freed > 0 && !isGone) 1f else 0f, DS.Motion.springOf(0.4f, 0.7f), label = "chip")
            GlyphChip(DSGlyph.ArrowDown, Swatch.Keep, "−${dsFormat.bytes(freed)}", Modifier.graphicsLayer { alpha = shown.coerceIn(0f, 1f); scaleX = 0.8f + 0.2f * shown; scaleY = scaleX })
        },
        controls = {
            Row(Modifier.graphicsLayer { alpha = 1 - isFinished }, Arrangement.spacedBy(DS.Space.xxxl)) {
                for (direction in listOf(SwipeDirection.Left, SwipeDirection.Right)) {
                    val look = SwipeDeckStyle.Photos[direction]
                    SwipeActionBadge(
                        look, 60.dp,
                        Modifier.graphicsLayer {
                            val pull = if (direction == SwipeDirection.Left) -progress() else progress()
                            scaleX = 1 + 0.18f * pull.coerceAtLeast(0f)
                            scaleY = scaleX
                        }.dsPressable(swiped < cards.size, 0.86f, onClickLabel = stringResource(look.description)) { throwTop(direction) },
                    )
                }
            }
        },
    ) {
        val card = demoCard()
        width = with(LocalDensity.current) { card.width.toPx() }.coerceAtLeast(1f)
        for (index in cards.indices.reversed()) {
            val depth = index - swiped
            Box(
                Modifier.size(card).graphicsLayer {
                    if (depth <= 0) {
                        translationX = offsets[index].value.x
                        translationY = offsets[index].value.y
                        rotationZ = offsets[index].value.x / width * 16
                        transformOrigin = TransformOrigin(0.5f, 1f)
                    } else {
                        // Cards behind move one step forward as the top one is dragged away.
                        val level = depth - abs(progress())
                        scaleX = 1 - 0.06f * level
                        scaleY = scaleX
                        translationY = -12.dp.toPx() * level
                        transformOrigin = TransformOrigin(0.5f, 0f)
                    }
                    alpha = 1 - isFinished
                }.then(
                    if (depth != 0) Modifier else Modifier.pointerInput(index) {
                        val velocity = VelocityTracker()
                        detectDragGestures(
                            onDragStart = {
                                isTouching = true
                                velocity.resetTracking()
                                scope.launch { finger.animateTo(0f, tween(200)) }
                            },
                            onDragEnd = {
                                val x = offsets[index].value.x
                                val speed = velocity.calculateVelocity().x
                                val isFlick = abs(speed) > width * 2 && (speed < 0) == (x < 0)
                                if (abs(x) >= threshold || isFlick) throwTop(if (x < 0) SwipeDirection.Left else SwipeDirection.Right)
                                else scope.launch { offsets[index].animateTo(Offset.Zero, DS.Motion.springOf(0.45f, 0.6f)) }
                                isTouching = false
                                touches++
                            },
                            onDragCancel = {
                                scope.launch { offsets[index].animateTo(Offset.Zero, DS.Motion.standard()) }
                                isTouching = false
                                touches++
                            },
                        ) { change, drag ->
                            change.consume()
                            // The card moves under the finger, so its own position doesn't tell the speed.
                            val next = offsets[index].value + Offset(drag.x, drag.y * 0.3f)
                            velocity.addPosition(change.uptimeMillis, next)
                            scope.launch { offsets[index].snapTo(next) }
                        }
                    },
                ),
            ) {
                CardFace(cards[index]) { (offsets[index].value.x / threshold).coerceIn(-1f, 1f) }
                // Cards behind are dimmed by their depth.
                val scrim = DS.Palette.scrim
                if (depth > 0) Box(Modifier.fillMaxSize().clip(DS.Shape.xl).drawBehind { drawRect(scrim, alpha = 0.6f * (depth - abs(progress())).coerceIn(0f, 1f)) })
            }
        }
        // The ghost finger rides the card.
        Box(Modifier.graphicsLayer {
            translationX = offsets[0].value.x
            translationY = card.height.toPx() * 0.34f
            alpha = if (swiped == 0) finger.value else 0f
            scaleX = 1.15f - 0.15f * finger.value
            scaleY = scaleX
        }.size(34.dp).background(Color.White, CircleShape).border(1.dp, DS.Palette.stroke, CircleShape))
        if (isGone) {
            // No “freed” here: it was only a try-out.
            Column(Modifier.graphicsLayer { alpha = isFinished.coerceIn(0f, 1f); scaleX = 0.9f + 0.1f * isFinished; scaleY = scaleX }, Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally) {
                SolidBadge(DSGlyph.Check, Swatch.Keep, 76.dp)
                Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xxs), horizontalAlignment = Alignment.CenterHorizontally) {
                    DSText(stringResource(R.string.thats_how_it_works), DS.Type.title, align = TextAlign.Center)
                    DSText(stringResource(R.string.those_were_samples_your_photos_are), DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
                }
            }
        }
    }
}

/** The photo with its size, plus the tint and stamp of the decision it's dragged toward: −1 delete, 1 keep. */
@Composable
private fun CardFace(card: DemoCard, pull: () -> Float) {
    val size = dsFormat.bytes(card.bytes)
    val description = stringResource(R.string.sample_photo, size)
    val scrim = DS.Palette.scrim
    val shape = DS.Shape.xl
    DemoPhoto(card.image, Modifier.fillMaxSize().semantics { contentDescription = description }) {
        PhotoTag(size, Modifier.align(Alignment.BottomStart).padding(DS.Space.s).graphicsLayer { alpha = 1 - abs(pull()) })
        for ((direction, sign) in listOf(SwipeDirection.Left to -1, SwipeDirection.Right to 1)) {
            val look = SwipeDeckStyle.Photos[direction]
            Box(Modifier.fillMaxSize().graphicsLayer { alpha = (pull() * sign).coerceIn(0f, 1f) }.background(scrim).border(3.dp, look.swatch.fill, shape), Alignment.Center) {
                Column(
                    Modifier.graphicsLayer {
                        val shown = (pull() * sign).coerceIn(0f, 1f)
                        scaleX = 0.55f + 0.45f * shown
                        scaleY = scaleX
                        rotationZ = sign * -14 * (1 - shown)
                    },
                    Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally,
                ) {
                    SwipeActionBadge(look, 62.dp)
                    DSText(stringResource(look.label), DS.Type.cardTitle, color = Color.White)
                    if (sign < 0) DSText("−$size", DS.Type.headline, color = Color.White.copy(alpha = 0.9f))
                }
            }
        }
    }
}
