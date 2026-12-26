package com.cleanme.feature.tournament

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSProgressBar
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalSeenFlags
import com.cleanme.core.ui.gift.ConfettiBurst
import com.cleanme.core.ui.gift.rememberSeconds
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.media.rememberMediaSharer
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** What's on the board. Lags behind the match for a moment after an answer. */
private data class Board(
    val pair: List<Long> = emptyList(),
    val upNext: List<Long> = emptyList(),
    val champion: Long? = null,
    val wins: Int = 0,
    /** Shots left in the cup's round. */
    val roundSize: Int? = null,
    val played: Int = 0,
    val total: Int = 1,
    val winner: Long? = null,
    /** Shots that lost: a series. */
    val lost: Int = 0,
    val cup: Int? = null,
)

private fun board(state: TournamentState, kind: MatchKind): Board = when (kind) {
    MatchKind.Series -> state.matches.series?.let { match ->
        val now = match.standing
        Board(now.pair, now.waiting.take(2), now.champion, now.wins, null, match.played, match.total, now.winner, now.lost.size)
    }
    MatchKind.Cup -> state.matches.cup?.let { match ->
        val now = match.standing
        Board(now.pair, now.upNext, roundSize = now.roundSize, played = now.playedInRound, total = now.duelsInRound, winner = now.winner, cup = match.size)
    }
} ?: Board()

/**
 * A match, full screen: two photos, one tap. The answer is saved at once; the board only shows it for
 * a beat before the next pair, and the winner's screen closes the match.
 */
@Composable
internal fun MatchCover(model: TournamentViewModel, state: TournamentState, kind: MatchKind, onClose: () -> Unit) {
    val tournament = model.tournament
    val haptics = LocalHaptics.current
    val flags = LocalSeenFlags.current
    val scope = rememberCoroutineScope()
    val current = board(state, kind)
    val latest by rememberUpdatedState(current)
    var board by remember { mutableStateOf(current) }
    var picked by remember { mutableStateOf(emptySet<Long>()) }
    var advance by remember { mutableStateOf<Job?>(null) }
    /** The cup's round being announced. */
    var announced by remember { mutableStateOf(if (kind == MatchKind.Cup && current.played == 0) current.roundSize else null) }
    var isReviewing by remember { mutableStateOf(false) }
    var showsHint by remember { mutableStateOf(!flags.isSeen(HINT)) }
    val close = {
        advance?.cancel()
        tournament.leave(kind)
        onClose()
    }

    fun show(next: Board) {
        if (next.winner == null && next.pair.size < 2) return close()
        val startsRound = next.winner == null && next.played == 0 && next.roundSize != board.roundSize
        picked = emptySet()
        board = next
        if (startsRound) announced = next.roundSize
        if (next.winner != null) haptics.play(DSHaptics.Pattern.Save) else if (startsRound) haptics.play(DSHaptics.Pattern.Deal)
    }

    /** Lights the answer up, then shows what comes after it. */
    fun answer(ids: Set<Long>, pattern: DSHaptics.Pattern, play: () -> Unit) {
        if (picked.isNotEmpty() || announced != null || board.winner != null) return
        haptics.play(pattern)
        picked = ids
        play()
        advance = scope.launch {
            delay(230)
            flags.markSeen(HINT)
            showsHint = false
            show(latest)
        }
    }

    LaunchedEffect(announced) { if (announced != null) { delay(1100); announced = null } }
    DSCover(close) {
        Column(Modifier.dsScreen().statusBarsPadding().navigationBarsPadding()) {
            Column(Modifier.padding(horizontal = DS.Space.screen, vertical = DS.Space.xs), Arrangement.spacedBy(DS.Space.s)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    DSIconButton(DSGlyph.Cross, stringResource(R.string.close), close, size = DS.Size.iconBadge, ground = DS.Palette.surfaceMuted)
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                        if (board.winner == null) {
                            DSText(board.roundSize?.let { stringResource(roundName(it)) } ?: stringResource(R.string.similar_shots_2), DS.Type.headline)
                            DSText(
                                stringResource(R.string.of_2, minOf(board.played + 1, board.total), board.total), DS.Type.caption.copy(fontFeatureSettings = "tnum"), color = DS.Palette.textSecondary,
                            )
                        }
                    }
                    if (state.canUndo(kind)) {
                        DSIconButton(DSGlyph.Undo, stringResource(R.string.undo), {
                            advance?.cancel()
                            haptics.play(DSHaptics.Pattern.SwipeUndo)
                            tournament.undo(kind)
                            picked = emptySet()
                            announced = null
                            board = board(tournament.state.value, kind)
                        }, size = DS.Size.iconBadge, ground = DS.Palette.surfaceMuted)
                    } else {
                        Spacer(Modifier.size(DS.Size.iconBadge))
                    }
                }
                if (board.winner == null) DSProgressBar(board.played.toFloat() / board.total.coerceAtLeast(1), Modifier.fillMaxWidth(), 6.dp)
            }
            AnimatedContent(board.winner, Modifier.weight(1f), label = "winner", transitionSpec = { (fadeIn() + scaleIn(initialScale = 0.96f)) togetherWith fadeOut() }) { winner ->
                if (winner != null) {
                    WinnerView(state, state.photos[winner], board.cup, board.lost > 0, { isReviewing = true }, {
                        val hasStarted = if (kind == MatchKind.Series) tournament.startSeries() else tournament.startCup()
                        if (!hasStarted) close() else {
                            // So the first round is announced again.
                            board = board.copy(roundSize = null)
                            show(board(tournament.state.value, kind))
                        }
                    }, close)
                } else {
                    Box {
                        Column(Modifier.fillMaxSize().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.xs), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
                            DuelBoard(state, board, picked, kind == MatchKind.Series, Modifier.weight(1f)) { id ->
                                answer(setOf(id), DSHaptics.Pattern.SwipeKeep) { tournament.pick(id, kind) }
                            }
                            if (showsHint) DSText(stringResource(R.string.tap_the_better_photo_pinch_to), DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
                            if (kind == MatchKind.Series) {
                                DSPlainButton(stringResource(R.string.keep_both), { answer(board.pair.toSet(), DSHaptics.Pattern.SwipeSave, tournament::keepBoth) }, ink = DS.Palette.accentInk)
                            }
                        }
                        // Up-next photos load behind the pair, so a duel never waits for the picture.
                        Row(Modifier.size(1.dp).alpha(0f)) { board.upNext.mapNotNull(state.photos::get).forEach { MediaImage(it, SHARP, Modifier.size(1.dp)) } }
                        RoundAnnouncement(announced) { announced = null }
                    }
                }
            }
        }
    }
    if (isReviewing) ReviewCover(model, state) { isReviewing = false }
}

private const val HINT = "tournament.pick"
private val SHARP = 560.dp

/** “Round of 16 · 16 photos left” between rounds. A tap skips it. */
@Composable
private fun RoundAnnouncement(size: Int?, onSkip: () -> Unit) {
    var shown by remember { mutableIntStateOf(size ?: 2) }
    if (size != null) shown = size
    AnimatedVisibility(size != null, enter = fadeIn(), exit = fadeOut()) {
        Column(
            Modifier.fillMaxSize().background(DS.Palette.background).clickable(null, null, onClick = onSkip), Arrangement.spacedBy(DS.Space.xs, Alignment.CenterVertically),
            Alignment.CenterHorizontally,
        ) {
            DSText(stringResource(roundName(shown)), DS.Type.display)
            DSText(pluralStringResource(R.plurals.photos_left, shown, shown), DS.Type.body, color = DS.Palette.textSecondary)
        }
    }
}

/**
 * The two photos of a duel. A tap picks the better one; a pinch looks closer, at both at once in a
 * series, so the same spot can be compared.
 */
@Composable
private fun DuelBoard(state: TournamentState, board: Board, picked: Set<Long>, zoomsTogether: Boolean, modifier: Modifier, onPick: (Long) -> Unit) {
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current
    val zoom = remember { Animatable(1f) }
    var zoomedId by remember { mutableStateOf<Long?>(null) }
    var origin by remember { mutableStateOf(TransformOrigin.Center) }
    BoxWithConstraints(modifier.fillMaxWidth(), Alignment.Center) {
        val ratios = board.pair.map { state.photos[it]?.aspectRatio ?: 0.75f }
        val layout = DuelLayout.of(Size(constraints.maxWidth.toFloat(), constraints.maxHeight.toFloat()), ratios.getOrElse(0) { 0.75f }, ratios.getOrElse(1) { 0.75f }, with(density) { DS.Space.s.toPx() })
        val slot: @Composable (Int, Size) -> Unit = { index, size ->
            Box(with(density) { Modifier.size(size.width.toDp(), size.height.toDp()) }) {
                // The slot stays, the photo in it changes.
                AnimatedContent(
                    board.pair.getOrNull(index), label = "slot",
                    transitionSpec = { (fadeIn() + scaleIn(initialScale = 0.88f)) togetherWith (fadeOut() + scaleOut(targetScale = 0.92f)) },
                ) { id ->
                    val photo = id?.let(state.photos::get)
                    if (id == null || photo == null) return@AnimatedContent
                    val isPicked = id in picked
                    val out by animateFloatAsState(if (picked.isNotEmpty() && !isPicked) 1f else 0f, tween(140), label = "out")
                    val label = stringResource(if (index == 0) R.string.first_photo else R.string.second_photo)
                    Box(
                        Modifier.fillMaxSize().graphicsLayer { scaleX = 1 - 0.06f * out; scaleY = scaleX; alpha = 1 - 0.7f * out }
                            .clip(DS.Shape.l).background(DS.Palette.surfaceMuted).semantics { contentDescription = label }
                            .pointerInput(id) { detectTapGestures { onPick(id) } }
                            .pointerInput(id) {
                                awaitEachGesture {
                                    awaitFirstDown(requireUnconsumed = false)
                                    do {
                                        val event = awaitPointerEvent()
                                        if (event.changes.count { it.pressed } >= 2) {
                                            if (zoom.value == 1f) {
                                                val at = event.calculateCentroid()
                                                origin = TransformOrigin(at.x / this.size.width, at.y / this.size.height)
                                                zoomedId = id
                                            }
                                            val next = (zoom.value * event.calculateZoom()).coerceIn(1f, 5f)
                                            scope.launch { zoom.snapTo(next) }
                                            event.changes.forEach { it.consume() }
                                        }
                                    } while (event.changes.any { it.pressed })
                                    if (zoom.value > 1f) scope.launch { zoom.animateTo(1f, DS.Motion.springOf(0.35f, 0.85f)) }
                                }
                            },
                    ) {
                        MediaImage(photo, SHARP, Modifier.fillMaxSize().graphicsLayer {
                            if (zoomsTogether || zoomedId == id) {
                                scaleX = zoom.value
                                scaleY = zoom.value
                                transformOrigin = origin
                            }
                        })
                        Box(Modifier.fillMaxSize().border(if (isPicked) 4.dp else 1.dp, if (isPicked) Swatch.Gold.fill else DS.Palette.hairline, DS.Shape.l))
                        if (board.champion == id && board.wins > 0) Crown(board.wins, Modifier.padding(DS.Space.s), isLarge = true)
                    }
                }
            }
        }
        if (layout.isStacked) {
            Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s), horizontalAlignment = Alignment.CenterHorizontally) { slot(0, layout.first); slot(1, layout.second) }
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) { slot(0, layout.first); slot(1, layout.second) }
        }
    }
}

/**
 * The best shot, crowned. After a series: what goes for deletion and the next series. After a cup: the
 * photo is in the hall, share it or play again.
 */
@Composable
private fun WinnerView(state: TournamentState, photo: MediaItem?, cup: Int?, hasLosers: Boolean, onReview: () -> Unit, onNext: () -> Unit, onClose: () -> Unit) {
    val scope = rememberCoroutineScope()
    val sharer = rememberMediaSharer()
    val reduceMotion = LocalReduceMotion.current
    // Every shot of the series was spared: there's no best one to crown.
    val hasBest = cup != null || hasLosers
    val crown = remember { Animatable(if (reduceMotion) 1f else 0f) }
    val time = rememberSeconds(cup != null)
    val start = remember { time.value }
    LaunchedEffect(Unit) { delay(250); crown.animateTo(1f, DS.Motion.springOf(0.5f, 0.55f)) }
    Box {
        Column(Modifier.fillMaxSize().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.xs), Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally) {
            Box(Modifier.weight(1f).fillMaxWidth().padding(top = 32.dp), Alignment.Center) {
                val ratio = photo?.aspectRatio ?: 0.75f
                Box(Modifier.aspectRatio(ratio, matchHeightConstraintsFirst = ratio < 1)) {
                    Box(Modifier.fillMaxSize().clip(DS.Shape.xl).background(DS.Palette.surfaceMuted).border(if (hasBest) 4.dp else 0.dp, if (hasBest) Swatch.Gold.fill else Color.Transparent, DS.Shape.xl)) {
                        photo?.let { MediaImage(it, SHARP, Modifier.fillMaxSize()) }
                    }
                    if (hasBest) {
                        Box(
                            Modifier.align(Alignment.TopCenter).graphicsLayer { translationY = (-90 + 58 * crown.value).dp.toPx(); alpha = crown.value.coerceIn(0f, 1f) }
                                .background(DS.Palette.background, CircleShape).padding(4.dp).size(56.dp).background(Swatch.Gold.fill, CircleShape),
                            Alignment.Center,
                        ) { DSIcon(DSGlyph.CrownFill, size = 28.dp, color = Swatch.Gold.onFill) }
                    }
                }
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
                DSText(stringResource(if (cup != null) R.string.cup_winner else if (hasBest) R.string.best_shot else R.string.kept_them_all), DS.Type.display, align = TextAlign.Center)
                if (cup != null) DSText(stringResource(R.string.best_of_now_in_the_hall, cup), DS.Type.body, color = DS.Palette.textSecondary, align = TextAlign.Center)
            }
            Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
                if (cup != null) {
                    DSPrimaryButton(stringResource(R.string.play_another_cup), onNext)
                    DSPlainButton(stringResource(R.string.share_2), { photo?.let { scope.launch { sharer.share(it) } } }, enabled = photo != null, ink = DS.Palette.accentInk)
                } else {
                    when {
                        state.ready.isNotEmpty() -> DSPrimaryButton(stringResource(R.string.next_series), onNext)
                        state.isSearching -> DSPrimaryButton(stringResource(R.string.searching), {}, enabled = false, isLoading = true)
                        else -> DSPrimaryButton(stringResource(R.string.done), onClose)
                    }
                    // Keeps its place when empty, so the button above doesn't move.
                    val count = state.marked.size
                    DSPlainButton(
                        stringResource(R.string.for_deletion_2, count, dsFormat.bytes(state.markedBytes)), onReview, Modifier.alpha(if (count > 0) 1f else 0f), enabled = count > 0, ink = DS.Palette.accentInk,
                    )
                }
            }
        }
        if (cup != null && !reduceMotion) ConfettiBurst({ time.value - start }, Modifier.fillMaxSize(), 70)
    }
}
