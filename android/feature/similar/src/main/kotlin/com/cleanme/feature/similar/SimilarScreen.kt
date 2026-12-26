package com.cleanme.feature.similar

import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.cleanme.core.analysis.BestReason
import com.cleanme.core.analysis.SimilarGroup
import com.cleanme.core.analysis.SimilarScope
import com.cleanme.core.common.KeyValueStore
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
import com.cleanme.core.designsystem.component.DSSecondaryButton
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastHost
import com.cleanme.core.designsystem.component.DSToastState
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.LocalVaultHidden
import com.cleanme.core.ui.job.ShowsBackgroundJob
import com.cleanme.core.ui.media.PhotoAccessGate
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
class SimilarViewModel @Inject constructor(
    val search: SimilarSearch,
    val jobs: BackgroundJobs,
    private val vault: VaultLibrary,
    private val store: KeyValueStore,
    private val strings: Strings,
) : ViewModel() {
    val state = search.state
    val toast = DSToastState()

    /** Grid or one series at a time; `null` until the user picks. */
    var isSeriesMode by mutableStateOf(store.string(MODE)?.let { it == "swipe" })
        private set

    /** The pass through one series after another. */
    var pass by mutableStateOf(SeriesPass())
        private set

    init {
        viewModelScope.launch { search.load() }
    }

    fun setSeriesMode(isOn: Boolean) {
        store.put(MODE, if (isOn) "swipe" else "grid")
        isSeriesMode = isOn
        restartPass()
    }

    /** Series already looked at are behind; the pass goes on from the first open one. */
    fun restartPass(forgetsReviewed: Boolean = false) {
        val state = state.value
        pass = SeriesPass(completed = if (forgetsReviewed) emptySet() else state.groups.filter(state.board::isReviewed).mapTo(HashSet()) { it.id })
    }

    fun select(tab: SimilarTab) {
        search.select(tab)
        restartPass()
    }

    /** One series is decided: [keeper] stays and the rest go to the review, or all of them stay. */
    fun decide(group: SimilarGroup, keeper: MediaItem?) {
        val before = state.value.board
        search.change { if (keeper != null) madeBest(keeper, group) else keptAll(group) }
        pass = pass.copy(
            completed = if (keeper != null) pass.completed + group.id else pass.completed,
            keptCount = pass.keptCount + if (keeper == null) 1 else 0,
            undo = SeriesPass.Undo(pass.copy(undo = null), before, state.value.board),
        )
    }

    val canUndo: Boolean get() = pass.undo?.after === state.value.board

    fun undo() {
        val undo = pass.undo?.takeIf { canUndo } ?: return
        search.change { undo.before }
        pass = undo.pass
    }

    /** Only series confirmed in this pass, even in the duplicates tab. */
    fun reviewedGroups(): List<SimilarGroup> = state.value.run { groups.filter { it.id in pass.completed && board.isReviewed(it) } }

    fun delete(groups: List<SimilarGroup>, onDone: () -> Unit) {
        viewModelScope.launch {
            val gone = search.delete(groups)
            if (gone.isEmpty()) return@launch
            onDone()
            val size = strings.format.bytes(gone.sumOf { it.bytes })
            toast.show(
                DSToast(
                    DSGlyph.Trash,
                    if (groups.size > 1) strings.plural(R.plurals.deleted_photos_2, gone.size, gone.size, size) else strings.get(R.string.group_sorted_2, size), Swatch.Delete,
                ),
            )
        }
    }

    fun keepAll(group: SimilarGroup) {
        search.change { keptAll(group) }
        toast.show(DSToast(DSGlyph.Check, strings.get(R.string.group_sorted), Swatch.Keep))
    }

    suspend fun hide(photo: MediaItem) {
        if (vault.hide(listOf(photo)) == VaultLibrary.HideOutcome.Hidden) search.change { without(setOf(photo.id)) }
    }

    fun rescan() = viewModelScope.launch { search.scan() }
    fun choose(scope: SimilarScope) = viewModelScope.launch { search.choose(scope) }

    private companion object {
        const val MODE = "similar.viewMode"
    }
}

/** Kept groups leave the list at once but still count towards the total until the pass ends. */
data class SeriesPass(val completed: Set<String> = emptySet(), val keptCount: Int = 0, val undo: Undo? = null) {
    data class Undo(val pass: SeriesPass, val before: SimilarBoard, val after: SimilarBoard)

    val position: Int get() = completed.size + keptCount + 1
}

/**
 * Duplicates (safe to clean) and similar shots (worth a look), each group with the best photo marked.
 * Work can stop at any group: decisions are saved per photo and the screen reopens where it was left.
 */
@Composable
fun SimilarScreen() {
    val message = stringResource(R.string.allow_full_access_to_your_library_in_settings_to)
    PhotoAccessGate(message, Swatch.Lagoon, Modifier.background(DS.Palette.background)) { SimilarContent() }
}

private enum class Overlay { None, Menu, Tabs }

@Composable
private fun SimilarContent() {
    val model = hiltViewModel<SimilarViewModel>()
    val state by model.state.collectAsStateWithLifecycle()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val gate = rememberProGate(PaywallSource.SimilarDelete)
    var overlay by remember { mutableStateOf(Overlay.None) }
    var choosesScope by remember { mutableStateOf(false) }
    var showsReview by remember { mutableStateOf(false) }
    var focusedId by remember { mutableStateOf<Long?>(null) }
    ShowsBackgroundJob(model.jobs, model.search)

    val board = state.board
    val isReady = state.phase == SimilarState.Phase.Ready
    // One group needs no question about the way to sort.
    val isChoosingMode = isReady && model.isSeriesMode == null && board.count > 1
    val isSeries = isReady && model.isSeriesMode == true && !(board.isEmpty && model.pass.completed.isEmpty())
    val currentGroup = if (isSeries && !showsReview) state.groups.firstOrNull { it.id !in model.pass.completed } else null
    val select = { tab: SimilarTab ->
        overlay = Overlay.None
        showsReview = false
        focusedId = null
        if (tab != state.tab) model.select(tab)
    }
    LaunchedEffect(isReady, model.isSeriesMode) { if (isReady && model.pass == SeriesPass()) model.restartPass() }
    val delete = { groups: List<SimilarGroup> ->
        gate(PaywallSubject.of(board.deletable(groups))) { model.delete(groups) { haptics.play(DSHaptics.Pattern.Delete); showsReview = false } }
    }

    Box(Modifier.dsScreen()) {
        Column(Modifier.fillMaxSize()) {
            val hasTabs = isReady && !isChoosingMode && (!board.isEmpty || isSeries)
            DSTopBar(
                stringResource(AppMode.SimilarPhotos.title), navigator::back,
                titleContent = if (!hasTabs) null else {
                    {
                        TabButton(
                            state.tab, if (currentGroup != null) stringResource(R.string.series_of, model.pass.position, state.groups.size + model.pass.keptCount) else null,
                            state.isRefreshing, overlay == Overlay.Tabs,
                        ) {
                            haptics.play(DSHaptics.Pattern.Tap)
                            overlay = if (overlay == Overlay.Tabs) Overlay.None else Overlay.Tabs
                        }
                    }
                },
            ) {
                if (hasTabs) {
                    DSMoreButton(overlay == Overlay.Menu, { overlay = if (overlay == Overlay.Menu) Overlay.None else Overlay.Menu })
                } else if (isReady && state.showsScope) {
                    DSIconButton(DSGlyph.Calendar, stringResource(R.string.choose_the_search_period), { choosesScope = true })
                }
            }
            when {
                state.phase == SimilarState.Phase.Loading -> ScanProgressView(AppMode.SimilarPhotos, state.progress, waitingBehind = state.waitingBehind)
                state.phase == SimilarState.Phase.ChoosingScope ->
                    ScopeChooser(isFirst = true, state.scopeOptions, state.libraryCount, state.scope, state.recommendedScope) { model.choose(it) }
                isChoosingMode -> ModeChooser(board) { model.setSeriesMode(it) }
                isSeries && currentGroup != null -> SeriesView(currentGroup, focusedId ?: currentGroup.bestId, { focusedId = it }) { keeper ->
                    haptics.play(if (keeper == null) DSHaptics.Pattern.Keep else DSHaptics.Pattern.Tap)
                    focusedId = null
                    model.decide(currentGroup, keeper)
                }
                isSeries -> SeriesReview(model, state, showsReview, { showsReview = false }, select, delete)
                board.isEmpty -> AllClean(state, model)
                else -> GroupList(model, state, delete)
            }
        }
        if (isReady && !isSeries && !isChoosingMode) {
            val bulk = board.bulkGroups(state.tab)
            val photos = board.deletable(bulk)
            AnimatedVisibility(photos.isNotEmpty(), Modifier.align(Alignment.BottomCenter), slideInVertically { it } + fadeIn(), slideOutVertically { it } + fadeOut()) {
                val size = dsFormat.bytes(photos.sumOf { it.bytes })
                SelectionDeleteBar(
                    photos.size, if (state.tab == SimilarTab.Duplicates) size else stringResource(R.string.in_reviewed_groups, size), state.isDeleting, { delete(bulk) },
                )
            }
        }
        TabPanelLayer(overlay == Overlay.Tabs, state, { overlay = Overlay.None }, select)
        DSActionMenu(
            overlay == Overlay.Menu, { overlay = Overlay.None },
            similarMenu(model, state, isSeries, currentGroup, { showsReview = true }, { choosesScope = true }, { showsReview = false; focusedId = null }) { group ->
                val photo = group.photos.firstOrNull { it.id == focusedId } ?: group.best ?: return@similarMenu
                scope.launch { model.hide(photo); focusedId = null }
            },
        )
        DSToastHost(model.toast)
    }
    BackHandler(overlay != Overlay.None || showsReview) { if (overlay != Overlay.None) overlay = Overlay.None else showsReview = false }
    if (choosesScope) {
        DSSheet({ choosesScope = false }) {
            ScopeChooser(isFirst = false, state.scopeOptions, state.libraryCount, state.scope, state.recommendedScope) {
                choosesScope = false
                model.choose(it)
            }
        }
    }
}

/** The “…” panel. */
@Composable
private fun similarMenu(
    model: SimilarViewModel,
    state: SimilarState,
    isSeries: Boolean,
    group: SimilarGroup?,
    onReview: () -> Unit,
    onScope: () -> Unit,
    onMoved: () -> Unit,
    onHide: (SimilarGroup) -> Unit,
): List<DSMenuItem> = buildList {
    val haptics = LocalHaptics.current
    add(
        if (isSeries) DSMenuItem(stringResource(R.string.open_as_grid), DSGlyph.Grid, Swatch.Lagoon) { onMoved(); model.setSeriesMode(false) }
        else DSMenuItem(stringResource(R.string.one_series_at_a_time), DSGlyph.Cards, Swatch.Lagoon) { onMoved(); model.setSeriesMode(true) },
    )
    if (isSeries) {
        if (model.canUndo) add(DSMenuItem(stringResource(R.string.undo_last), DSGlyph.Undo) { haptics.play(DSHaptics.Pattern.Undo); onMoved(); model.undo() })
        if (group != null) {
            if (model.pass.completed.isNotEmpty()) {
                add(DSMenuItem(stringResource(R.string.review), DSGlyph.Compare, count = state.board.deletable(model.reviewedGroups()).size, onClick = onReview))
            }
            if (!LocalVaultHidden.current) add(DSMenuItem(stringResource(R.string.hide_in_vault), DSGlyph.Lock, Swatch.Vault) { onHide(group) })
        }
    } else if (state.groups.isNotEmpty()) {
        val clears = state.board.allSuggested(state.tab)
        add(
            DSMenuItem(stringResource(if (clears) R.string.deselect_all else R.string.select_all), if (clears) DSGlyph.Restart else DSGlyph.Trash, if (clears) Swatch.Ocean else Swatch.Delete) {
                model.search.change { toggledAll(state.tab) }
            },
        )
    }
    if (state.showsScope) add(DSMenuItem(state.scope.title(), DSGlyph.Calendar, Swatch.Lagoon, onClick = onScope))
    if (isSeries && model.pass.completed.isNotEmpty()) {
        add(DSMenuItem(stringResource(R.string.start_over_2), DSGlyph.Restart, Swatch.Delete, isDestructive = true, startsGroup = true) { onMoved(); model.restartPass(forgetsReviewed = true) })
    }
}

@Composable
private fun AllClean(state: SimilarState, model: SimilarViewModel) {
    Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).navigationBarsPadding(), Alignment.Center) {
        DSEmptyState(
            DSGlyph.Sparkle, stringResource(R.string.all_clean),
            if (state.scope == SimilarScope.All) stringResource(R.string.no_duplicates_or_similar_photos_left_your)
            else stringResource(R.string.no_duplicates_or_similar_photos_left, state.scope.phrase()),
            swatch = Swatch.Lagoon,
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                val next = state.nextScope
                if (next != null) MoreCard(next) { model.choose(next.scope) } else NextModeButton(AppMode.SimilarPhotos)
                DSSecondaryButton(stringResource(if (state.isRefreshing) R.string.checking else R.string.check_again), { model.rescan() }, enabled = !state.isRefreshing, isLoading = state.isRefreshing)
            }
        }
    }
}

/** Every open group under the tab, then the way further back in time. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun GroupList(model: SimilarViewModel, state: SimilarState, onDelete: (List<SimilarGroup>) -> Unit) {
    val haptics = LocalHaptics.current
    var held by remember { mutableStateOf<Pair<SimilarGroup, MediaItem>?>(null) }
    var isPulled by remember { mutableStateOf(false) }
    PullToRefreshBox(isPulled && state.isRefreshing, { isPulled = true; model.rescan() }, Modifier.fillMaxSize()) {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(top = DS.Space.xs, bottom = 120.dp), verticalArrangement = Arrangement.spacedBy(DS.Space.xl)) {
            if (state.groups.isEmpty()) {
                item(key = "empty") {
                    val isDuplicates = state.tab == SimilarTab.Duplicates
                    DSEmptyState(
                        if (isDuplicates) DSGlyph.Check else DSGlyph.Sparkle, stringResource(if (isDuplicates) R.string.no_duplicates else R.string.no_similar_photos),
                        stringResource(R.string.everything_here_is_sorted), Modifier.padding(top = DS.Space.xl), Swatch.Lagoon,
                    )
                }
            }
            items(state.groups, key = { it.id }) { group ->
                GroupSection(
                    group, state.board, state.isDeleting, Modifier.animateItem(),
                    onToggle = { photo -> model.search.change { toggled(photo, group) } },
                    onHold = { held = group to it },
                    onSelect = { model.search.change { selectedSuggested(group) } },
                    onKeepAll = { haptics.play(DSHaptics.Pattern.Keep); model.keepAll(group) },
                    onDelete = { onDelete(listOf(group)) },
                )
            }
            state.nextScope?.let { next ->
                item(key = "more") { MoreCard(next, Modifier.padding(horizontal = DS.Space.screen)) { haptics.play(DSHaptics.Pattern.Tap); model.choose(next.scope) } }
            }
        }
    }
    held?.let { (group, photo) ->
        val isMarked = photo.id in state.board.selection
        PhotoActionsSheet(
            photo, { held = null },
            buildList {
                if (photo.id != group.bestId) add(DSMenuItem(stringResource(R.string.make_best), DSGlyph.Star) { model.search.change { madeBest(photo, group) } })
                add(
                    DSMenuItem(stringResource(if (isMarked) R.string.dont_delete else R.string.delete_2), if (isMarked) DSGlyph.Undo else DSGlyph.Trash, isDestructive = !isMarked) {
                        model.search.change { toggled(photo, group) }
                    },
                )
                add(DSMenuItem(stringResource(R.string.keep_whole_group), DSGlyph.Check) { model.keepAll(group) })
            },
        )
    }
}

/** One group: keep and delete actions, then a strip of cards, the best photo first. */
@Composable
private fun GroupSection(
    group: SimilarGroup,
    board: SimilarBoard,
    isDeleting: Boolean,
    modifier: Modifier,
    onToggle: (MediaItem) -> Unit,
    onHold: (MediaItem) -> Unit,
    onSelect: () -> Unit,
    onKeepAll: () -> Unit,
    onDelete: () -> Unit,
) {
    val count = group.photos.size
    val marked = board.marked(group).size
    Column(modifier, Arrangement.spacedBy(DS.Space.s)) {
        Row(Modifier.padding(horizontal = DS.Space.screen), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    DSText(
                        if (group.kind == SimilarGroup.Kind.Duplicate) pluralStringResource(R.plurals.copies, count, count) else stringResource(R.string.similar, count),
                        DS.Type.headline, maxLines = 1,
                    )
                    if (board.isReviewed(group)) {
                        Box(Modifier.size(16.dp).background(Swatch.Keep.fill, CircleShape), Alignment.Center) { DSIcon(DSGlyph.Check, size = 9.dp, weight = 0.18f, color = Color.White) }
                    }
                }
                DSFittingText(dsFormat.shortDate(group.takenAt), DS.Type.caption, color = DS.Palette.textSecondary, minScale = 0.85f)
            }
            HeaderButton(stringResource(R.string.keep_all), Swatch.Keep, DSGlyph.Check, onKeepAll)
            if (marked > 0) HeaderButton(stringResource(R.string.delete_4, marked), Swatch.Delete, proIcon(DSGlyph.Trash)) { if (!isDeleting) onDelete() }
            else HeaderButton(stringResource(R.string.select), Swatch.Ocean, null, onSelect)
        }
        LazyRow(contentPadding = PaddingValues(horizontal = DS.Space.screen), horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
            items(group.photos, key = { it.id }) { photo ->
                val isBest = photo.id == group.bestId
                val size = dsFormat.bytes(photo.bytes)
                SelectablePhotoCard(
                    photo, photo.id in board.selection, { onToggle(photo) }, { onHold(photo) }, Modifier.fillParentMaxWidth(0.4f).animateItem(), isBest,
                    "${if (isBest) stringResource(R.string.best_photo, stringResource(group.reason.title).lowercase()) else stringResource(R.string.photo_2)}, $size",
                )
            }
        }
    }
}

@Composable
private fun HeaderButton(title: String, swatch: Swatch, icon: DSGlyph?, onClick: () -> Unit) =
    DSPillButton(title, onClick, ground = swatch.soft, ink = swatch.ink, icon = icon, height = 36.dp)

private val BestReason.title: Int
    get() = when (this) {
        BestReason.Favorite -> R.string.favorited
        BestReason.Resolution -> R.string.higher_resolution
        BestReason.LessCompressed -> R.string.less_compressed
        BestReason.Original -> R.string.original
        BestReason.Sharper -> R.string.sharpest
        BestReason.Faces -> R.string.best_faces
        BestReason.Aesthetics -> R.string.best_shot
        BestReason.FirstShot -> R.string.first_shot
        BestReason.ChosenByUser -> R.string.your_choice
    }

/** The title: the open tab with a chevron, and where the pass is under it. */
@Composable
private fun TabButton(tab: SimilarTab, detail: String?, isRefreshing: Boolean, isOpen: Boolean, onClick: () -> Unit) {
    val turn by animateFloatAsState(if (isOpen) -180f else 0f, DS.Motion.press(), label = "chevron")
    Column(Modifier.dsPressable(pressedScale = 0.94f, onClick = onClick).heightIn(min = 44.dp), Arrangement.Center, Alignment.CenterHorizontally) {
        Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
            DSText(stringResource(tab.title), DS.Type.headline, maxLines = 1)
            DSIcon(DSGlyph.ChevronDown, Modifier.graphicsLayer { rotationZ = turn }, 13.dp, 0.16f, DS.Palette.textSecondary)
            if (isRefreshing) DSSpinner(size = 13.dp)
        }
        if (detail != null) DSText(detail, DS.Type.rounded(12, FontWeight.SemiBold, digits = true), color = DS.Palette.textSecondary, maxLines = 1)
    }
}

internal val SimilarTab.title: Int get() = if (this == SimilarTab.Duplicates) R.string.duplicates else R.string.similar_2

/** Drops from the title: the two tabs as tiles. */
@Composable
private fun BoxScope.TabPanelLayer(isOpen: Boolean, state: SimilarState, onClose: () -> Unit, onSelect: (SimilarTab) -> Unit) {
    AnimatedVisibility(isOpen, enter = fadeIn(), exit = fadeOut()) {
        Box(Modifier.fillMaxSize().background(DS.Palette.scrim).clickable(null, null, onClick = onClose))
    }
    AnimatedVisibility(
        isOpen, Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 60.dp, start = DS.Space.s, end = DS.Space.s),
        fadeIn() + scaleIn(DS.Motion.springOf(0.42f, 0.82f), 0.86f, TransformOrigin(0.5f, 0f)), fadeOut() + scaleOut(targetScale = 0.92f, transformOrigin = TransformOrigin(0.5f, 0f)),
    ) {
        Row(
            Modifier.fillMaxWidth().background(DS.Palette.surface, DS.Shape.xl).border(1.dp, DS.Palette.stroke, DS.Shape.xl).padding(DS.Space.s),
            Arrangement.spacedBy(DS.Space.xs),
        ) {
            for (tab in SimilarTab.entries) {
                val isSelected = tab == state.tab
                val count = state.board.groups(tab).size
                val ink = if (isSelected) Swatch.Lagoon.onFill else DS.Palette.textPrimary
                Column(
                    Modifier.weight(1f).semantics { selected = isSelected }.dsPressable(pressedScale = 0.95f) { onSelect(tab) }
                        .background(if (isSelected) Swatch.Lagoon.fill else DS.Palette.surfaceMuted, DS.Shape.l).padding(DS.Space.s),
                ) {
                    Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                        DSIcon(if (tab == SimilarTab.Duplicates) DSGlyph.Copies else DSGlyph.Sparkle, size = 24.dp, weight = 0.11f, color = if (isSelected) ink else Swatch.Lagoon.ink)
                        if (isSelected) DSIcon(DSGlyph.Check, size = 16.dp, weight = 0.15f, color = ink)
                    }
                    DSFittingText(stringResource(tab.title), DS.Type.rounded(16), Modifier.padding(top = DS.Space.xl), ink)
                    DSText(
                        if (count == 0) stringResource(R.string.sorted) else pluralStringResource(R.plurals.groups, count, count),
                        DS.Type.rounded(12, FontWeight.SemiBold, digits = true), color = if (isSelected) ink else DS.Palette.textSecondary,
                    )
                }
            }
        }
    }
}
