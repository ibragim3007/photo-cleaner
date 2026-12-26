package com.cleanme.feature.swipe

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSBottomBar
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSelectionCheck
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.R
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.showcase.CheerIllustration
import kotlinx.coroutines.delay

/**
 * The try-out's cards are swiped: straight to the marked photos as a ticked grid with one delete
 * button, or to a cheer when nothing was marked or it's all deleted. Then onboarding goes on.
 */
@Composable
internal fun TourFinish(model: SwipeViewModel, state: SwipeUiState, actions: StageActions, onFinish: () -> Unit) {
    // Fixed once the review opens, so unticking a photo doesn't take it off the grid.
    val marked = remember { state.session.deleteQueue }
    var isCleaned by rememberSaveable { mutableStateOf(false) }
    var isOver by remember { mutableStateOf(false) }
    val haptics = LocalHaptics.current
    val finish = {
        if (!isOver) {
            isOver = true
            onFinish()
        }
    }
    LaunchedEffect(Unit) { model.tourCompleted() }
    LaunchedEffect(isCleaned) {
        if (!isCleaned) return@LaunchedEffect
        // Let “Space freed up!” land.
        delay(1600)
        finish()
    }
    AnimatedContent(marked.isNotEmpty() && !isCleaned, label = "tour", transitionSpec = { fadeIn() togetherWith fadeOut() }) { isReview ->
        if (isReview) {
            TourReview(marked, state, model::keepFromQueue, model::requeue, {
                model.clean { _, _ -> haptics.play(DSHaptics.Pattern.Delete); isCleaned = true }
            }, finish)
        } else {
            TourCheer(state, isCleaned, actions, finish)
        }
    }
}

@Composable
private fun TourReview(
    photos: List<MediaItem>,
    state: SwipeUiState,
    onKeep: (MediaItem) -> Unit,
    onRequeue: (MediaItem) -> Unit,
    onDelete: () -> Unit,
    onContinue: () -> Unit,
) {
    val haptics = LocalHaptics.current
    val selected = state.session.deleteQueue.mapTo(HashSet()) { it.id }
    Column(Modifier.fillMaxSize()) {
        // Few photos get bigger tiles.
        LazyVerticalGrid(
            GridCells.Fixed(if (photos.size <= 4) 2 else 3), Modifier.weight(1f),
            contentPadding = PaddingValues(DS.Space.screen, DS.Space.s, DS.Space.screen, DS.Space.xl),
            horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalArrangement = Arrangement.spacedBy(DS.Space.xs),
        ) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                Column(Modifier.padding(bottom = DS.Space.s), Arrangement.spacedBy(DS.Space.xs)) {
                    DSText(stringResource(R.string.check_before_deleting), DS.Type.display)
                    DSText(stringResource(R.string.tap_a_photo_to_keep_it), DS.Type.callout, color = DS.Palette.textSecondary)
                }
            }
            items(photos, key = { it.id }) { photo ->
                val isOn = photo.id in selected
                val shown by animateFloatAsState(if (isOn) 1f else 0f, DS.Motion.springOf(0.3f, 0.68f), label = "ticked")
                Box(
                    Modifier.aspectRatio(3f / 4).graphicsLayer { scaleX = 0.95f + 0.05f * shown; scaleY = scaleX }.clip(DS.Shape.l)
                        .background(DS.Palette.surfaceMuted).toggleable(isOn, !state.isDeleting) {
                            haptics.play(DSHaptics.Pattern.Tap)
                            if (isOn) onKeep(photo) else onRequeue(photo)
                        },
                ) {
                    MediaImage(photo, 200.dp, Modifier.fillMaxSize().graphicsLayer { alpha = 0.4f + 0.6f * shown })
                    DSSelectionCheck(isOn, Modifier.align(Alignment.BottomEnd).padding(DS.Space.xs), Swatch.Delete, 28.dp)
                }
            }
        }
        DSBottomBar {
            if (selected.isEmpty()) {
                DSPrimaryButton(stringResource(R.string.text_continue), onContinue, trailingIcon = DSGlyph.ArrowRight)
            } else {
                DeleteButton(state, onDelete)
                // The way on without deleting; the photos stay marked for later.
                QuietButton(stringResource(R.string.dont_delete_yet), enabled = !state.isDeleting, onClick = onContinue)
            }
        }
    }
}

@Composable
private fun TourCheer(state: SwipeUiState, isCleaned: Boolean, actions: StageActions, onContinue: () -> Unit) {
    val haptics = LocalHaptics.current
    val swiped = state.tour?.used ?: 0
    val hasQueue = !isCleaned && state.session.compressQueue.isNotEmpty()
    LaunchedEffect(Unit) { if (swiped > 0) haptics.play(DSHaptics.Pattern.Save) }
    StageColumn(
        middle = {
            // A cheer, not a counter. Nothing swiped keeps the mode's own picture.
            if (swiped > 0) CheerIllustration() else Box(Modifier.dsTile(Swatch.Ocean).padding(DS.Space.l).dsAppear(0)) { ModeIllustration(AppMode.SwipePhotos, 132.dp) }
            StageTitle(
                stringResource(if (swiped == 0) R.string.nothing_here_yet else if (state.freed > 0 && !hasQueue) R.string.space_freed_up_2 else R.string.great_job),
                when {
                    swiped == 0 -> stringResource(R.string.no_new_photos_to_sort)
                    hasQueue -> stringResource(R.string.just_confirm_and_the_space_will)
                    state.freed > 0 -> stringResource(R.string.you_freed_up_in_a_minute, dsFormat.bytes(state.freed))
                    else -> stringResource(R.string.now_you_know_how_it_works)
                },
                Modifier.padding(top = DS.Space.xl).dsAppear(1),
            )
        },
    ) {
        if (hasQueue) {
            QueueActions(state, actions, showsReview = false)
            QuietButton(stringResource(R.string.dont_delete_yet), onClick = onContinue)
        } else {
            DSPrimaryButton(stringResource(R.string.text_continue), { haptics.play(DSHaptics.Pattern.Tap); onContinue() }, trailingIcon = DSGlyph.ArrowRight)
        }
    }
}
