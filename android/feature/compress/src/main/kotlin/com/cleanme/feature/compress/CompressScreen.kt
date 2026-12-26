package com.cleanme.feature.compress

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSActionMenu
import com.cleanme.core.designsystem.component.DSEmptyState
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSMenuItem
import com.cleanme.core.designsystem.component.DSMoreButton
import com.cleanme.core.designsystem.component.DSPillButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSegmentedPicker
import com.cleanme.core.designsystem.component.DSSelectionCheck
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToastHost
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.media.uri
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.deck.SelectionSwipe
import com.cleanme.core.ui.deck.SwipeCard
import com.cleanme.core.ui.deck.SwipeCountHeader
import com.cleanme.core.ui.deck.SwipeDeckStyle
import com.cleanme.core.ui.deck.SwipeReviewFinish
import com.cleanme.core.ui.job.ShowsBackgroundJob
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.media.PhotoAccessGate
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.mode.NextModeButton
import com.cleanme.core.ui.mode.swatch
import com.cleanme.core.ui.mode.title
import com.cleanme.core.ui.video.VideoSurface
import com.cleanme.core.ui.video.VideoTimeline
import com.cleanme.core.ui.video.rememberVideoPlayer

/**
 * “Compress Photos”, “Compress Videos” and “Live to Still”: pick what to make lighter, biggest win
 * first, then settings → progress → result. A run that's still going, or whose result hasn't been
 * seen, opens straight on it.
 */
@Composable
fun CompressScreen(mode: AppMode, /** The items were picked on another screen. */ isHandedOver: Boolean = false) {
    val message = stringResource(
        when (mode) {
            AppMode.LivePhotos -> R.string.allow_full_access_to_your_library_in_settings_to_turn
            AppMode.CompressVideos -> R.string.allow_access_to_your_library_in
            else -> R.string.allow_full_access_to_your_library
        },
    )
    PhotoAccessGate(message, mode.swatch, Modifier.background(DS.Palette.background)) { CompressContent(mode, isHandedOver) }
}

private enum class Step { Pick, Setup, Progress, Result }

@Composable
private fun CompressContent(mode: AppMode, isHandedOver: Boolean) {
    val model = hiltViewModel<CompressViewModel, CompressViewModel.Factory>(key = "compress-$mode-$isHandedOver") { it.create(mode, isHandedOver) }
    val state by model.state.collectAsStateWithLifecycle()
    val run by model.run.state.collectAsStateWithLifecycle()
    val navigator = LocalAppNavigator.current
    ShowsBackgroundJob(model.jobs, model.run)
    val step = when (run.phase) {
        RunState.Phase.Running, RunState.Phase.Replacing -> Step.Progress
        RunState.Phase.Finished -> Step.Result
        RunState.Phase.Idle -> if (state.isSetup) Step.Setup else Step.Pick
    }
    val finish = {
        model.finish()
        if (isHandedOver) navigator.back()
    }
    val leaveSetup = { if (isHandedOver) navigator.back() else model.closeSetup() }
    BackHandler(step == Step.Setup) { leaveSetup() }
    // The result waits for “Done”.
    BackHandler(step == Step.Result, finish)
    Box(Modifier.dsScreen()) {
        AnimatedContent(
            step, label = "step",
            transitionSpec = { (fadeIn() + scaleIn(DS.Motion.standard(), if (targetState > initialState) 1.03f else 0.97f)) togetherWith fadeOut() },
        ) { shown ->
            when (shown) {
                Step.Pick -> PickStep(model, state)
                Step.Setup -> SetupStep(model, state, leaveSetup)
                Step.Progress -> ProgressStep(model, run)
                Step.Result -> ResultStep(model, run, finish)
            }
        }
        DSToastHost(model.toast)
    }
}

@Composable
private fun PickStep(model: CompressViewModel, state: CompressUiState) {
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val swatch = state.mode.swatch
    var isSwiping by rememberSaveable { mutableStateOf(false) }
    var isMenuOpen by remember { mutableStateOf(false) }
    val hasItems = !state.isLoading && state.items.isNotEmpty()
    val swipes = isSwiping && hasItems
    val key = "${state.mode}-${state.showsScreenshots}"
    val next = { haptics.play(DSHaptics.Pattern.Tap); model.openSetup() }
    BackHandler(swipes) { isSwiping = false }
    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize()) {
            val inPass = swipes && model.review.isReady(key) && !model.review.isOver
            DSTopBar(
                stringResource(state.mode.title), navigator::back,
                titleContent = if (inPass) { { SwipeCountHeader(model.review.done, model.review.total, state.mode) } } else null,
            ) {
                if (swipes && state.selection.isNotEmpty()) {
                    DSPillButton("${state.selection.size}", next, ground = swatch.soft, ink = swatch.ink, icon = if (state.isMotion) DSGlyph.Live else DSGlyph.Squeeze, height = 36.dp)
                } else if (hasItems && !swipes) {
                    val all = state.allSelected
                    DSIconButton(
                        DSGlyph.Check, stringResource(if (all) R.string.deselect_all else R.string.select_all), { haptics.play(DSHaptics.Pattern.Select); model.toggleAll() },
                        size = 32.dp, ground = if (all) DS.Palette.accent else DS.Palette.accentSoft, ink = if (all) DS.Palette.onAccent else DS.Palette.accentInk,
                    )
                }
                if (hasItems) DSMoreButton(isMenuOpen, { isMenuOpen = !isMenuOpen })
            }
            when {
                state.isLoading -> Box(Modifier.fillMaxSize(), Alignment.Center) { DSSpinner(size = 28.dp, color = swatch.ink) }
                state.items.isEmpty() -> Empty(state.mode)
                swipes -> PickSwipe(model, state, key, next) { isSwiping = false }
                else -> PickGrid(model, state)
            }
        }
        AnimatedVisibility(
            hasItems && !swipes && state.selection.isNotEmpty(), Modifier.align(Alignment.BottomCenter), slideInVertically { it } + fadeIn(), slideOutVertically { it } + fadeOut(),
        ) { SelectionBar(state, next) }
        DSActionMenu(
            isMenuOpen, { isMenuOpen = false },
            listOf(DSMenuItem(stringResource(if (swipes) R.string.open_as_grid else R.string.sort_with_swipes), if (swipes) DSGlyph.Grid else DSGlyph.Cards, swatch) { isSwiping = !swipes }),
        )
    }
}

@Composable
private fun Empty(mode: AppMode) {
    val (glyph, title, message) = when (mode) {
        AppMode.LivePhotos -> Triple(DSGlyph.Live, R.string.no_motion_photos, R.string.when_motion_photos_show_up_in)
        AppMode.CompressVideos -> Triple(DSGlyph.Video, R.string.no_videos, R.string.when_videos_show_up_in_your)
        else -> Triple(DSGlyph.Images, R.string.nothing_to_compress, R.string.when_photos_show_up_in_your)
    }
    Box(Modifier.fillMaxSize(), Alignment.Center) {
        DSEmptyState(glyph, stringResource(title), stringResource(message), swatch = mode.swatch) { NextModeButton(mode) }
    }
}

@Composable
private fun PickGrid(model: CompressViewModel, state: CompressUiState) {
    val haptics = LocalHaptics.current
    LazyVerticalGrid(
        GridCells.Fixed(3), Modifier.fillMaxSize(), contentPadding = PaddingValues(DS.Space.screen, DS.Space.xs, DS.Space.screen, 120.dp),
        horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalArrangement = Arrangement.spacedBy(DS.Space.xs),
    ) {
        item(key = "header", span = { GridItemSpan(maxLineSpan) }) {
            Column(Modifier.padding(bottom = DS.Space.s), Arrangement.spacedBy(DS.Space.m)) {
                Header(state)
                if (state.hasScreenshots) {
                    DSSegmentedPicker(
                        state.showsScreenshots, listOf(false to stringResource(R.string.all_2), true to stringResource(R.string.screenshots_3)), model::showScreenshots, swatch = Swatch.Sky, height = 48,
                    )
                }
            }
        }
        items(state.visible, key = { it.id }) { item ->
            PickCell(item, item.id in state.selection, state) { haptics.play(DSHaptics.Pattern.Tap); model.toggle(item.id) }
        }
    }
}

@Composable
private fun Header(state: CompressUiState) {
    val swatch = state.mode.swatch
    val ink = swatch.onFill
    val count = state.items.size
    Row(
        Modifier.fillMaxWidth().dsTile(swatch).padding(start = DS.Space.l, end = DS.Space.s, top = DS.Space.m, bottom = DS.Space.m), Arrangement.spacedBy(DS.Space.s),
        Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(DS.Space.xxs)) {
            DSText(stringResource(if (state.isMotion) R.string.you_can_free_up else if (state.isVideo) R.string.videos_take_up else R.string.photos_take_up), DS.Type.overline, color = ink)
            DSFittingText(dsFormat.bytes(state.totalBytes), DS.Type.display.copy(fontFeatureSettings = "tnum"), color = ink)
            DSFittingText(
                when {
                    state.isMotion -> pluralStringResource(R.plurals.motion_photos, count, count)
                    state.isVideo -> pluralStringResource(R.plurals.videos_largest_first, count, count)
                    else -> pluralStringResource(R.plurals.photos_largest_first, count, count)
                },
                DS.Type.caption, color = ink, minScale = 0.75f,
            )
        }
        ModeIllustration(state.mode, 104.dp)
    }
}

/** A thumbnail with its size, a badge and a selection mark. */
@Composable
private fun PickCell(item: CompressItem, isSelected: Boolean, state: CompressUiState, onClick: () -> Unit) {
    val media = item.media
    val shown by animateFloatAsState(if (isSelected) 1f else 0f, DS.Motion.springOf(0.3f, 0.68f), label = "picked")
    val size = dsFormat.bytes(state.figure(item))
    Box(
        Modifier.semantics { selected = isSelected; contentDescription = size }.dsPressable(pressedScale = 0.95f, onClick = onClick)
            .graphicsLayer { scaleX = 1 - 0.06f * shown; scaleY = scaleX }.aspectRatio(3f / 4).clip(DS.Shape.m).background(DS.Palette.surfaceMuted)
            .border(if (isSelected) 3.dp else 1.dp, if (isSelected) DS.Palette.accent else DS.Palette.hairline, DS.Shape.m),
    ) {
        MediaImage(media, 160.dp, Modifier.fillMaxSize())
        val style = DS.Type.rounded(11, FontWeight.SemiBold, digits = true)
        Row(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().background(DS.Palette.scrim).padding(horizontal = DS.Space.xs, vertical = 5.dp),
            Arrangement.spacedBy(DS.Space.xxs), Alignment.CenterVertically,
        ) {
            if (state.isVideo) DSIcon(DSGlyph.PlayFill, size = 9.dp, color = Color.White)
            DSFittingText(
                if (state.isVideo) DSFormat.duration(media.durationMs) else if (state.isMotion) "" else dsFormat.megapixels(media.megapixels), style, Modifier.weight(1f),
                Color.White, minScale = 0.7f,
            )
            DSText(if (state.isMotion) "−$size" else size, style, color = Color.White, maxLines = 1, weight = FontWeight.Bold)
        }
        val short = minOf(media.width, media.height)
        val badge = when {
            state.isVideo -> if (short >= 1400) DSFormat.resolution(short) else null
            state.isMotion -> null
            item.motionBytes > 0 -> "LIVE"
            else -> item.photo?.format?.badge
        }
        if (badge != null) {
            DSText(
                badge, DS.Type.rounded(9, FontWeight.ExtraBold), Modifier.padding(6.dp).background(DS.Palette.scrim, CircleShape).padding(horizontal = 5.dp, vertical = 2.dp),
                Color.White, maxLines = 1,
            )
        }
        DSSelectionCheck(isSelected, Modifier.align(Alignment.TopEnd).padding(6.dp), size = 24.dp)
    }
}

@Composable
private fun SelectionBar(state: CompressUiState, onNext: () -> Unit) {
    val count = state.selection.size
    Row(
        Modifier.navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.xs).fillMaxWidth()
            .background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape).padding(start = DS.Space.l, end = 6.dp, top = 6.dp, bottom = 6.dp),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        val size = dsFormat.bytes(state.selectedBytes)
        Column(Modifier.weight(1f)) {
            DSText(
                if (state.isVideo) pluralStringResource(R.plurals.videos, count, count) else pluralStringResource(R.plurals.photos, count, count), DS.Type.headline.copy(fontFeatureSettings = "tnum"),
                maxLines = 1,
            )
            DSFittingText(if (state.isMotion) stringResource(R.string.frees_up, size) else size, DS.Type.caption, color = DS.Palette.textSecondary)
        }
        DSPrimaryButton(stringResource(R.string.next), onNext, Modifier.width(IntrinsicSize.Max), trailingIcon = DSGlyph.ArrowRight)
    }
}

/** The same picks by swiping: right takes the item, left passes. */
@Composable
private fun PickSwipe(model: CompressViewModel, state: CompressUiState, key: String, onNext: () -> Unit, onGrid: () -> Unit) {
    val format = dsFormat
    val swatch = state.mode.swatch
    val byId = remember(state.items) { state.items.associateBy { it.id } }
    val live = stringResource(R.string.motion_photo)
    val screenshot = stringResource(R.string.screenshot)
    val small = stringResource(R.string.already_small)
    SelectionSwipe(
        model.review, key,
        state.visible.map { item ->
            val media = item.media
            val parts = if (state.isVideo) {
                listOf(DSFormat.duration(media.durationMs), format.bytes(media.bytes), DSFormat.resolution(minOf(media.width, media.height)))
            } else {
                listOfNotNull(if (item.motionBytes > 0) live else if (media.isScreenshot) screenshot else null, format.bytes(media.bytes), format.megapixels(media.megapixels))
            }
            SwipeCard(media, format.shortDate(media.takenAt), parts.joinToString(" · "))
        },
        if (state.isMotion) SwipeDeckStyle.removeMotion(swatch) else SwipeDeckStyle.compress(swatch, if (state.isVideo) MediaKind.Video else MediaKind.Photo),
        SwipeDirection.Right, { it in state.selection }, model::select,
        caption = { card, direction ->
            val item = byId[card.id]
            if (direction != SwipeDirection.Right || item == null) null else {
                val saved = card.item.bytes - state.estimate(item)
                if (saved <= 0) small else if (state.isMotion) "−${format.bytes(saved)}" else "≈ −${format.bytes(saved)}"
            }
        },
        onHide = { model.hide(it.item) },
        media = { card, isTop -> if (state.isVideo && isTop) CardVideo(card.item) },
    ) {
        val count = state.selection.size
        val size = format.bytes(state.selectedBytes)
        SwipeReviewFinish(
            state.mode, stringResource(if (state.isVideo) R.string.youve_seen_all_your_videos else R.string.youve_seen_all_your_photos),
            when {
                count == 0 -> stringResource(if (state.isMotion) R.string.nothing_selected else R.string.nothing_selected_for_compression)
                state.isVideo -> pluralStringResource(R.plurals.videos_selected_2, count, count, size)
                else -> pluralStringResource(R.plurals.photos_selected, count, count, size)
            },
            if (model.review.canUndo) { { model.review.popLast()?.let { (id, _, wasSelected) -> model.select(id, wasSelected) } } } else null, model.review::restart, onGrid,
        ) { if (count > 0) DSPrimaryButton(runTitle(state, count), onNext, icon = if (state.isMotion) DSGlyph.Live else DSGlyph.Squeeze) }
    }
}

/** “Compress 4 videos”, “Remove Live from 2 photos”. */
@Composable
internal fun runTitle(state: CompressUiState, count: Int, removesMotion: Boolean = state.isMotion): String = when {
    removesMotion -> pluralStringResource(R.plurals.remove_live_from_photos, count, count)
    state.isVideo -> pluralStringResource(R.plurals.compress_videos, count, count)
    else -> pluralStringResource(R.plurals.compress_photos, count, count)
}

@Composable
private fun BoxScope.CardVideo(item: MediaItem) {
    val player = rememberVideoPlayer(item.uri, isActive = true, isMuted = true)
    VideoSurface(player, Modifier.fillMaxSize())
    Box(Modifier.fillMaxSize().pointerInput(player) { detectTapGestures { player.toggle() } })
    VideoTimeline(player, Modifier.align(Alignment.BottomCenter).padding(horizontal = DS.Space.l).padding(bottom = 36.dp))
}
