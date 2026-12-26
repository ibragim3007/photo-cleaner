package com.cleanme.feature.junk

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.cleanme.core.analysis.JunkCategory
import com.cleanme.core.analysis.JunkPhoto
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
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSecondaryButton
import com.cleanme.core.designsystem.component.DSSegmentedPicker
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastHost
import com.cleanme.core.designsystem.component.DSToastState
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.deck.SelectionSwipe
import com.cleanme.core.ui.deck.SwipeCard
import com.cleanme.core.ui.deck.SwipeCountHeader
import com.cleanme.core.ui.deck.SwipeDeckStyle
import com.cleanme.core.ui.deck.SwipeReviewFinish
import com.cleanme.core.ui.deck.SwipeReviewSession
import com.cleanme.core.ui.job.ShowsBackgroundJob
import com.cleanme.core.ui.media.PhotoAccessGate
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.mode.NextModeButton
import com.cleanme.core.ui.mode.title
import com.cleanme.core.ui.premium.proIcon
import com.cleanme.core.ui.premium.rememberProGate
import com.cleanme.core.ui.scan.PhotoActionsSheet
import com.cleanme.core.ui.scan.ScanProgressView
import com.cleanme.core.ui.scan.SelectablePhotoCard
import com.cleanme.core.ui.scan.SelectionDeleteBar
import com.cleanme.core.vault.VaultLibrary
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.launch

@HiltViewModel
class JunkViewModel @Inject constructor(val search: JunkSearch, val jobs: BackgroundJobs, private val vault: VaultLibrary, private val strings: Strings) : ViewModel() {
    val toast = DSToastState()
    val review = SwipeReviewSession()

    init {
        viewModelScope.launch { search.load() }
    }

    fun rescan() = viewModelScope.launch { search.scan() }

    fun delete(onDone: () -> Unit) = viewModelScope.launch {
        val gone = search.deleteSelected()
        if (gone.isEmpty()) return@launch
        onDone()
        val size = strings.format.bytes(gone.sumOf { it.bytes })
        toast.show(DSToast(DSGlyph.Trash, strings.plural(R.plurals.deleted_photos_2, gone.size, gone.size, size), Swatch.Delete))
    }

    fun keep(photo: JunkPhoto) {
        search.keep(photo)
        toast.show(DSToast(DSGlyph.Check, strings.get(R.string.the_photo_will_stay), Swatch.Keep))
    }

    /** Hidden from a swipe card: it's out of the library and the findings. */
    suspend fun hide(item: MediaItem): Boolean = (vault.hide(listOf(item)) == VaultLibrary.HideOutcome.Hidden).also { isHidden ->
        if (isHidden) search.change { without(setOf(item.id), movesOn = false) }
    }
}

/** Blurry, dark and accidental shots, all ticked. The user unticks what to keep and deletes the rest. */
@Composable
fun JunkScreen() {
    PhotoAccessGate(stringResource(R.string.allow_full_access_to_your_library_in), Swatch.Amber, Modifier.background(DS.Palette.background)) { JunkContent() }
}

@Composable
private fun JunkContent() {
    val model = hiltViewModel<JunkViewModel>()
    val state by model.search.state.collectAsStateWithLifecycle()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val gate = rememberProGate(PaywallSource.JunkDelete)
    var isSwiping by rememberSaveable { mutableStateOf(false) }
    var isMenuOpen by remember { mutableStateOf(false) }
    ShowsBackgroundJob(model.jobs, model.search)
    val hasPhotos = state.phase == JunkState.Phase.Ready && !state.isEmpty
    val swipes = isSwiping && hasPhotos
    val key = "junk-${state.category}"
    val delete = { gate(PaywallSubject.of(state.selected.map { it.item })) { model.delete { haptics.play(DSHaptics.Pattern.Delete) } } }

    Box(Modifier.dsScreen()) {
        Column(Modifier.fillMaxSize()) {
            val inPass = swipes && model.review.isReady(key) && !model.review.isOver
            DSTopBar(
                stringResource(AppMode.JunkPhotos.title), navigator::back,
                titleContent = if (inPass) { { SwipeCountHeader(model.review.done, model.review.total, AppMode.JunkPhotos) } } else null,
            ) {
                if (hasPhotos && !swipes) {
                    val all = state.allSelected
                    DSIconButton(
                        DSGlyph.Check, stringResource(if (all) R.string.deselect_all else R.string.select_all), { haptics.play(DSHaptics.Pattern.Select); model.search.change { togglingAll() } },
                        size = 32.dp, ground = if (all) Swatch.Amber.fill else Swatch.Amber.soft, ink = if (all) Swatch.Amber.onFill else Swatch.Amber.ink,
                    )
                }
                if (hasPhotos) DSMoreButton(isMenuOpen, { isMenuOpen = !isMenuOpen })
            }
            when {
                state.phase == JunkState.Phase.Loading -> ScanProgressView(AppMode.JunkPhotos, state.progress, waitingBehind = state.waitingBehind)
                // Nothing found last time, but new photos are being checked: too early to say it's clean.
                state.isEmpty && state.isRefreshing -> ScanProgressView(AppMode.JunkPhotos, state.progress, waitingBehind = state.waitingBehind, isRecheck = true)
                state.isEmpty -> Box(Modifier.fillMaxSize(), Alignment.Center) {
                    DSEmptyState(
                        DSGlyph.Sparkle, stringResource(R.string.no_junk_found), stringResource(R.string.no_blurry_dark_or_accidental_shots),
                        swatch = Swatch.Amber,
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                            NextModeButton(AppMode.JunkPhotos)
                            DSSecondaryButton(stringResource(R.string.check_again), { model.rescan() })
                        }
                    }
                }
                swipes -> JunkSwipe(model, state, key, delete) { isSwiping = false }
                else -> JunkGrid(model, state)
            }
        }
        if (hasPhotos && !swipes) {
            AnimatedVisibility(state.selected.isNotEmpty(), Modifier.align(Alignment.BottomCenter), slideInVertically { it } + fadeIn(), slideOutVertically { it } + fadeOut()) {
                SelectionDeleteBar(
                    state.selected.size, "${dsFormat.bytes(state.selectedBytes)} · ${stringResource(state.category.title).lowercase()}", state.isDeleting, { delete() },
                )
            }
        }
        DSActionMenu(
            isMenuOpen, { isMenuOpen = false },
            listOf(
                DSMenuItem(stringResource(if (swipes) R.string.open_as_grid else R.string.sort_with_swipes), if (swipes) DSGlyph.Grid else DSGlyph.Cards, Swatch.Amber) {
                    isSwiping = !swipes
                },
            ),
        )
        DSToastHost(model.toast)
    }
    BackHandler(swipes) { isSwiping = false }
}

@Composable
private fun JunkGrid(model: JunkViewModel, state: JunkState) {
    var held by remember { mutableStateOf<JunkPhoto?>(null) }
    var isPulled by remember { mutableStateOf(false) }
    val haptics = LocalHaptics.current
    PullToRefreshBox(isPulled && state.isRefreshing, { isPulled = true; model.rescan() }, Modifier.fillMaxSize()) {
        LazyVerticalGrid(
            GridCells.Fixed(3), Modifier.fillMaxSize(), contentPadding = PaddingValues(DS.Space.screen, DS.Space.xs, DS.Space.screen, 120.dp),
            horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalArrangement = Arrangement.spacedBy(DS.Space.xs),
        ) {
            item(key = "header", span = { GridItemSpan(maxLineSpan) }) {
                Column(Modifier.padding(bottom = DS.Space.s), Arrangement.spacedBy(DS.Space.m)) {
                    Header(state)
                    DSSegmentedPicker(state.category, JunkCategory.entries, { category -> model.search.change { copy(category = category) } }, swatch = Swatch.Amber) { category, isSelected, ink ->
                        Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                            DSFittingText(stringResource(category.title), DS.Type.rounded(14), Modifier.weight(1f, fill = false), ink, minScale = 0.7f)
                            DSText(
                                "${state.photos(category).size}", DS.Type.rounded(12, FontWeight.ExtraBold, digits = true),
                                Modifier.background(DS.Palette.surface, CircleShape).padding(horizontal = 6.dp, vertical = 2.dp),
                                if (isSelected) Swatch.Amber.ink else DS.Palette.textSecondary, maxLines = 1,
                            )
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                        DSGlyphBadge(state.category.glyph, swatch = Swatch.Amber, size = 36.dp)
                        DSText(stringResource(state.category.note), DS.Type.callout, color = DS.Palette.textSecondary)
                    }
                }
            }
            if (state.visible.isEmpty()) {
                item(key = "empty", span = { GridItemSpan(maxLineSpan) }) {
                    DSEmptyState(DSGlyph.Check, stringResource(R.string.nothing_here), stringResource(R.string.everything_in_this_category_is_sorted), Modifier.padding(top = DS.Space.xl), Swatch.Amber)
                }
            }
            items(state.visible, key = { it.item.id }) { photo ->
                SelectablePhotoCard(
                    photo.item, state.isSelected(photo.item.id), { model.search.change { selecting(photo.item.id, !isSelected(photo.item.id)) } }, { held = photo },
                    Modifier.animateItem(), label = "${stringResource(photo.category.label)}, ${dsFormat.bytes(photo.item.bytes)}",
                )
            }
        }
    }
    held?.let { photo ->
        val id = photo.item.id
        val isSelected = state.isSelected(id)
        PhotoActionsSheet(
            photo.item, { held = null },
            listOf(
                DSMenuItem(stringResource(if (isSelected) R.string.dont_delete else R.string.delete_2), if (isSelected) DSGlyph.Undo else DSGlyph.Trash, isDestructive = !isSelected) {
                    model.search.change { selecting(id, !isSelected) }
                },
                DSMenuItem(stringResource(R.string.keep_forever), DSGlyph.Check) { haptics.play(DSHaptics.Pattern.Keep); model.keep(photo) },
            ),
        )
    }
}

@Composable
private fun Header(state: JunkState) {
    val ink = Swatch.Amber.onFill
    Row(
        Modifier.fillMaxWidth().dsTile(Swatch.Amber).padding(start = DS.Space.l, end = DS.Space.s, top = DS.Space.m, bottom = DS.Space.m), Arrangement.spacedBy(DS.Space.s),
        Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(DS.Space.xxs)) {
            DSText(stringResource(R.string.you_can_free_up), DS.Type.overline, color = ink)
            DSFittingText(dsFormat.bytes(state.totalBytes), DS.Type.display.copy(fontFeatureSettings = "tnum"), color = ink)
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalAlignment = Alignment.CenterVertically) {
                DSText(pluralStringResource(R.plurals.bad_shots, state.photos.size, state.photos.size), DS.Type.caption, color = ink)
                if (state.isRefreshing) DSSpinner(size = 12.dp, color = ink)
            }
        }
        ModeIllustration(AppMode.JunkPhotos, 92.dp)
    }
}

/** The same ticks by swiping: left marks a photo for deletion, right keeps it. */
@Composable
private fun JunkSwipe(model: JunkViewModel, state: JunkState, key: String, onDelete: () -> Unit, onGrid: () -> Unit) {
    val format = dsFormat
    val haptics = LocalHaptics.current
    val cards = state.visible.map { SwipeCard(it.item, format.shortDate(it.item.takenAt), "${stringResource(it.category.label)} · ${format.bytes(it.item.bytes)}") }
    SelectionSwipe(
        model.review, key, cards, SwipeDeckStyle.Review, SwipeDirection.Left, state::isSelected, { id, isOn -> model.search.change { selecting(id, isOn) } },
        caption = { card, direction -> if (direction == SwipeDirection.Left) "−${format.bytes(card.item.bytes)}" else null }, onHide = { model.hide(it.item) },
    ) {
        val selected = state.selected.size
        val kept = state.visible.size - selected
        val size = format.bytes(state.selectedBytes)
        SwipeReviewFinish(
            AppMode.JunkPhotos, stringResource(R.string.all_sorted_2, stringResource(state.category.title)),
            when {
                selected == 0 -> stringResource(R.string.all_photos_stay)
                kept > 0 -> stringResource(R.string.delete_keep, selected, size, kept)
                else -> stringResource(R.string.delete_6, selected, size)
            },
            if (model.review.canUndo) { { model.review.popLast()?.let { (id, _, wasSelected) -> model.search.change { selecting(id, wasSelected) } } } } else null,
            model.review::restart, onGrid,
        ) {
            val next = state.next
            if (selected > 0) {
                DSPrimaryButton(
                    pluralStringResource(R.plurals.delete_photos, selected, selected), onDelete, swatch = Swatch.Delete, icon = proIcon(), enabled = !state.isDeleting, isLoading = state.isDeleting,
                )
            } else if (next != null) {
                DSPrimaryButton(
                    stringResource(R.string.next_3, stringResource(next.title).lowercase(), state.photos(next).size),
                    { haptics.play(DSHaptics.Pattern.Deal); model.search.change { copy(category = next) } }, trailingIcon = DSGlyph.ArrowRight,
                )
            }
        }
    }
}

private val JunkCategory.title: Int
    get() = when (this) {
        JunkCategory.Blurry -> R.string.blurry
        JunkCategory.Dark -> R.string.dark
        JunkCategory.Empty -> R.string.accidental
    }

private val JunkCategory.label: Int
    get() = when (this) {
        JunkCategory.Blurry -> R.string.blurry_photo
        JunkCategory.Dark -> R.string.dark_photo
        JunkCategory.Empty -> R.string.accidental_shot
    }

private val JunkCategory.note: Int
    get() = when (this) {
        JunkCategory.Blurry -> R.string.smudged_and_out_of_focus_shots
        JunkCategory.Dark -> R.string.taken_almost_in_the_dark_so
        JunkCategory.Empty -> R.string.pocket_shots_a_covered_lens_the
    }

private val JunkCategory.glyph: DSGlyph
    get() = when (this) {
        JunkCategory.Blurry -> DSGlyph.Frame
        JunkCategory.Dark -> DSGlyph.Moon
        JunkCategory.Empty -> DSGlyph.Feather
    }
