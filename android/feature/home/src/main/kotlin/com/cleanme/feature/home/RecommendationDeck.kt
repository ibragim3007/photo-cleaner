package com.cleanme.feature.home

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import com.cleanme.core.data.advice.Advice
import com.cleanme.core.data.advice.HomeRecommendation
import com.cleanme.core.data.advice.RecommendationHistory
import com.cleanme.core.data.advice.SkippedRecommendation
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSPageDots
import com.cleanme.core.designsystem.component.DSPillButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsShimmer
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.media.DeviceStorage
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.Picture
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalSeenFlags
import com.cleanme.core.ui.mode.ModeGround
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.mode.hint
import com.cleanme.core.ui.mode.swatch
import kotlin.math.abs
import kotlin.math.sign
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The suggestions as a small deck: swipe the top card away and the next one takes its place, the
 * thrown one goes to the back. “Not now” turns the card into “Hidden until tomorrow · Bring back” for
 * a few seconds, then the next suggestion takes over.
 */
@Composable
internal fun RecommendationDeck(
    advice: Advice,
    /** The quiet card gives way while a daily gift has the spotlight. */
    isFeatured: Boolean,
    pictures: (HomeRecommendation.Kind) -> List<Picture>,
    onOpen: (HomeRecommendation) -> Unit,
    onStep: (Int) -> Unit,
    onSkip: () -> Unit,
    onUndo: () -> Unit,
    onSettle: () -> Unit,
) {
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val flags = LocalSeenFlags.current
    val reduceMotion = LocalReduceMotion.current
    val offset = remember { Animatable(0f) }
    var width by remember { mutableIntStateOf(1) }
    val skipped = advice.skipped
    val hasMore = advice.deck.size > 1 && skipped == null

    LaunchedEffect(skipped) {
        if (skipped == null) return@LaunchedEffect
        delay(UNDO_WINDOW_MS.toLong())
        onSettle()
    }
    // The first time there's more than one suggestion, the top card shifts aside and settles back.
    LaunchedEffect(hasMore) {
        if (!hasMore || reduceMotion || flags.isSeen(HINT)) return@LaunchedEffect
        delay(1400)
        flags.markSeen(HINT)
        offset.animateTo(-width * 0.24f, tween(500))
        delay(150)
        offset.animateTo(0f, DS.Motion.springOf(0.55f, 0.62f))
    }
    fun throwTop(direction: Float) = scope.launch {
        haptics.play(DSHaptics.Pattern.SwipeKeep)
        offset.animateTo(direction * width * 1.2f, tween(260))
        onStep(1)
        offset.snapTo(0f)
    }

    Box(
        Modifier.fillMaxWidth().onSizeChanged { width = it.width }.draggable(
            rememberDraggableState { delta ->
                // A lone card only gives a little: there's nothing underneath.
                scope.launch { offset.snapTo(offset.value + if (hasMore) delta else delta * 0.25f) }
            },
            Orientation.Horizontal, enabled = skipped == null,
            onDragStopped = { velocity ->
                if (hasMore && (abs(offset.value) > width * 0.25f || abs(velocity) > 1200)) {
                    throwTop(sign(if (abs(offset.value) > 12) offset.value else velocity))
                } else {
                    scope.launch { offset.animateTo(0f, DS.Motion.springOf(0.4f, 0.72f)) }
                }
            },
        ),
    ) {
        val card: @Composable (Int, Boolean) -> Unit = { index, isTop ->
            RecommendationCard(
                advice.deck[index], advice.lowStorage, index, advice.deck.size, pictures(advice.deck[index].kind), isFeatured,
                { if (isTop) onOpen(advice.deck[index]) }, { if (isTop) { haptics.play(DSHaptics.Pattern.Tap); onSkip() } },
            )
        }
        if (hasMore) {
            Box(
                Modifier.matchParentSize().clearAndSetSemantics { }.graphicsLayer {
                    val progress = (abs(offset.value) / (width * 0.55f)).coerceAtMost(1f)
                    alpha = progress
                    scaleX = 0.955f + 0.045f * progress
                    scaleY = scaleX
                },
            ) { card((advice.focus + 1) % advice.deck.size, false) }
        }
        AnimatedContent(
            skipped, label = "skipped", transitionSpec = { fadeIn(tween(300)) togetherWith fadeOut(tween(200)) },
            modifier = Modifier.graphicsLayer {
                translationX = offset.value
                rotationZ = offset.value / width * 7
                transformOrigin = TransformOrigin(0.5f, 1f)
            },
        ) { shown ->
            if (shown != null) SkippedCard(shown) { haptics.play(DSHaptics.Pattern.Undo); onUndo() } else if (advice.recommendation != null) card(advice.focus, true)
        }
    }
}

private const val UNDO_WINDOW_MS = 4500
private const val HINT = "home.recommendationDeck.hint"

/** One suggestion: the mode worth opening and the figure that says why. */
@Composable
private fun RecommendationCard(
    recommendation: HomeRecommendation,
    lowStorage: DeviceStorage?,
    page: Int,
    pageCount: Int,
    pictures: List<Picture>,
    isFeatured: Boolean,
    onOpen: () -> Unit,
    onSkip: () -> Unit,
) {
    val mode = recommendation.mode
    val hint = stringResource(mode.hint)
    Box(Modifier.dsPressable(onClickLabel = hint, onClick = onOpen)) {
        if (isFeatured) {
            Column(
                Modifier.fillMaxWidth().height(152.dp).dsTile(Swatch.Recommendation).dsShimmer(DS.Shape.xl).padding(horizontal = DS.Space.l, vertical = DS.Space.m),
                Arrangement.spacedBy(DS.Space.xs),
            ) {
                Row(Modifier.padding(end = 32.dp).heightIn(min = 20.dp), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically) {
                    if (lowStorage != null) {
                        DSIconText(DSGlyph.Warning, stringResource(R.string.only_left, dsFormat.bytes(lowStorage.free)), DS.Type.caption, color = Color.White, iconSize = 14.dp)
                    } else {
                        DSText(stringResource(R.string.recommended_2), DS.Type.caption, color = Color.White)
                    }
                    if (pageCount > 1) DSPageDots(pageCount, page, tint = Color.White, inactive = Color.White.copy(alpha = 0.4f))
                }
                Row(Modifier.weight(1f), Arrangement.spacedBy(DS.Space.s), Alignment.Bottom) {
                    Column(Modifier.weight(1f).fillMaxHeight(), Arrangement.SpaceBetween) {
                        DSFittingText(recommendation.title, DS.Type.title, color = Color.White, maxLines = 2)
                        val frees = recommendation.frees
                        Row(
                            Modifier.background(Color.White, DS.Shape.l).padding(horizontal = DS.Space.m, vertical = DS.Space.xs),
                            Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
                        ) {
                            DSText(
                                if (frees != null) stringResource(R.string.up_to, frees) else stringResource(R.string.open), DS.Type.rounded(15, FontWeight.ExtraBold, digits = true),
                                color = Swatch.Recommendation.fill, maxLines = 1,
                            )
                            DSIcon(DSGlyph.ArrowRight, size = 14.dp, weight = 0.15f, color = Swatch.Recommendation.fill)
                        }
                    }
                    if (pictures.isEmpty()) {
                        ModeIllustration(mode, 88.dp, ground = ModeGround.Accent)
                    } else {
                        PhotoFan(pictures.take(2), DpSize(60.dp, 76.dp), Modifier.size(112.dp, 88.dp), mode == AppMode.SwipeVideos, 0.62f, 16f, Color.White, 2.5.dp)
                    }
                }
            }
        } else {
            Row(
                Modifier.fillMaxWidth().background(DS.Palette.surfaceMuted, DS.Shape.l).padding(horizontal = DS.Space.s, vertical = 10.dp),
                Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
            ) {
                CardThumbnail(mode, pictures.firstOrNull())
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Row(Modifier.heightIn(min = 24.dp).padding(end = 32.dp), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically) {
                        DSText(
                            if (lowStorage != null) stringResource(R.string.only_left, dsFormat.bytes(lowStorage.free)) else stringResource(R.string.recommended_2),
                            DS.Type.overline, color = if (lowStorage != null) Swatch.Delete.ink else DS.Palette.textSecondary, maxLines = 1,
                        )
                        if (pageCount > 1) DSPageDots(pageCount, page, tint = mode.swatch.ink)
                    }
                    DSFittingText(recommendation.title, DS.Type.headline, minScale = 0.85f)
                    Row {
                        DSText(recommendation.value, DS.Type.callout, color = mode.swatch.ink, maxLines = 1, weight = FontWeight.SemiBold)
                        DSText("  ·  ${recommendation.detail}", DS.Type.callout, color = DS.Palette.textSecondary, maxLines = 1)
                    }
                }
            }
        }
        // A small round ×; TalkBack still reads it as “Not now”.
        DSIconButton(
            DSGlyph.Cross, stringResource(R.string.not_now), onSkip, Modifier.align(Alignment.TopEnd).padding(if (isFeatured) DS.Space.xs else DS.Space.xxs), 40.dp,
            ink = if (isFeatured) Color.White else DS.Palette.textSecondary, iconSize = 14.dp,
        )
    }
}

@Composable
private fun CardThumbnail(mode: AppMode, picture: Picture?, modifier: Modifier = Modifier) {
    if (picture != null) {
        PhotoFan(listOf(picture), DpSize(60.dp, 60.dp), modifier, mode == AppMode.SwipeVideos, rimWidth = 0.dp)
    } else {
        Box(modifier.size(60.dp).dsTile(mode.swatch, DS.Radius.m), Alignment.Center) { ModeIllustration(mode, 46.dp) }
    }
}

/** Right after “Not now”: what was hidden, for how long, and “Bring back” while the line drains. */
@Composable
private fun SkippedCard(skipped: SkippedRecommendation, onUndo: () -> Unit) {
    val mode = skipped.recommendation.mode
    val left = remember { Animatable(1f) }
    LaunchedEffect(Unit) { left.animateTo(0f, tween(UNDO_WINDOW_MS, easing = LinearEasing)) }
    val line = mode.swatch.ink
    Row(
        Modifier.fillMaxWidth().dsSurface().drawBehind {
            val inset = DS.Radius.l.toPx()
            drawRect(line, Offset(inset, size.height - 7.dp.toPx()), Size((size.width - inset * 2) * left.value, 2.dp.toPx()))
        }.padding(horizontal = DS.Space.s, vertical = DS.Space.m),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        CardThumbnail(mode, null, Modifier.alpha(0.5f))
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            DSIconText(
                DSGlyph.Moon,
                stringResource(
                    when (skipped.snooze.length) {
                        RecommendationHistory.Length.UntilMorning -> R.string.hidden_until_morning
                        RecommendationHistory.Length.UntilTomorrow -> R.string.hidden_until_tomorrow
                        RecommendationHistory.Length.ThreeDays -> R.string.hidden_for_3_days
                        RecommendationHistory.Length.Week -> R.string.hidden_for_a_week
                    },
                ),
                DS.Type.overline, color = line, iconSize = 12.dp, maxLines = 1,
            )
            DSFittingText(skipped.recommendation.title, DS.Type.headline, minScale = 0.85f)
            DSFittingText(
                stringResource(if (!skipped.hasNext) R.string.no_other_tips_for_now else if (skipped.snooze.isRepeated) R.string.youve_skipped_this_before else R.string.the_section_is_still_below),
                DS.Type.callout, color = DS.Palette.textSecondary, minScale = 0.8f,
            )
        }
        DSPillButton(stringResource(R.string.bring_back), onUndo, ground = mode.swatch.soft, ink = line, icon = DSGlyph.Undo, height = 36.dp)
    }
}
