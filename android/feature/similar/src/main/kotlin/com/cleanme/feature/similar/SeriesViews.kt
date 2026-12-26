package com.cleanme.feature.similar

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.analysis.SimilarGroup
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSBottomBar
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSEmptyState
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSPillButton
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.R
import com.cleanme.core.ui.cleanup.QueueCell
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.media.ZoomBox
import com.cleanme.core.ui.mode.NextModeButton
import com.cleanme.core.ui.premium.proIcon
import kotlinx.coroutines.launch

/** Before the groups: go through them as a grid, or one series at a time. The menu switches later. */
@Composable
internal fun ModeChooser(board: SimilarBoard, onChoose: (isSeries: Boolean) -> Unit) {
    val haptics = LocalHaptics.current
    val photos = (board.duplicates + board.similar).sumOf { it.photos.size }
    Column(
        Modifier.fillMaxSize().navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = 64.dp),
        Arrangement.spacedBy(DS.Space.xs, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        DSText(stringResource(R.string.how_do_you_want_to_sort), DS.Type.title, align = TextAlign.Center)
        DSText(
            "${pluralStringResource(R.plurals.groups, board.count, board.count)} · ${pluralStringResource(R.plurals.photos, photos, photos)}",
            DS.Type.callout, Modifier.padding(bottom = DS.Space.s), DS.Palette.textSecondary,
        )
        for (isSeries in listOf(true, false)) {
            Row(
                Modifier.dsAppear(if (isSeries) 1 else 2).dsPressable { haptics.play(DSHaptics.Pattern.Tap); onChoose(isSeries) }.fillMaxWidth().dsSurface().padding(DS.Space.s),
                Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
            ) {
                DSGlyphBadge(if (isSeries) DSGlyph.Cards else DSGlyph.Grid, swatch = Swatch.Lagoon, size = 48.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                    DSText(stringResource(if (isSeries) R.string.one_series_at_a_time else R.string.grid), DS.Type.headline)
                    DSText(
                        stringResource(if (isSeries) R.string.one_group_on_screen_pick_the else R.string.all_groups_at_once_tick_what),
                        DS.Type.caption, color = DS.Palette.textSecondary,
                    )
                }
                DSIcon(DSGlyph.ChevronRight, size = 13.dp, weight = 0.15f, color = DS.Palette.textTertiary)
            }
        }
    }
}

/** One series: page through its shots, then keep the one on screen or all of them. */
@Composable
internal fun SeriesView(group: SimilarGroup, focusedId: Long, onFocus: (Long) -> Unit, onDecide: (MediaItem?) -> Unit) {
    val scope = rememberCoroutineScope()
    val pager = key(group.id) { rememberPagerState(group.photos.indexOfFirst { it.id == focusedId }.coerceAtLeast(0)) { group.photos.size } }
    val strip = key(group.id) { rememberLazyListState() }
    LaunchedEffect(pager, group.photos) {
        snapshotFlow { pager.currentPage }.collect { page ->
            group.photos.getOrNull(page)?.let { onFocus(it.id) }
            strip.animateScrollToItem((page - 2).coerceAtLeast(0))
        }
    }
    Column(Modifier.fillMaxSize().navigationBarsPadding().padding(bottom = DS.Space.s), Arrangement.spacedBy(DS.Space.m)) {
        HorizontalPager(pager, Modifier.weight(1f), contentPadding = PaddingValues(horizontal = DS.Space.screen), pageSpacing = DS.Space.s, key = { group.photos[it].id }) { page ->
            ZoomBox({}, Modifier.fillMaxSize()) {
                Box(Modifier.fillMaxSize(), Alignment.Center) {
                    val photo = group.photos[page]
                    MediaImage(photo, 640.dp, Modifier.aspectRatio(photo.aspectRatio).clip(DS.Shape.m), ContentScale.Fit)
                }
            }
        }
        LazyRow(
            Modifier.fillMaxWidth(), strip, PaddingValues(horizontal = DS.Space.screen),
            horizontalArrangement = Arrangement.spacedBy(DS.Space.xs, Alignment.CenterHorizontally),
        ) {
            itemsIndexed(group.photos, key = { _, photo -> photo.id }) { index, photo ->
                val isSelected = index == pager.currentPage
                val label = stringResource(R.string.shot_of, index + 1, group.photos.size)
                Box(
                    Modifier.semantics { contentDescription = label; selected = isSelected }.dsPressable { scope.launch { pager.animateScrollToPage(index) } }
                        .border(DS.Line.emphasis, if (isSelected) DS.Palette.accent else Color.Transparent, DS.Shape.of(11.dp)).padding(4.dp)
                        .size(52.dp, 64.dp).clip(DS.Shape.s),
                ) { MediaImage(photo, 64.dp, Modifier.fillMaxSize()) }
            }
        }
        Column(Modifier.padding(horizontal = DS.Space.screen), Arrangement.spacedBy(DS.Space.xxs)) {
            DSPrimaryButton(stringResource(R.string.keep_this_shot_2), { onDecide(group.photos.getOrNull(pager.currentPage)) })
            DSPlainButton(stringResource(R.string.keep_all), { onDecide(null) }, ink = DS.Palette.accentInk)
        }
    }
}

/** What the pass marked: three columns, a “back out” arrow on each photo, one red button. */
@Composable
internal fun SeriesReview(
    model: SimilarViewModel,
    state: SimilarState,
    isPeeking: Boolean,
    onContinue: () -> Unit,
    onSelect: (SimilarTab) -> Unit,
    onDelete: (List<SimilarGroup>) -> Unit,
) {
    val groups = model.reviewedGroups()
    val photos = state.board.deletable(groups)
    /** What the viewer pages through: kept as opened, so “Don't delete” doesn't pull a page away. */
    var preview by remember { mutableStateOf<Pair<List<MediaItem>, Long>?>(null) }
    Column(Modifier.fillMaxSize()) {
        if (photos.isEmpty()) {
            Box(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) {
                DSEmptyState(DSGlyph.Check, stringResource(R.string.empty), stringResource(R.string.nothing_selected_for_deletion), swatch = Swatch.Keep)
            }
        } else {
            LazyVerticalGrid(
                GridCells.Fixed(3), Modifier.weight(1f), contentPadding = PaddingValues(DS.Space.screen, DS.Space.s, DS.Space.screen, DS.Space.xl),
                horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalArrangement = Arrangement.spacedBy(DS.Space.xs),
            ) {
                items(photos, key = { it.id }) { photo ->
                    QueueCell(
                        photo, stringResource(R.string.keep_2), { model.search.change { marking(photo, false) } },
                        Modifier.animateItem().clickable { preview = photos to photo.id },
                    )
                }
            }
        }
        val next = SimilarTab.entries.firstOrNull { it != state.tab && state.board.groups(it).isNotEmpty() }
        DSBottomBar {
            if (photos.isNotEmpty()) {
                val size = dsFormat.bytes(photos.sumOf { it.bytes })
                DSPrimaryButton(
                    pluralStringResource(R.plurals.delete_photos_2, photos.size, photos.size, size), { onDelete(groups) }, swatch = Swatch.Delete, icon = proIcon(),
                    enabled = !state.isDeleting, isLoading = state.isDeleting,
                )
            }
            if (isPeeking) DSPlainButton(stringResource(R.string.keep_sorting), onContinue, ink = DS.Palette.accentInk)
            else if (next != null) DSPlainButton(stringResource(R.string.next_2, stringResource(next.title).lowercase()), { onSelect(next) }, ink = DS.Palette.accentInk)
            else if (photos.isEmpty()) NextModeButton(AppMode.SimilarPhotos)
        }
    }
    preview?.let { (shown, start) ->
        DSCover({ preview = null }) { MarkViewer(shown, start, state.board.selection, { preview = null }) { photo, isOn -> model.search.change { marking(photo, isOn) } } }
    }
}

/**
 * Full-screen look at the photos picked for deletion. “Don't delete” takes the one on screen out; it
 * stays in the pager, dimmed, so the choice can be turned back until the viewer closes.
 */
@Composable
private fun MarkViewer(photos: List<MediaItem>, start: Long, selection: Set<Long>, onClose: () -> Unit, onMark: (MediaItem, Boolean) -> Unit) {
    val haptics = LocalHaptics.current
    val pager = rememberPagerState(photos.indexOfFirst { it.id == start }.coerceAtLeast(0)) { photos.size }
    val current = photos[pager.currentPage]
    val isMarked = current.id in selection
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        HorizontalPager(pager, Modifier.fillMaxSize(), key = { photos[it].id }) { page ->
            ZoomBox(onClose, Modifier.fillMaxSize().alpha(if (photos[page].id in selection) 1f else 0.55f)) {
                MediaImage(photos[page], 720.dp, Modifier.fillMaxSize(), ContentScale.Fit)
            }
        }
        Row(
            Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = DS.Space.xs).background(Color.Black.copy(alpha = 0.55f), CircleShape)
                .padding(horizontal = DS.Space.m, vertical = DS.Space.xs),
            Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically,
        ) {
            DSText("${pager.currentPage + 1} / ${photos.size}", DS.Type.rounded(15, FontWeight.SemiBold, digits = true), color = Color.White)
            if (isMarked) DSText(dsFormat.bytes(current.bytes), DS.Type.rounded(15, FontWeight.SemiBold, digits = true), color = Color.White.copy(alpha = 0.6f))
            else DSIconText(DSGlyph.Check, stringResource(R.string.will_stay), DS.Type.rounded(15, FontWeight.SemiBold), color = Swatch.Keep.fill)
        }
        Box(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = DS.Space.l)) {
            DSPillButton(
                stringResource(if (isMarked) R.string.dont_delete else R.string.delete_2), { haptics.play(DSHaptics.Pattern.Tap); onMark(current, !isMarked) },
                ground = Color(0xFF2A2B30), ink = Color.White, icon = if (isMarked) DSGlyph.Undo else DSGlyph.Trash, height = 52.dp,
            )
        }
    }
}
