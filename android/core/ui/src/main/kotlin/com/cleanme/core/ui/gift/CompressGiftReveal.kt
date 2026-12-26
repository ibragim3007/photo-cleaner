package com.cleanme.core.ui.gift

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.data.swipe.CompressGift
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import kotlin.math.sin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Opening the swipe bar's prize: the box shakes ever harder over turning rays, bursts in confetti,
 * and the compressions pop out of it one by one. They're already on the balance when this shows.
 */
@Composable
fun CompressGiftReveal(onCompress: () -> Unit, onClose: () -> Unit) {
    val count = CompressGift.SIZE
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val time = rememberSeconds()
    val box = remember { Animatable(0.3f) }
    val tilt = remember { Animatable(0f) }
    val openness = remember { Animatable(0f) }
    val glow = remember { Animatable(0f) }
    val ring = remember { Animatable(0f) }
    val gone = remember { Animatable(0f) }
    val tiles = remember { List(count) { Animatable(0f) } }
    var burstAt by remember { mutableStateOf<Float?>(null) }
    var showsDetails by remember { mutableStateOf(false) }
    val details by animateFloatAsState(if (showsDetails) 1f else 0f, DS.Motion.springOf(0.5f, 0.85f), label = "details")

    LaunchedEffect(Unit) {
        if (reduceMotion) {
            gone.snapTo(1f)
            tiles.forEach { it.snapTo(1f) }
            showsDetails = true
            haptics.play(DSHaptics.Pattern.Save)
            return@LaunchedEffect
        }
        haptics.play(script(count))
        launch { box.animateTo(1f, DS.Motion.springOf(0.5f, 0.62f)) }
        delay(550)
        // Anticipation: the light gathers, the shakes grow.
        launch { glow.animateTo(1f, tween(1000)) }
        SHAKES.forEachIndexed { index, angle ->
            launch { box.animateTo(0.96f + index * 0.016f, tween(75)) }
            tilt.animateTo(angle, tween(if (index < 5) 100 else 80))
        }
        burstAt = time.value
        launch { tilt.animateTo(0f, DS.Motion.springOf(0.3f, 0.55f)) }
        launch { openness.animateTo(1f, DS.Motion.springOf(0.5f, 0.6f)) }
        launch { ring.animateTo(1f, tween(750)) }
        launch { glow.animateTo(0.4f, tween(1200)) }
        delay(140)
        for (tile in tiles) {
            launch { tile.animateTo(1f, DS.Motion.springOf(0.45f, 0.6f)) }
            delay(160)
        }
        delay(300)
        // The empty box steps aside; the words land.
        launch { gone.animateTo(1f, DS.Motion.springOf(0.5f, 0.8f)) }
        launch { glow.animateTo(0f, tween(500)) }
        delay(200)
        showsDetails = true
    }
    DisposableEffect(Unit) { onDispose { haptics.stop() } }

    val gold = Swatch.Gold.fill
    val ground = DS.Palette.background
    Box(Modifier.fillMaxSize().background(ground)) {
        Column(
            Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.l),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.weight(1f))
            Box(Modifier.fillMaxWidth().height(300.dp), Alignment.Center) {
                GiftHalo(time, { glow.value }, Modifier.size(340.dp))
                GiftBox(
                    190.dp,
                    Modifier.graphicsLayer {
                        val scale = box.value * (1 - 0.5f * gone.value)
                        scaleX = scale
                        scaleY = scale
                        rotationZ = tilt.value
                        translationY = 40.dp.toPx() * gone.value + if (openness.value == 0f) sin(time.value * 1.9f) * 5.dp.toPx() else 0f
                        alpha = (1 - gone.value).coerceIn(0f, 1f)
                        transformOrigin = TransformOrigin(0.5f, 1f)
                    },
                    paper = Swatch.Grape,
                ) { openness.value }
                tiles.forEachIndexed { index, tile ->
                    val (x, y, angle) = SPOTS[index % SPOTS.size]
                    Box(
                        Modifier.graphicsLayer {
                            val p = tile.value
                            val float = if (showsDetails) sin(time.value * 1.6f + index * 1.3f) * 5 else 0f
                            translationX = x * density * p
                            translationY = (28 * (1 - p) + (y + float) * p) * density
                            scaleX = 0.3f + 0.7f * p
                            scaleY = scaleX
                            rotationZ = angle * p
                            alpha = p.coerceIn(0f, 1f)
                        }.background(ground, DS.Shape.of(DS.Radius.l + 4.dp)).padding(4.dp)
                            .background(Swatch.Grape.fill, DS.Shape.l).size(78.dp),
                        Alignment.Center,
                    ) { DSIcon(DSGlyph.Squeeze, size = 36.dp, weight = 0.1f, color = Swatch.Grape.onFill) }
                }
                Canvas(Modifier.size(130.dp)) {
                    val r = ring.value
                    if (r > 0f && r < 1f) drawCircle(gold, size.width / 2 * (0.4f + 2.8f * r), style = Stroke((10 - 9 * r) * density), alpha = 0.9f * (1 - r))
                }
            }
            Column(
                Modifier.padding(top = DS.Space.l).graphicsLayer { alpha = details; translationY = (1 - details) * 16.dp.toPx() },
                Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally,
            ) {
                DSText(pluralStringResource(R.plurals.compressions, count, count), DS.Type.display, align = TextAlign.Center)
                DSText(
                    stringResource(R.string.a_gift_for_todays_cleanup_compress, count),
                    DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center,
                )
            }
            Spacer(Modifier.weight(1f))
            Column(Modifier.graphicsLayer { alpha = details; translationY = (1 - details) * 24.dp.toPx() }) {
                DSPrimaryButton(stringResource(R.string.go_to_video_compression), {
                    haptics.play(DSHaptics.Pattern.Tap)
                    onCompress()
                }, swatch = Swatch.Grape, icon = DSGlyph.Squeeze)
                DSPlainButton(stringResource(R.string.later), {
                    haptics.play(DSHaptics.Pattern.Tap)
                    onClose()
                }, ink = DS.Palette.textSecondary)
            }
        }
        ConfettiBurst({ burstAt?.let { time.value - it } })
        if (showsDetails) {
            DSIconButton(
                DSGlyph.Cross, stringResource(R.string.close), onClose,
                Modifier.align(Alignment.TopEnd).statusBarsPadding().padding(DS.Space.xs),
                size = 36.dp, ground = DS.Palette.surfaceMuted, ink = DS.Palette.textSecondary,
            )
        }
    }
}

private val SHAKES = listOf(-4f, 4f, -6f, 6f, -9f, 9f, -12f, 12f, -15f, 15f)

/** Where each tile lands around the box's middle, and its tilt. */
private val SPOTS = listOf(Triple(-96f, 10f, -10f), Triple(0f, -22f, 0f), Triple(96f, 10f, 10f))

private fun script(tiles: Int): List<DSHaptics.Beat> = buildList {
    add(DSHaptics.Beat(50, 0.5f))
    var time = 550
    for (index in SHAKES.indices) {
        add(DSHaptics.Beat(time, 0.3f + index * 0.06f))
        time += if (index < 5) 100 else 80
    }
    add(DSHaptics.Beat(time, 1f, 60))
    time += 140
    repeat(tiles) {
        add(DSHaptics.Beat(time, 0.7f))
        time += 160
    }
    add(DSHaptics.Beat(time + 500, 0.5f))
}
