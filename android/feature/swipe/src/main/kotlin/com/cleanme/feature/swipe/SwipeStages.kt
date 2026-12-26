package com.cleanme.feature.swipe

import android.icu.text.MeasureFormat
import android.icu.util.Measure
import android.icu.util.MeasureUnit
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.swipe.CompressGift
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSecondaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.gift.SwipeStreakLadder
import com.cleanme.core.ui.gift.WigglingGiftBox
import com.cleanme.core.ui.media.MediaThumb
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.mode.swatch
import com.cleanme.core.ui.premium.proIcon
import java.time.Instant
import kotlinx.coroutines.delay

/** What the finished screens can do. */
internal class StageActions(
    val onClean: () -> Unit,
    val onCompress: () -> Unit,
    val onReview: () -> Unit,
)

/** Compress, delete and review buttons for whatever the swipes queued. */
@Composable
internal fun QueueActions(state: SwipeUiState, actions: StageActions, showsReview: Boolean = true) {
    val session = state.session
    val count = session.deleteQueue.size
    Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
        if (session.compressQueue.isNotEmpty()) {
            DSPrimaryButton(compressTitle(state), actions.onCompress, icon = DSGlyph.Squeeze, enabled = !state.isDeleting)
        }
        if (count > 0) {
            DeleteButton(state, actions.onClean)
            if (showsReview) DSSecondaryButton(stringResource(R.string.review), actions.onReview)
        }
    }
}

@Composable
internal fun DeleteButton(state: SwipeUiState, onClean: () -> Unit, modifier: Modifier = Modifier) {
    val count = state.session.deleteQueue.size
    val size = dsFormat.bytes(state.session.deleteBytes)
    val isPhoto = state.kind == MediaKind.Photo
    DSPrimaryButton(
        if (isPhoto) pluralStringResource(R.plurals.delete_photos_3, count, count, size) else pluralStringResource(R.plurals.delete_videos_2, count, count, size),
        onClean, modifier, Swatch.Delete, icon = if (isPhoto) null else proIcon(), enabled = !state.isDeleting, isLoading = state.isDeleting,
    )
}

@Composable
internal fun compressTitle(state: SwipeUiState): String {
    val count = state.session.compressQueue.size
    return if (state.kind == MediaKind.Photo) pluralStringResource(R.plurals.compress_photos, count, count) else pluralStringResource(R.plurals.compress_videos, count, count)
}

/** Everything of the period is swiped, or there was nothing in it. */
@Composable
internal fun PeriodDone(
    state: SwipeUiState,
    actions: StageActions,
    onSelect: (SwipePeriod) -> Unit,
    onPickPeriod: () -> Unit,
    onReset: () -> Unit,
) {
    val isPhoto = state.kind == MediaKind.Photo
    val mode = if (isPhoto) AppMode.SwipePhotos else AppMode.SwipeVideos
    val session = state.session
    val next = state.next?.takeIf { isPhoto && it.period != state.period }
    // Nothing to deal because there were never any photos, not because all were sorted.
    val isEmpty = isPhoto && session.items.isEmpty() && state.catalog?.stats(state.period)?.isDone == false && !session.hasQueue
    val haptics = LocalHaptics.current
    val navigator = LocalAppNavigator.current
    StageColumn(
        middle = {
            Box(Modifier.dsTile(mode.swatch).padding(if (next == null) DS.Space.xl else DS.Space.l)) { ModeIllustration(mode, if (next == null) 150.dp else 104.dp) }
            Column(Modifier.padding(top = DS.Space.xl), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
                DSFittingText(
                    stringResource(if (session.hasQueue) R.string.done else if (isEmpty) R.string.nothing_here else R.string.all_clean), DS.Type.display, align = TextAlign.Center,
                )
                DSText(
                    when {
                        session.hasQueue -> queueSummary(state)
                        !isPhoto -> stringResource(R.string.youve_gone_through_all_your_videos)
                        !isEmpty -> state.period.finishedMessage(LocalResources.current)
                        state.period == SwipePeriod.Screenshots -> stringResource(R.string.there_are_no_screenshots_in_your)
                        state.period == SwipePeriod.OldScreenshots -> stringResource(R.string.there_are_no_screenshots_older_than)
                        else -> stringResource(R.string.no_photos_to_sort_for_this)
                    },
                    DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center,
                )
            }
        },
    ) {
        if (next != null) NextPeriodCard(next) { onSelect(next.period) }
        QueueActions(state, actions)
        if (isPhoto) {
            val title = stringResource(R.string.choose_another_period)
            if (session.hasQueue || next != null) DSSecondaryButton(title, onPickPeriod, icon = DSGlyph.Calendar) else DSPrimaryButton(title, onPickPeriod, icon = DSGlyph.Calendar)
        } else if (!session.hasQueue) {
            DSPrimaryButton(stringResource(R.string.home), navigator::goHome)
        }
        if (state.hasProgress) QuietButton(stringResource(R.string.start_over_2), DSGlyph.Restart) { haptics.play(DSHaptics.Pattern.Tap); onReset() }
    }
}

/** “Photos: delete 4 · 12 MB · compress 2”. */
@Composable
private fun queueSummary(state: SwipeUiState): String {
    val session = state.session
    val parts = buildList {
        if (session.deleteQueue.isNotEmpty()) add(stringResource(R.string.delete_5, session.deleteQueue.size, dsFormat.bytes(session.deleteBytes)))
        if (session.compressQueue.isNotEmpty()) add(stringResource(R.string.compress_4, session.compressQueue.size))
    }.joinToString(" · ")
    return if (state.kind == MediaKind.Photo) stringResource(R.string.photos_5, parts) else stringResource(R.string.videos_5, parts)
}

/** “Next”: the next period with a row of its photos, the likeliest junk up front. */
@Composable
private fun NextPeriodCard(next: NextPeriod, onClick: () -> Unit) {
    Column(Modifier.dsPressable(onClick = onClick).fillMaxWidth().dsSurface().padding(horizontal = DS.Space.m, vertical = DS.Space.s), Arrangement.spacedBy(DS.Space.s)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(DS.Space.xxs)) {
                DSText(stringResource(R.string.next), DS.Type.overline, color = DS.Palette.textSecondary)
                DSText(next.period.title(LocalResources.current), DS.Type.headline, maxLines = 1)
                val photos = pluralStringResource(R.plurals.photos, next.remaining, next.remaining)
                Row {
                    DSText("$photos  ·  ", DS.Type.callout, color = DS.Palette.textSecondary, maxLines = 1)
                    if (next.junkCount > 0) {
                        DSText(pluralStringResource(R.plurals.look_like_junk, next.junkCount, next.junkCount), DS.Type.callout, color = Swatch.Delete.ink, maxLines = 1, weight = FontWeight.SemiBold)
                    } else {
                        DSText(stringResource(R.string.waiting_to_be_sorted_2), DS.Type.callout, color = DS.Palette.textSecondary, maxLines = 1)
                    }
                }
            }
            Box(Modifier.size(34.dp).background(DS.Palette.accent, CircleShape), Alignment.Center) {
                DSIcon(DSGlyph.ArrowRight, size = 15.dp, weight = 0.15f, color = DS.Palette.onAccent)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
            next.shots.forEachIndexed { index, shot ->
                val more = if (index == next.shots.lastIndex) next.remaining - next.shots.size else 0
                MediaThumb(shot.item, Modifier.weight(1f), 90.dp, showsBadges = false) {
                    if (more > 0) {
                        Box(Modifier.fillMaxSize().background(DS.Palette.scrim), Alignment.Center) {
                            DSFittingText("+${dsFormat.number(more)}", DS.Type.rounded(17, digits = true), color = Color.White)
                        }
                    } else shot.tag?.let {
                        DSText(
                            stringResource(it.title), DS.Type.rounded(9),
                            Modifier.align(Alignment.BottomStart).padding(DS.Space.xxs).background(Swatch.Delete.fill, CircleShape).padding(horizontal = 5.dp, vertical = 2.dp),
                            Swatch.Delete.onFill, maxLines = 1,
                        )
                    }
                }
            }
            repeat(4 - next.shots.size) { Spacer(Modifier.weight(1f)) }
        }
    }
}

private val NextPeriod.Tag.title: Int
    get() = when (this) {
        NextPeriod.Tag.Screenshot -> R.string.screenshot
        NextPeriod.Tag.Blurry -> R.string.photo_blurry
        NextPeriod.Tag.Dark -> R.string.photo_dark
        NextPeriod.Tag.Empty -> R.string.photo_empty
    }

/** Out of swipes with today's gift still closed: open it right here. */
@Composable
internal fun GiftWaiting(state: SwipeUiState, actions: StageActions, onOpen: () -> Unit) {
    val gift = state.quota.pendingGift
    StageColumn(
        middle = {
            WigglingGiftBox(170.dp)
            StageTitle(
                stringResource(R.string.a_gift_is_waiting_2),
                if (gift != null) pluralStringResource(R.plurals.swipes_for_today_inside, gift.daily, gift.daily) else stringResource(R.string.todays_swipes_are_inside),
                Modifier.padding(top = DS.Space.xl),
            )
        },
    ) {
        DSPrimaryButton(stringResource(R.string.open_the_gift_2), onOpen, swatch = Swatch.Sunset)
        QueueActions(state, actions)
    }
}

/**
 * Today's portion is swiped. One step at a time, each with one main button:
 * 1. what the swipes marked: delete it (the gift rides on the button), compression a link;
 * 2. the gift, when nothing is left to delete first;
 * 3. until tomorrow: the countdown, the streak and Premium.
 */
@Composable
internal fun DailyDone(state: SwipeUiState, gift: CompressGift, renewsAt: () -> Instant, actions: StageActions, onOpenGift: () -> Unit) {
    val isGiftReady by gift.isReady.collectAsStateWithLifecycle()
    val session = state.session
    val step = when {
        session.deleteQueue.isNotEmpty() -> DailyStep.Marked
        isGiftReady -> DailyStep.Gift
        session.compressQueue.isNotEmpty() -> DailyStep.Marked
        else -> DailyStep.Tomorrow
    }
    AnimatedContent(
        step, label = "daily",
        transitionSpec = { (fadeIn() + slideInVertically { it / 20 }) togetherWith (fadeOut() + scaleOut(targetScale = 0.96f)) },
    ) {
        when (it) {
            DailyStep.Marked -> MarkedStep(state, isGiftReady, actions)
            DailyStep.Gift -> GiftStep(state, actions, onOpenGift)
            DailyStep.Tomorrow -> TomorrowStep(state, renewsAt)
        }
    }
}

private enum class DailyStep { Marked, Gift, Tomorrow }

@Composable
private fun MarkedStep(state: SwipeUiState, isGiftReady: Boolean, actions: StageActions) {
    val haptics = LocalHaptics.current
    val session = state.session
    val hasDeletes = session.deleteQueue.isNotEmpty()
    StageColumn(
        middle = {
            StageTitle(stringResource(R.string.thats_all_for_today), pluralStringResource(R.plurals.photos_sorted, state.quota.used, state.quota.used))
            Column(
                Modifier.padding(top = DS.Space.xl).dsPressable(!state.isDeleting, 0.96f, onClickLabel = stringResource(R.string.review)) {
                    haptics.play(DSHaptics.Pattern.Tap)
                    actions.onReview()
                },
                Arrangement.spacedBy(DS.Space.s), Alignment.CenterHorizontally,
            ) {
                ThumbStrip(if (hasDeletes) session.deleteQueue else session.compressQueue)
                DSText(stringResource(R.string.tap_a_photo_to_review), DS.Type.caption, color = DS.Palette.textTertiary)
            }
        },
    ) {
        if (hasDeletes) {
            Box {
                DeleteButton(state, actions.onClean)
                if (isGiftReady) {
                    DSIconText(
                        DSGlyph.Gift, pluralStringResource(R.plurals.compressions, CompressGift.SIZE, CompressGift.SIZE), DS.Type.rounded(12, FontWeight.ExtraBold),
                        Modifier.align(Alignment.TopEnd).offset((-12).dp, (-12).dp).background(DS.Palette.background, CircleShape).padding(2.5.dp)
                            .background(Swatch.Gold.fill, CircleShape).padding(horizontal = 9.dp, vertical = 5.dp),
                        Swatch.Gold.onFill, 13.dp, maxLines = 1,
                    )
                }
            }
            if (session.compressQueue.isNotEmpty()) QuietButton(compressTitle(state), DSGlyph.Squeeze, onClick = actions.onCompress)
        } else {
            DSPrimaryButton(compressTitle(state), actions.onCompress, icon = DSGlyph.Squeeze)
        }
    }
}

@Composable
private fun GiftStep(state: SwipeUiState, actions: StageActions, onOpenGift: () -> Unit) {
    StageColumn(
        middle = {
            WigglingGiftBox(170.dp)
            StageTitle(
                stringResource(R.string.a_gift_for_your_cleanup), pluralStringResource(R.plurals.free_compressions_inside, CompressGift.SIZE, CompressGift.SIZE),
                Modifier.padding(top = DS.Space.xl),
            )
        },
    ) {
        DSPrimaryButton(stringResource(R.string.open_the_gift_2), onOpenGift, swatch = Swatch.Gold, icon = DSGlyph.Gift)
        if (state.session.compressQueue.isNotEmpty()) QuietButton(compressTitle(state), DSGlyph.Squeeze, onClick = actions.onCompress)
    }
}

/** When the next swipes come, the streak, and the one way past the wait. */
@Composable
private fun TomorrowStep(state: SwipeUiState, renewsAt: () -> Instant) {
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val quota = state.quota
    val now by produceState(System.currentTimeMillis()) {
        while (true) {
            delay(30_000)
            value = System.currentTimeMillis()
        }
    }
    StageColumn(
        middle = {
            DSText(pluralStringResource(R.plurals.new_swipes_in, quota.nextLimit, quota.nextLimit), DS.Type.callout, color = DS.Palette.textSecondary)
            DSFittingText(timeLeft(renewsAt().toEpochMilli() - now), DS.Type.rounded(52, FontWeight.ExtraBold, digits = true), Modifier.padding(top = DS.Space.xxs, bottom = DS.Space.xl))
            SwipeStreakLadder(quota.streakDay, quota.limits)
        },
    ) {
        // The free day is over: the one moment Premium is the natural next step.
        DSPrimaryButton(
            stringResource(R.string.swipe_without_limits),
            {
                haptics.play(DSHaptics.Pattern.Tap)
                val left = state.session.items.drop(state.session.index)
                navigator.openPaywall(
                    PaywallSource.DailyDone, PaywallSubject(left.take(PaywallSubject.SHOWN).map { it.id }, state.catalog?.stats(SwipePeriod.All)?.remaining ?: left.size),
                )
            },
            swatch = Swatch.Gold, icon = DSGlyph.Gem,
        )
        QuietButton(stringResource(R.string.home)) { haptics.play(DSHaptics.Pattern.Tap); navigator.goHome() }
    }
}

/** “8 hr 29 min” in the language on screen. */
@Composable
private fun timeLeft(millis: Long): String {
    val minutes = (millis / 60_000).coerceAtLeast(1)
    val format = MeasureFormat.getInstance(dsFormat.locale, MeasureFormat.FormatWidth.SHORT)
    val parts = listOfNotNull(
        Measure(minutes / 60, MeasureUnit.HOUR).takeIf { minutes >= 60 },
        Measure(minutes % 60, MeasureUnit.MINUTE).takeIf { minutes % 60 > 0 || minutes < 60 },
    )
    return parts.joinToString(" ") { format.formatMeasures(it) }
}

/** The queue as a row of small squares; whatever doesn't fit collapses into “+N”. */
@Composable
private fun ThumbStrip(items: List<MediaItem>, limit: Int = 5, side: Dp = 60.dp) {
    val shown = if (items.size > limit) items.take(limit - 1) else items
    Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
        for (item in shown) MediaThumb(item, Modifier.size(side), side, DS.Radius.s, showsBadges = false)
        if (items.size > shown.size) {
            Box(Modifier.size(side).background(DS.Palette.surfaceMuted, DS.Shape.s), Alignment.Center) {
                DSText("+${items.size - shown.size}", DS.Type.rounded(13, digits = true), color = DS.Palette.textSecondary)
            }
        }
    }
}

@Composable
internal fun StageTitle(title: String, message: String?, modifier: Modifier = Modifier) {
    Column(modifier, Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
        DSFittingText(title, DS.Type.display, align = TextAlign.Center, maxLines = 2)
        if (message != null) DSText(message, DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
    }
}

@Composable
internal fun QuietButton(title: String, glyph: DSGlyph? = null, enabled: Boolean = true, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().dsPressable(enabled, 0.95f, onClick = onClick).heightIn(min = 44.dp),
        Arrangement.spacedBy(DS.Space.xs, Alignment.CenterHorizontally), Alignment.CenterVertically,
    ) {
        if (glyph != null) DSIcon(glyph, size = 16.dp, weight = 0.12f, color = DS.Palette.textSecondary)
        DSText(title, DS.Type.rounded(16, FontWeight.SemiBold), color = DS.Palette.textSecondary)
    }
}

/** A finished screen: the message in the middle, buttons at the bottom; scrolls when it has to. */
@Composable
internal fun StageColumn(middle: @Composable ColumnScope.() -> Unit, actions: @Composable ColumnScope.() -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).heightIn(min = maxHeight).navigationBarsPadding()
                .padding(horizontal = DS.Space.screen).padding(top = DS.Space.l, bottom = DS.Space.l),
            Arrangement.SpaceBetween, Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier)
            Column(Modifier.padding(vertical = DS.Space.l), horizontalAlignment = Alignment.CenterHorizontally, content = middle)
            Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s), horizontalAlignment = Alignment.CenterHorizontally, content = actions)
        }
    }
}
