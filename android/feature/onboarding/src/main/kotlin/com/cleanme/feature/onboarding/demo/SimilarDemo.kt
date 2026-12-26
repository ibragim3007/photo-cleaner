package com.cleanme.feature.onboarding.demo

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseInOut
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.resources.R
import com.cleanme.feature.onboarding.GlyphChip
import com.cleanme.feature.onboarding.SolidBadge
import kotlinx.coroutines.delay

private class Shot(val image: String, val bytes: Long, val note: Int)

private val shots = listOf(Shot("story_pug_blur", 3_100_000, R.string.demo_blurry), Shot("story_pug", 3_400_000, R.string.sharp), Shot("story_pug_dark", 4_300_000, R.string.demo_dark))

/**
 * Three near-identical shots: a quick scan picks the best one, the user may pick another, then the
 * copies go and the keeper takes the stage.
 */
@Composable
internal fun SimilarDemo(onProgress: (Float) -> Unit) {
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val format = dsFormat
    val scan = remember { Animatable(0f) }
    var isScanned by remember { mutableStateOf(false) }
    /** Starts on the sharp, well-lit one: the scan's pick. */
    var keeper by remember { mutableIntStateOf(1) }
    var isCleaned by remember { mutableStateOf(false) }
    val copies = shots.size - 1
    val freed = shots.filterIndexed { index, _ -> index != keeper }.sumOf { it.bytes }
    LaunchedEffect(Unit) {
        if (!reduceMotion) {
            delay(350)
            scan.animateTo(1f, tween(1100, easing = EaseInOut))
            haptics.play(DSHaptics.Pattern.Tap)
        }
        isScanned = true
        onProgress(0.4f)
    }
    DemoLayout(
        chip = {
            GlyphChip(
                DSGlyph.Copies, Swatch.Lagoon,
                when {
                    !isScanned -> stringResource(R.string.looking_for_similar)
                    isCleaned -> pluralStringResource(R.plurals.copies_2, copies, copies, format.bytes(freed))
                    else -> pluralStringResource(R.plurals.similar_shots, shots.size, shots.size)
                },
            )
        },
        controls = {
            AnimatedVisibility(!isCleaned, enter = fadeIn(), exit = fadeOut()) {
                DemoButton(DSGlyph.Trash, Swatch.Delete, pluralStringResource(R.plurals.delete_copies, copies, copies, format.bytes(freed)), isScanned && !isCleaned, {
                    haptics.play(DSHaptics.Pattern.Delete)
                    isCleaned = true
                    onProgress(1f)
                })
            }
        },
    ) {
        val gap = 10.dp
        val tile = minOf((maxWidth - gap * 2 - 20.dp) / 3, maxHeight * 0.75f).coerceAtLeast(0.dp)
        val big = demoCard().width
        shots.forEachIndexed { index, shot ->
            val isKeeper = index == keeper
            val isJudged = isScanned && !isCleaned
            val out by animateFloatAsState(if (isCleaned) 1f else 0f, DS.Motion.springOf(0.6f, 0.82f), label = "out")
            val judged by animateFloatAsState(if (isJudged) 1f else 0f, DS.Motion.springOf(0.45f, 0.65f), label = "judged")
            val width = if (isKeeper) tile + (big - tile) * out else tile
            val home = (tile + gap) * (index - 1)
            val x = home + ((if (isKeeper) 0.dp else tile * 0.35f * (index - keeper)) - home) * out
            val description = stringResource(R.string.shot, index + 1, stringResource(shot.note).lowercase())
            Box(
                Modifier.zIndex(if (isKeeper) 1f else 0f).offset(x = x).requiredSize(width, width * 4 / 3).graphicsLayer {
                    if (!isKeeper) {
                        alpha = (1 - out).coerceIn(0f, 1f)
                        scaleX = 1 - 0.4f * out
                        scaleY = scaleX
                    }
                }.semantics { contentDescription = description; selected = isKeeper && isScanned }.dsPressable(isJudged, 0.95f) {
                    if (keeper != index) haptics.play(DSHaptics.Pattern.Tap)
                    keeper = index
                },
            ) {
                val radius = if (isCleaned) DS.Radius.xl else DS.Radius.l
                DemoPhoto(shot.image, Modifier.fillMaxSize(), radius, isTagged = isCleaned) {
                    if (isJudged && !isKeeper) Box(Modifier.fillMaxSize().background(DS.Palette.scrim))
                    if (isJudged) PhotoTag(stringResource(shot.note), Modifier.align(Alignment.BottomCenter).padding(bottom = DS.Space.xs))
                    if (isScanned && isKeeper) Box(Modifier.fillMaxSize().border(3.dp, Swatch.Keep.fill, DS.Shape.of(radius)))
                }
                SolidBadge(
                    if (isKeeper) DSGlyph.Check else DSGlyph.Cross, if (isKeeper) Swatch.Keep else Swatch.Delete, if (isKeeper) 30.dp else 26.dp,
                    Modifier.align(Alignment.TopEnd).offset(8.dp, (-8).dp).graphicsLayer { scaleX = judged; scaleY = judged; alpha = judged.coerceIn(0f, 1f) },
                )
            }
        }
        if (scan.value > 0 && !isScanned) {
            // A line sweeping across the photos while they're compared, a tinted band behind it.
            val band = Swatch.Lagoon.soft
            val line = Swatch.Lagoon.fill
            Box(Modifier.zIndex(2f).size(tile * 3 + gap * 2, tile * 4 / 3 + 16.dp).clipToBounds().drawBehind {
                val x = (size.width + 46.dp.toPx()) * scan.value
                drawRect(band, Offset(x - 46.dp.toPx(), 0f), Size(46.dp.toPx(), size.height))
                drawRoundRect(line, Offset(x - 3.dp.toPx(), 0f), Size(3.dp.toPx(), size.height), CornerRadius(1.5.dp.toPx()))
            })
        }
    }
}
