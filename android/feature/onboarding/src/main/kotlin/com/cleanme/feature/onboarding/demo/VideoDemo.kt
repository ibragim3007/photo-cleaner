package com.cleanme.feature.onboarding.demo

import android.annotation.SuppressLint
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseInOut
import androidx.compose.animation.core.EaseOut
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import com.cleanme.core.ui.compare.CompareDivider
import com.cleanme.core.ui.compare.CompareTag
import com.cleanme.core.ui.video.VideoSurface
import com.cleanme.core.ui.video.rememberVideoPlayer
import com.cleanme.feature.onboarding.GlyphChip
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val BEFORE = 1_600_000_000L
private const val AFTER = 380_000_000L
private const val SAMPLE = "story_waterfall"

private enum class Phase { Idle, Squeezing, Done }

/**
 * One heavy video: “Compress” squeezes it and the size rolls down; then a before and after card lets
 * the user drag the divider and see that the picture stayed the same.
 */
@Composable
internal fun VideoDemo(onProgress: (Float) -> Unit) {
    val haptics = LocalHaptics.current
    val format = dsFormat
    val swatch = Swatch.Ocean
    var phase by remember { mutableStateOf(Phase.Idle) }
    /** Nothing loads until play is first tapped. */
    var isStarted by remember { mutableStateOf(false) }
    var isPlaying by remember { mutableStateOf(false) }
    val squeeze = remember { Animatable(0f) }
    val bytes = remember { Animatable(BEFORE.toFloat()) }
    LaunchedEffect(phase) {
        if (phase != Phase.Squeezing) return@LaunchedEffect
        launch { bytes.animateTo(AFTER.toFloat(), tween(1300, easing = EaseOut)) }
        squeeze.animateTo(1f, tween(450, easing = EaseInOut))
        squeeze.animateTo(0f, DS.Motion.springOf(0.45f, 0.6f))
        delay(400)
        haptics.play(DSHaptics.Pattern.Save)
        phase = Phase.Done
        onProgress(1f)
    }
    DemoLayout(
        chip = {
            AnimatedVisibility(phase == Phase.Done, enter = fadeIn() + scaleIn(initialScale = 0.8f), exit = fadeOut()) {
                GlyphChip(DSGlyph.ArrowDown, Swatch.Keep, stringResource(R.string.size_2, ((BEFORE - AFTER) * 100.0 / BEFORE).roundToInt()))
            }
        },
        controls = {
            AnimatedVisibility(phase != Phase.Done, enter = fadeIn(), exit = fadeOut()) {
                DemoButton(DSGlyph.Squeeze, swatch, stringResource(R.string.compress_2), phase == Phase.Idle, {
                    haptics.play(DSHaptics.Pattern.Tap)
                    isPlaying = false
                    phase = Phase.Squeezing
                }, 600)
            }
        },
    ) {
        val card = demoCard()
        AnimatedContent(phase == Phase.Done, label = "phase", transitionSpec = { fadeIn(tween(300)) + scaleIn(tween(300), 0.96f) togetherWith fadeOut(tween(300)) }) { isDone ->
            if (isDone) BeforeAfter(Modifier.size(card)) else {
                val description = stringResource(R.string.sample_video, "2:47", format.bytes(BEFORE))
                DemoPhoto(
                    SAMPLE,
                    Modifier.size(card).graphicsLayer { scaleX = 1 - 0.08f * squeeze.value; scaleY = scaleX }.semantics { contentDescription = description }
                        .clickable(null, null, phase == Phase.Idle) { isStarted = true; isPlaying = !isPlaying },
                ) {
                    var position by remember { mutableFloatStateOf(0.3f) }
                    if (isStarted) DemoClip(isPlaying) { position = it }
                    PhotoTag("2:47", Modifier.align(Alignment.TopEnd).padding(DS.Space.s))
                    PhotoTag(format.bytes(bytes.value.toLong()), Modifier.align(Alignment.BottomCenter).padding(bottom = DS.Space.xl))
                    val track = DS.Palette.scrim
                    Box(Modifier.align(Alignment.BottomCenter).padding(DS.Space.s).fillMaxWidth().height(3.dp).drawBehind {
                        val corner = CornerRadius(size.height / 2)
                        drawRoundRect(track, cornerRadius = corner)
                        drawRoundRect(Color.White, size = Size(size.width * position, size.height), cornerRadius = corner)
                    })
                    AnimatedVisibility(!isPlaying, Modifier.align(Alignment.Center), fadeIn(), fadeOut()) {
                        Box(Modifier.size(52.dp).background(DS.Palette.scrim, CircleShape), Alignment.Center) { DSIcon(DSGlyph.PlayFill, size = 20.dp, color = Color.White) }
                    }
                }
            }
        }
        // The four corner marks of a viewfinder: the squeeze.
        val color = swatch.fill
        Canvas(Modifier.requiredSize(card.width + 28.dp, card.height + 28.dp).graphicsLayer { alpha = squeeze.value.coerceIn(0f, 1f) }) {
            val inset = 22.dp.toPx() * squeeze.value
            val arm = 26.dp.toPx()
            val path = Path()
            for ((x, dx) in listOf(inset to 1, size.width - inset to -1)) for ((y, dy) in listOf(inset to 1, size.height - inset to -1)) {
                path.moveTo(x + dx * arm, y)
                path.lineTo(x, y)
                path.lineTo(x, y + dy * arm)
            }
            drawPath(path, color, style = Stroke(4.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}

/** The bundled clip, looped and muted, over its poster. */
@Composable
private fun DemoClip(isPlaying: Boolean, onProgress: (Float) -> Unit) {
    val context = LocalContext.current
    val uri = remember {
        @SuppressLint("DiscouragedApi")
        val id = context.resources.getIdentifier(SAMPLE, "raw", context.packageName)
        "android.resource://${context.packageName}/$id".toUri()
    }
    val player = rememberVideoPlayer(uri, isPlaying, isMuted = true)
    LaunchedEffect(player.progress) { if (player.isReady) onProgress(player.progress) }
    VideoSurface(player, Modifier.fillMaxSize().graphicsLayer { alpha = if (player.isReady) 1f else 0f }, ContentScale.Crop)
}

/** Both halves are the same picture: that's the point. */
@Composable
private fun BeforeAfter(modifier: Modifier) {
    val haptics = LocalHaptics.current
    var split by remember { mutableFloatStateOf(0.5f) }
    DemoPhoto(
        SAMPLE,
        modifier.pointerInput(Unit) {
            detectHorizontalDragGestures(onDragStart = { haptics.play(DSHaptics.Pattern.Tap) }) { change, _ ->
                change.consume()
                split = (change.position.x / size.width).coerceIn(0.04f, 0.96f)
            }
        },
        isTagged = false,
    ) {
        CompareDivider(split)
        CompareTag(stringResource(R.string.before), dsFormat.bytes(BEFORE), isAccent = false, Modifier.align(Alignment.TopStart).alpha(if (split > 0.18f) 1f else 0f))
        CompareTag(stringResource(R.string.after), dsFormat.bytes(AFTER), isAccent = true, Modifier.align(Alignment.TopEnd).alpha(if (split < 0.82f) 1f else 0f))
    }
}
