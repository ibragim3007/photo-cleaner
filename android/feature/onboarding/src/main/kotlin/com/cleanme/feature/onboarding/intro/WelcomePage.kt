package com.cleanme.feature.onboarding.intro

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.resources.R
import com.cleanme.feature.onboarding.PageFooter
import kotlinx.coroutines.delay

/** The intro plays once per launch; coming back to the page shows it settled. */
private var introPlayed = false

/**
 * What the app is, in one line, opened by the launch intro. It plays big in the middle, then the box
 * glides into its place and the copy rises in around it. A tap plays the rest quickly.
 */
@Composable
internal fun WelcomePage(onContinue: () -> Unit) {
    val context = LocalContext.current
    val haptics = LocalHaptics.current
    val skipsIntro = LocalReduceMotion.current || introPlayed
    val scene = remember { CleanseScene() }
    val time = remember { mutableFloatStateOf(if (skipsIntro) CleanseScript.END else 0f) }
    var photos by remember { mutableStateOf<CleansePhotos?>(null) }
    var isRevealed by remember { mutableStateOf(skipsIntro) }
    var rate by remember { mutableFloatStateOf(1f) }
    var page by remember { mutableStateOf(Rect.Zero) }
    var slot by remember { mutableStateOf(Rect.Zero) }
    val glide by animateFloatAsState(if (isRevealed) 1f else 0f, DS.Motion.springOf(0.95f, 0.86f), label = "glide")
    LaunchedEffect(Unit) {
        photos = CleansePhotos.load(context)
        if (skipsIntro) return@LaunchedEffect
        haptics.play(scene.haptics)
        var last = -1L
        while (time.floatValue < CleanseScript.END) withFrameNanos { now ->
            // Capped, so a hitch pauses the show for a beat instead of skipping the best part of it.
            if (last >= 0) time.floatValue += ((now - last) / 1e9f).coerceIn(0f, 1 / 24f) * rate
            last = now
        }
        introPlayed = true
        isRevealed = true
        if (rate > 1) haptics.play(DSHaptics.Pattern.Keep)
        // The dust still settles.
        while (time.floatValue < CleanseScript.END + 2) withFrameNanos { now ->
            time.floatValue += ((now - last) / 1e9f).coerceIn(0f, 1 / 24f)
            last = now
        }
    }
    DisposableEffect(Unit) { onDispose { haptics.stop() } }
    Box(
        Modifier.fillMaxSize().onGloballyPositioned { page = it.boundsInRoot() }.pointerInput(Unit) {
            detectTapGestures {
                if (!isRevealed && rate == 1f) {
                    rate = 4.5f
                    haptics.stop()
                }
            }
        },
    ) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Spacer(Modifier.height(DS.Space.m))
            Box(Modifier.weight(1f).fillMaxWidth().onGloballyPositioned { slot = it.boundsInRoot() })
            Column(Modifier.padding(horizontal = DS.Space.l).padding(top = DS.Space.l, bottom = DS.Space.xl), Arrangement.spacedBy(DS.Space.m)) {
                DSText(stringResource(R.string.free_up_space_on_your_phone), DS.Type.rounded(40, FontWeight.ExtraBold), Modifier.introReveal(isRevealed, 1).semantics { heading() })
                DSIconText(
                    DSGlyph.Shield, stringResource(R.string.your_photos_stay_safe_only_you), DS.Type.caption, Modifier.introReveal(isRevealed, 2), DS.Palette.textSecondary, gap = DS.Space.xs,
                )
            }
            PageFooter(stringResource(R.string.clean_up_my_photos), { if (isRevealed) onContinue() }, Modifier.introReveal(isRevealed, 3))
        }
        // Big and centered while the intro plays, then glides into its slot.
        Box(
            Modifier.align(Alignment.Center).requiredSize(CleanseGeometry.WIDTH.dp, CleanseGeometry.HEIGHT.dp).graphicsLayer {
                if (page.isEmpty || slot.isEmpty) return@graphicsLayer
                val width = CleanseGeometry.WIDTH.dp.toPx()
                val height = CleanseGeometry.HEIGHT.dp.toPx()
                val intro = minOf(1f, (page.width - 40.dp.toPx()) / width, (page.height - 270.dp.toPx()) / height)
                val settled = minOf(0.9f, slot.width / width, slot.height / height)
                scaleX = intro + (settled - intro) * glide
                scaleY = scaleX
                translationY = 46.dp.toPx() * (1 - glide) + (slot.center.y - page.center.y) * glide
                alpha = if (photos == null) 0f else 1f
            }.clearAndSetSemantics { },
        ) { CleanseHero(time, scene, photos, isSettled = skipsIntro, showsLabel = !isRevealed) }
    }
}

/** Hidden while the intro plays, then rises in, staggered by [order]. */
@Composable
private fun Modifier.introReveal(isRevealed: Boolean, order: Int): Modifier {
    val shown = remember { Animatable(if (isRevealed) 1f else 0f) }
    LaunchedEffect(isRevealed) {
        if (!isRevealed) return@LaunchedEffect
        delay(300L + order * 80)
        shown.animateTo(1f, DS.Motion.entrance())
    }
    return graphicsLayer {
        alpha = shown.value.coerceIn(0f, 1f)
        translationY = 26.dp.toPx() * (1 - shown.value)
    }
}
