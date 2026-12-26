package com.cleanme.feature.tournament

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSBottomBar
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSEmptyState
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSectionHeader
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSToast
import com.cleanme.core.designsystem.component.DSToastHost
import com.cleanme.core.designsystem.component.DSToastState
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.component.dsRowClick
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.cleanup.QueueCell
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.media.MediaViewer
import com.cleanme.core.ui.media.MediaViewerAction
import com.cleanme.core.ui.media.PhotoAccessGate
import com.cleanme.core.ui.media.rememberMediaSharer
import com.cleanme.core.ui.mode.title
import com.cleanme.core.ui.premium.proIcon
import com.cleanme.core.ui.premium.rememberProGate
import com.cleanme.feature.tournament.engine.CupMatch
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.launch

@HiltViewModel
class TournamentViewModel @Inject constructor(val tournament: Tournament, private val strings: Strings) : ViewModel() {
    val state = tournament.state
    val toast = DSToastState()

    fun load() = viewModelScope.launch { tournament.load() }

    fun deleteMarked(onDone: () -> Unit) = viewModelScope.launch {
        val gone = tournament.deleteMarked()
        if (gone.isEmpty()) return@launch
        onDone()
        toast.show(DSToast(DSGlyph.Trash, strings.plural(R.plurals.deleted_photos_2, gone.size, gone.size, strings.format.bytes(gone.sumOf { it.bytes })), Swatch.Delete))
    }
}

/** From the loudest to the quietest: the next series of similar shots, a cup to play, the winners' hall. */
@Composable
fun TournamentScreen() {
    PhotoAccessGate(stringResource(R.string.allow_full_access_to_your_library_in_settings), Swatch.Sunset, Modifier.background(DS.Palette.background)) { TournamentContent() }
}

@Composable
private fun TournamentContent() {
    val model = hiltViewModel<TournamentViewModel>()
    val state by model.state.collectAsStateWithLifecycle()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    var match by rememberSaveable { mutableStateOf<MatchKind?>(null) }
    var isReviewing by rememberSaveable { mutableStateOf(false) }
    var openedId by remember { mutableStateOf<Long?>(null) }
    LifecycleResumeEffect(Unit) {
        if (match == null) model.load()
        onPauseOrDispose { }
    }
    Box(Modifier.dsScreen()) {
        Column(Modifier.fillMaxSize()) {
            DSTopBar(stringResource(AppMode.Tournament.title), navigator::back)
            if (state.isLoading) {
                Box(Modifier.fillMaxSize(), Alignment.Center) { DSSpinner(size = 28.dp) }
                return@Column
            }
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.xs, bottom = DS.Space.xxl),
                Arrangement.spacedBy(DS.Space.grid),
            ) {
                SeriesCard(state, Modifier.dsAppear(0)) { haptics.play(DSHaptics.Pattern.Tap); if (model.tournament.startSeries()) match = MatchKind.Series }
                AnimatedVisibility(state.marked.isNotEmpty(), enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically()) {
                    Row(
                        Modifier.fillMaxWidth().clip(DS.Shape.l).background(DS.Palette.surfaceMuted).dsRowClick { isReviewing = true }.padding(horizontal = DS.Space.s, vertical = 10.dp),
                        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
                    ) {
                        DSGlyphBadge(DSGlyph.Trash, swatch = Swatch.Delete)
                        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                            DSText(stringResource(R.string.for_deletion), DS.Type.headline)
                            DSText(pluralStringResource(R.plurals.photos, state.marked.size, state.marked.size), DS.Type.caption, color = DS.Palette.textSecondary)
                        }
                        DSText(dsFormat.bytes(state.markedBytes), DS.Type.headline.copy(fontFeatureSettings = "tnum"), maxLines = 1)
                        DSIcon(DSGlyph.ChevronRight, size = 13.dp, weight = 0.15f, color = DS.Palette.textTertiary)
                    }
                }
                CupCard(state, model.tournament, Modifier.dsAppear(1), { haptics.play(DSHaptics.Pattern.Tap); match = MatchKind.Cup }) {
                    haptics.play(DSHaptics.Pattern.Tap)
                    if (model.tournament.startCup()) match = MatchKind.Cup
                }
                Hall(state, Modifier.padding(top = DS.Space.s).dsAppear(2)) { openedId = it }
            }
        }
        DSToastHost(model.toast)
    }
    match?.let { kind -> MatchCover(model, state, kind) { match = null } }
    if (isReviewing) ReviewCover(model, state) { isReviewing = false }
    openedId?.let { id ->
        val sharer = rememberMediaSharer()
        val scope = rememberCoroutineScope()
        DSCover({ openedId = null }) {
            MediaViewer(
                state.hall.map { it.second }, id, { openedId = null },
                listOf(
                    MediaViewerAction(DSGlyph.Share, R.string.share_2) { item -> scope.launch { sharer.share(item) } },
                    MediaViewerAction(DSGlyph.Star, R.string.remove_from_hall) { item -> haptics.play(DSHaptics.Pattern.Tap); model.tournament.removeFromHall(item.id) },
                ),
            )
        }
    }
}

@Composable
private fun Card(modifier: Modifier, content: @Composable ColumnScope.() -> Unit) = Column(
    modifier.fillMaxWidth().background(DS.Palette.surfaceMuted, DS.Shape.xl).padding(DS.Space.m), Arrangement.spacedBy(DS.Space.m), Alignment.CenterHorizontally, content,
)

/** The next series, with its own shots: the one loud thing on the screen. */
@Composable
private fun SeriesCard(state: TournamentState, modifier: Modifier, onStart: () -> Unit) {
    // The unfinished one first.
    val shots = state.matches.series?.shots ?: state.ready.firstOrNull()
    Card(modifier) {
        when {
            shots != null -> {
                // Two shots leaning on each other: that's what the match is.
                Row(Modifier.height(168.dp), Arrangement.spacedBy((-18).dp), Alignment.CenterVertically) {
                    shots.take(2).forEachIndexed { index, id ->
                        Box(
                            Modifier.graphicsLayer { rotationZ = if (index == 0) -6f else 6f }.background(DS.Palette.surfaceMuted, DS.Shape.of(18.dp)).padding(4.dp)
                                .size(112.dp, 148.dp).clip(DS.Shape.m).background(DS.Palette.surfacePressed),
                        ) { state.photos[id]?.let { MediaImage(it, 180.dp, Modifier.fillMaxSize()) } }
                    }
                }
                Titles(pluralStringResource(R.plurals.similar_shots, shots.size, shots.size), stringResource(R.string.pick_the_better_of_two_until))
                DSPrimaryButton(stringResource(if (state.matches.series?.canUndo == true) R.string.text_continue else R.string.start), onStart)
            }
            state.isSearching -> {
                Box(Modifier.height(168.dp), Alignment.Center) { DSSpinner(size = 28.dp) }
                Titles(stringResource(R.string.looking_for_similar_shots), stringResource(R.string.it_only_takes_a_moment))
            }
            else -> {
                DSGlyphBadge(DSGlyph.Sparkle, Modifier.padding(top = DS.Space.xs), Swatch.Keep, DS.Size.iconBadgeLarge)
                Titles(stringResource(R.string.no_series_left), stringResource(R.string.new_similar_shots_will_show_up))
            }
        }
    }
}

@Composable
private fun Titles(title: String, detail: String) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
        DSText(title, DS.Type.title, align = TextAlign.Center)
        DSText(detail, DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
    }
}

/** A new cup, its size and the year it's drawn from, or the one left unfinished. */
@Composable
private fun CupCard(state: TournamentState, tournament: Tournament, modifier: Modifier, onContinue: () -> Unit, onStart: () -> Unit) {
    val haptics = LocalHaptics.current
    // With no series to play, the cup is the thing to do here.
    val isLoud = state.matches.series == null && state.ready.isEmpty() && !state.isSearching
    /** Setting up a new cup over an unfinished one, which stays until the new one starts. */
    var isReplacing by remember { mutableStateOf(false) }
    val cup = state.matches.cup?.takeIf { it.standing.winner == null }
    val size = state.cupSize
    val button: @Composable (String, () -> Unit) -> Unit = { title, onClick ->
        if (isLoud) DSPrimaryButton(title, onClick) else {
            Box(
                Modifier.dsPressable(onClick = onClick).fillMaxWidth().height(DS.Size.button).background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape),
                Alignment.Center,
            ) { DSText(title, DS.Type.button, color = DS.Palette.accentInk) }
        }
    }
    Card(modifier) {
        val isUnfinished = cup != null && !isReplacing
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
            DSGlyphBadge(DSGlyph.Trophy, swatch = Swatch.Gold)
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                DSText(if (isUnfinished) stringResource(R.string.cup_of, cup.size) else stringResource(R.string.cup), DS.Type.cardTitle)
                DSText(
                    when {
                        isUnfinished -> cup.standing.let { "${stringResource(roundName(it.roundSize))} · ${stringResource(R.string.of_2, it.playedInRound + 1, it.duelsInRound)}" }
                        size == null -> stringResource(R.string.needs_at_least_photos, CupMatch.Sizes.first())
                        else -> stringResource(R.string.random_photos_one_winner)
                    },
                    DS.Type.caption, color = DS.Palette.textSecondary,
                )
            }
        }
        if (isUnfinished) {
            button(stringResource(R.string.text_continue), onContinue)
            DSPlainButton(stringResource(R.string.new_cup), { isReplacing = true }, ink = DS.Palette.textSecondary)
            return@Card
        }
        if (size != null) {
            if (state.cupSizes.size > 1) {
                Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                    for (option in state.cupSizes) {
                        val isOn = option == size
                        Box(
                            Modifier.weight(1f).semantics { selected = isOn }.dsPressable { haptics.play(DSHaptics.Pattern.Select); tournament.chooseCupSize(option) }
                                .height(60.dp).background(DS.Palette.surface, DS.Shape.m)
                                .border(if (isOn) 2.dp else 1.dp, if (isOn) DS.Palette.accent else DS.Palette.hairline, DS.Shape.m),
                            Alignment.Center,
                        ) { DSText("$option", DS.Type.number, color = if (isOn) DS.Palette.textPrimary else DS.Palette.textSecondary) }
                    }
                }
            }
            if (state.years.size > 1) {
                LazyRow(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                    items(state.years.size + 1) { index ->
                        val year = state.years.getOrNull(index - 1)
                        val isOn = state.year == year
                        Box(
                            Modifier.semantics { selected = isOn }.dsPressable { haptics.play(DSHaptics.Pattern.Select); tournament.chooseYear(year) }
                                .height(44.dp).background(DS.Palette.surface, CircleShape)
                                .border(if (isOn) 2.dp else 1.dp, if (isOn) DS.Palette.accent else DS.Palette.hairline, CircleShape).padding(horizontal = DS.Space.s),
                            Alignment.Center,
                        ) {
                            DSText(year?.toString() ?: stringResource(R.string.all_time), DS.Type.callout, color = if (isOn) DS.Palette.accentInk else DS.Palette.textPrimary, weight = FontWeight.Medium)
                        }
                    }
                }
            }
            // The size is right above, unless there's nothing to choose from.
            button(if (state.cupSizes.size > 1) stringResource(R.string.start_cup) else stringResource(R.string.start_cup_of, size)) { isReplacing = false; onStart() }
        }
        if (cup != null) DSPlainButton(stringResource(R.string.back_to_the_cup_of, cup.size), { isReplacing = false }, ink = DS.Palette.textSecondary)
    }
}

/** “Round of 16”, “Semifinals”, “Final”. */
internal fun roundName(size: Int): Int = when {
    size <= 2 -> R.string.text_final
    size == 4 -> R.string.semifinals
    size == 8 -> R.string.quarterfinals
    size == 16 -> R.string.round_of_16
    size == 32 -> R.string.round_of_32
    size == 64 -> R.string.round_of_64
    else -> R.string.round_of_128
}

/** The winners of the cups, newest first. */
@Composable
private fun Hall(state: TournamentState, modifier: Modifier, onOpen: (Long) -> Unit) {
    val hall = state.hall
    Column(modifier, Arrangement.spacedBy(DS.Space.s)) {
        DSSectionHeader(stringResource(R.string.hall_of_fame), subtitle = if (hall.isEmpty()) stringResource(R.string.cup_winners_will_appear_here) else null)
        for (row in hall.chunked(3)) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                for ((entry, photo) in row) {
                    val label = stringResource(R.string.best_of, entry.cup)
                    Box(
                        Modifier.weight(1f).semantics { contentDescription = label }.dsPressable { onOpen(entry.id) }.aspectRatio(0.8f).clip(DS.Shape.m)
                            .background(DS.Palette.surfaceMuted).border(1.dp, DS.Palette.hairline, DS.Shape.m),
                    ) {
                        MediaImage(photo, 160.dp, Modifier.fillMaxSize())
                        Crown(entry.cup, Modifier.align(Alignment.BottomStart).padding(6.dp))
                    }
                }
                repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** A small gold capsule with a crown and a number: a cup's size or duels won in a row. */
@Composable
internal fun Crown(number: Int, modifier: Modifier = Modifier, isLarge: Boolean = false) {
    DSIconText(
        DSGlyph.CrownFill, "$number", DS.Type.rounded(if (isLarge) 15 else 11, FontWeight.ExtraBold, digits = true),
        modifier.background(Swatch.Gold.fill, CircleShape).padding(horizontal = if (isLarge) 10.dp else 7.dp, vertical = if (isLarge) 5.dp else 2.dp), Swatch.Gold.onFill,
        if (isLarge) 15.dp else 11.dp, 3.dp, 1,
    )
}

/** The losers, checked by eye before they go: a tap opens one, the arrow spares it, one red button. */
@Composable
internal fun ReviewCover(model: TournamentViewModel, state: TournamentState, onClose: () -> Unit) {
    val haptics = LocalHaptics.current
    val gate = rememberProGate(PaywallSource.TournamentDelete)
    val photos = state.marked
    var openedId by remember { mutableStateOf<Long?>(null) }
    DSCover(onClose) {
        Column(Modifier.dsScreen()) {
            DSTopBar(stringResource(R.string.for_deletion), onClose, backGlyph = DSGlyph.Cross)
            if (photos.isEmpty()) {
                Box(Modifier.fillMaxSize(), Alignment.Center) { DSEmptyState(DSGlyph.Check, stringResource(R.string.empty), stringResource(R.string.nothing_selected_for_deletion), swatch = Swatch.Keep) }
                return@Column
            }
            LazyVerticalGrid(
                GridCells.Fixed(3), Modifier.weight(1f), contentPadding = PaddingValues(DS.Space.screen, DS.Space.s), horizontalArrangement = Arrangement.spacedBy(DS.Space.xs),
                verticalArrangement = Arrangement.spacedBy(DS.Space.xs),
            ) {
                items(photos, key = { it.id }) { photo ->
                    QueueCell(
                        photo, stringResource(R.string.keep_2), { haptics.play(DSHaptics.Pattern.Undo); model.tournament.mark(photo.id, false) },
                        Modifier.animateItem().clickable { openedId = photo.id },
                    )
                }
            }
            DSBottomBar {
                DSPrimaryButton(
                    pluralStringResource(R.plurals.delete_photos_2, photos.size, photos.size, dsFormat.bytes(state.markedBytes)),
                    { gate(PaywallSubject.of(photos)) { model.deleteMarked { haptics.play(DSHaptics.Pattern.Delete); onClose() } } }, swatch = Swatch.Delete, icon = proIcon(),
                    enabled = !state.isDeleting, isLoading = state.isDeleting,
                )
            }
        }
        openedId?.let { id ->
            MediaViewer(photos, id, { openedId = null }, listOf(MediaViewerAction(DSGlyph.Undo, R.string.dont_delete) { haptics.play(DSHaptics.Pattern.Undo); model.tournament.mark(it.id, false) }))
        }
    }
}
