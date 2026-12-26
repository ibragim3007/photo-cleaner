package com.cleanme.core.ui.deck

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSMiniRing
import com.cleanme.core.designsystem.component.DSSecondaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.resources.R
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.mode.swatch

/**
 * A swipe pass over a grid's items. The grid and the deck share the selection; only the order and
 * the undo history belong here. Survives a rescan: swiped cards stay swiped, new ones go at the end.
 */
@Stable
class SwipeReviewSession {
    private data class Step(val id: Long, val direction: SwipeDirection, val wasSelected: Boolean)

    private data class Pass(val key: String = "", val order: List<Long> = emptyList(), val history: List<Step> = emptyList())

    private var pass by mutableStateOf(Pass())

    val done: Int get() = pass.history.size
    val total: Int get() = pass.order.size
    val canUndo: Boolean get() = pass.history.isNotEmpty()
    val isOver: Boolean get() = done == total

    fun isReady(key: String): Boolean = pass.key == key
    fun visible(limit: Int): List<Long> = pass.order.drop(done).take(limit)

    /** [key] is the tab or filter: a new one starts a new pass, the same one updates its cards. */
    fun prepare(key: String, ids: List<Long>) {
        if (key != pass.key) {
            pass = Pass(key, ids)
            return
        }
        val present = ids.toSet()
        if (present.size == pass.order.size && pass.order.all { it in present }) return
        val known = pass.order.toSet()
        pass = Pass(key, pass.order.filter { it in present } + ids.filter { it !in known }, pass.history.filter { it.id in present })
    }

    fun restart() {
        pass = pass.copy(history = emptyList())
    }

    /** A card left the library mid-pass (hidden in the vault): it goes at once, without a step. */
    fun drop(id: Long) {
        pass = pass.copy(order = pass.order - id, history = pass.history.filter { it.id != id })
    }

    /** Ignores a second throw of the same card. */
    fun record(id: Long, direction: SwipeDirection, wasSelected: Boolean): Boolean {
        if (pass.order.getOrNull(done) != id) return false
        pass = pass.copy(history = pass.history + Step(id, direction, wasSelected))
        return true
    }

    /** Takes the last swipe back: its card, its direction, and whether it was selected before. */
    fun popLast(): Triple<Long, SwipeDirection, Boolean>? {
        val step = pass.history.lastOrNull() ?: return null
        pass = pass.copy(history = pass.history.dropLast(1))
        return Triple(step.id, step.direction, step.wasSelected)
    }
}

/**
 * Swipe deck over a grid's selection. [picks] is the direction that ticks an item: left where the
 * grid picks what to delete, right where it picks what to compress. Then [finish] takes over.
 */
@Composable
fun SelectionSwipe(
    session: SwipeReviewSession,
    key: String,
    cards: List<SwipeCard>,
    style: SwipeDeckStyle,
    picks: SwipeDirection,
    isSelected: (Long) -> Boolean,
    onSelect: (Long, Boolean) -> Unit,
    modifier: Modifier = Modifier,
    caption: ((SwipeCard, SwipeDirection) -> String?)? = null,
    onHide: (suspend (SwipeCard) -> Boolean)? = null,
    media: @Composable BoxScope.(SwipeCard, Boolean) -> Unit = { _, _ -> },
    finish: @Composable () -> Unit,
) {
    LaunchedEffect(key, cards) { session.prepare(key, cards.map { it.id }) }
    if (!session.isReady(key)) return
    AnimatedContent(
        session.isOver, modifier.fillMaxSize(),
        transitionSpec = { (scaleIn(DS.Motion.standard(), 0.92f) + fadeIn()) togetherWith fadeOut() }, label = "review",
    ) { isOver ->
        if (isOver) finish() else {
            val visible = session.visible(DECK_DEPTH).mapNotNull { id -> cards.firstOrNull { it.id == id } }
            SwipeDeck(
                visible, style,
                onSwipe = { card, direction ->
                    if (session.record(card.id, direction, isSelected(card.id))) onSelect(card.id, direction == picks)
                },
                canUndo = session.canUndo,
                onUndo = {
                    session.popLast()?.let { (id, direction, wasSelected) ->
                        onSelect(id, wasSelected)
                        direction
                    }
                },
                caption = caption,
                onHide = onHide?.let { hide -> { card -> hide(card).also { if (it) session.drop(card.id) } } },
                media = media,
            )
        }
    }
}

/** End of a swipe pass: what it came to, the mode's main action, and the way back to the grid. */
@Composable
fun SwipeReviewFinish(
    mode: AppMode,
    title: String,
    message: String,
    onUndo: (() -> Unit)?,
    onRestart: () -> Unit,
    onGrid: () -> Unit,
    actions: @Composable ColumnScope.() -> Unit,
) {
    val haptics = LocalHaptics.current
    Column(
        Modifier.fillMaxSize().navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.l),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(Modifier.weight(1f))
        Box(Modifier.dsTile(mode.swatch).padding(DS.Space.xl)) { ModeIllustration(mode, 132.dp) }
        Spacer(Modifier.padding(DS.Space.s))
        DSFittingText(title, DS.Type.display, align = TextAlign.Center, maxLines = 2)
        DSText(message, DS.Type.callout, Modifier.padding(top = DS.Space.xs), DS.Palette.textSecondary, TextAlign.Center)
        Spacer(Modifier.weight(1f))
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.s), horizontalAlignment = Alignment.CenterHorizontally) {
            actions()
            DSSecondaryButton(stringResource(R.string.open_as_grid), onGrid, icon = DSGlyph.Grid)
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.l)) {
                if (onUndo != null) {
                    Quiet(stringResource(R.string.undo_last), DSGlyph.Undo) {
                        haptics.play(DSHaptics.Pattern.Undo)
                        onUndo()
                    }
                }
                Quiet(stringResource(R.string.start_over_2), DSGlyph.Restart) {
                    haptics.play(DSHaptics.Pattern.Deal)
                    onRestart()
                }
            }
        }
    }
}

@Composable
private fun Quiet(title: String, glyph: DSGlyph, onClick: () -> Unit) {
    DSIconText(glyph, title, DS.Type.caption, Modifier.dsPressable(onClick = onClick).padding(DS.Space.xs), DS.Palette.textSecondary)
}

/** “12 of 40” with a small ring, in the top bar of a pass. */
@Composable
fun SwipeCountHeader(done: Int, total: Int, mode: AppMode, modifier: Modifier = Modifier) {
    Row(modifier, Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically) {
        DSMiniRing(if (total > 0) done.toFloat() / total else 0f, Modifier.size(22.dp), mode.swatch, 3.dp)
        DSText(
            stringResource(R.string.of_2, (done + 1).coerceAtMost(total), total),
            DS.Type.headline.copy(fontFeatureSettings = "tnum"), maxLines = 1,
        )
    }
}
