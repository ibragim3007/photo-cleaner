package com.cleanme.feature.swipe

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSBottomBar
import com.cleanme.core.designsystem.component.DSEmptyState
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSegmentedPicker
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.ui.cleanup.DeletionDone
import com.cleanme.core.ui.cleanup.QueueCell
import com.cleanme.core.ui.premium.rememberProGate

private enum class MarkedTab { Delete, Compress }

/** Everything the swipes marked: “Delete” and “Compress” tabs, each with its grid and one big action. */
@Composable
internal fun MarkedScreen(model: SwipeViewModel, state: SwipeUiState, onCompress: () -> Unit, onClose: () -> Unit) {
    val session = state.session
    val isPhoto = state.kind == MediaKind.Photo
    val haptics = LocalHaptics.current
    val gate = rememberProGate(PaywallSource.VideoDelete)
    // Only compression waiting: open straight on it.
    var tab by rememberSaveable { mutableStateOf(if (session.deleteQueue.isEmpty() && session.compressQueue.isNotEmpty()) MarkedTab.Compress else MarkedTab.Delete) }
    /** What the last delete removed, shown instead of “Empty”. */
    var cleaned by rememberSaveable { mutableStateOf<Pair<Int, Long>?>(null) }
    val hasTabs = session.compressQueue.isNotEmpty()
    val active = if (hasTabs) tab else MarkedTab.Delete
    val clean = {
        model.clean { count, bytes ->
            haptics.play(DSHaptics.Pattern.Delete)
            cleaned = count to bytes
        }
    }
    val done = cleaned
    if (done != null && session.deleteQueue.isEmpty() && active == MarkedTab.Delete) {
        DeletionDone(done.first, done.second, kind = state.kind, onContinue = onClose)
        return
    }
    Column(Modifier.dsScreen()) {
        DSTopBar(stringResource(if (hasTabs) R.string.marked else R.string.to_delete), onClose)
        if (hasTabs) {
            DSSegmentedPicker(
                active, MarkedTab.entries, { tab = it }, Modifier.padding(horizontal = DS.Space.screen).padding(top = DS.Space.xs),
                if (active == MarkedTab.Delete) Swatch.Delete else Swatch.Ocean,
            ) { option, isSelected, ink ->
                val count = if (option == MarkedTab.Delete) session.deleteQueue.size else session.compressQueue.size
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    DSText(stringResource(if (option == MarkedTab.Delete) R.string.delete_2 else R.string.compress_2), DS.Type.rounded(15), color = ink)
                    DSText(
                        "$count", DS.Type.rounded(13, digits = true),
                        Modifier.background(if (isSelected) Color.White.copy(alpha = 0.22f) else DS.Palette.surface, CircleShape).padding(horizontal = 7.dp, vertical = 2.dp), ink,
                    )
                }
            }
        }
        val items = if (active == MarkedTab.Delete) session.deleteQueue else session.compressQueue
        if (items.isEmpty()) {
            Box(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) {
                DSEmptyState(
                    DSGlyph.Check, stringResource(R.string.empty), stringResource(if (isPhoto) R.string.swipe_a_photo_left_to_delete else R.string.swipe_a_video_left_to_delete),
                    swatch = Swatch.Keep,
                )
            }
            return@Column
        }
        LazyVerticalGrid(
            GridCells.Fixed(3), Modifier.weight(1f), contentPadding = PaddingValues(DS.Space.screen, DS.Space.s, DS.Space.screen, DS.Space.xl),
            horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalArrangement = Arrangement.spacedBy(DS.Space.xs),
        ) {
            if (active == MarkedTab.Compress) {
                item(span = { GridItemSpan(maxLineSpan) }) { CompressNote(if (isPhoto) 0 else items.sumOf(model::estimatedSaving), isPhoto) }
            }
            items(items, key = { it.id }) { item ->
                val saving = if (active == MarkedTab.Compress && !isPhoto) model.estimatedSaving(item) else 0
                val size = if (saving > 0) "−${dsFormat.bytes(saving)}" else dsFormat.bytes(item.bytes)
                QueueCell(
                    item, stringResource(if (active == MarkedTab.Delete) R.string.keep_2 else R.string.dont_compress),
                    { haptics.play(DSHaptics.Pattern.Undo); model.keepFromQueue(item) }, Modifier.animateItem(),
                    if (isPhoto) size else "${DSFormat.duration(item.durationMs)} · $size",
                )
            }
        }
        DSBottomBar {
            if (active == MarkedTab.Delete) {
                DeleteButton(state, { if (isPhoto) clean() else gate(PaywallSubject.of(session.deleteQueue)) { clean() } })
            } else {
                DSPrimaryButton(compressTitle(state), { haptics.play(DSHaptics.Pattern.Tap); onCompress() }, icon = DSGlyph.Squeeze, enabled = !state.isDeleting)
            }
        }
    }
}

/** What happens next, so “Compress” doesn't feel like a leap. */
@Composable
private fun CompressNote(savings: Long, isPhoto: Boolean) {
    Row(Modifier.fillMaxWidth().dsSurface().padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s)) {
        DSGlyphBadge(DSGlyph.Squeeze, size = 40.dp)
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (!isPhoto) {
                DSText(
                    if (savings > 0) stringResource(R.string.frees_up_2, dsFormat.bytes(savings)) else stringResource(R.string.these_videos_are_already_small),
                    DS.Type.rounded(15, digits = true),
                )
            }
            DSText(
                stringResource(R.string.youll_pick_the_quality_in_the),
                DS.Type.caption, color = DS.Palette.textSecondary,
            )
        }
    }
}
