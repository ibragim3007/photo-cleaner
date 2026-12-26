package com.cleanme.core.ui.deck

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.resources.R

/**
 * Undo, delete and keep. Buttons are actions, not directions: with a custom layout a tap throws the
 * card where that swipe would.
 */
@Composable
internal fun DeckActionBar(
    style: SwipeDeckStyle,
    top: SwipeCard?,
    caption: ((SwipeCard, SwipeDirection) -> String?)?,
    boost: (intent: SwipeDirection) -> Float,
    canUndo: Boolean,
    /** Set while the trash hint is up: the button it talks about ripples. */
    pulse: Swatch?,
    onUndo: () -> Unit,
    onPress: (intent: SwipeDirection) -> Unit,
    trailing: (@Composable () -> Unit)?,
    modifier: Modifier = Modifier,
) {
    val main = if (style.middleButton != null) 60.dp else if (style.isMinimal) 64.dp else 72.dp

    @Composable
    fun decision(intent: SwipeDirection, size: Dp) {
        val look = style.look(intent)
        val line = top?.let { caption?.invoke(it, intent) }
        val label = stringResource(look.description)
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.height(main), Alignment.Center) {
                SwipeActionBadge(
                    look, size,
                    Modifier
                        .graphicsLayer { scaleX = 1 + 0.12f * boost(intent); scaleY = scaleX }
                        .semantics { contentDescription = label; line?.let { stateDescription = it } }
                        .dsPressable(top != null, 0.86f) { onPress(intent) },
                ) { boost(intent) }
            }
            if (caption != null) {
                DSText(line ?: " ", DS.Type.rounded(12, digits = true), Modifier.padding(top = 6.dp), look.swatch.ink, maxLines = 1)
            }
        }
    }

    val undo: @Composable () -> Unit = {
        val label = stringResource(R.string.undo)
        Box(Modifier.size(44.dp, main), Alignment.Center) {
            if (pulse != null) UndoPulse(pulse)
            Box(
                Modifier.size(44.dp).alpha(if (canUndo) 1f else DS.Alpha.disabled).semantics { contentDescription = label }
                    .dsPressable(canUndo, 0.9f, onClick = onUndo)
                    .background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape),
                Alignment.Center,
            ) { DSIcon(DSGlyph.Undo, size = 20.dp, weight = 0.12f) }
        }
    }
    Row(modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.Top) {
        undo()
        if (style.middleButton != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                decision(SwipeDirection.Left, main)
                Box(Modifier.width(68.dp), Alignment.TopCenter) { decision(style.middleButton, 48.dp) }
                decision(SwipeDirection.Right, main)
            }
        } else if (trailing != null) {
            decision(SwipeDirection.Left, main)
            decision(SwipeDirection.Right, main)
        } else {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xxxl)) {
                decision(SwipeDirection.Left, main)
                decision(SwipeDirection.Right, main)
            }
        }
        Box(Modifier.height(main).widthIn(min = 44.dp), Alignment.Center) { trailing?.invoke() ?: Spacer(Modifier.size(44.dp)) }
    }
}

/** A flat ring rippling out of the undo button while the hint points at it. */
@Composable
private fun UndoPulse(swatch: Swatch) {
    val phase by rememberInfiniteTransition(label = "pulse")
        .animateFloat(0f, 1f, infiniteRepeatable(tween(1600, easing = LinearEasing)), label = "pulse")
    val color = swatch.ink
    Canvas(Modifier.size(44.dp).graphicsLayer { scaleX = 1 + 0.5f * phase; scaleY = scaleX; alpha = 1 - phase }) {
        drawCircle(color, style = Stroke(2.dp.toPx()))
    }
}

/** Nothing is gone yet: it waits in the trash until checked, and undo brings it back. */
@Composable
internal fun SwipeTrashHintCard(hint: SwipeTrashHint, onClose: () -> Unit) {
    val message = stringResource(R.string.its_waiting_in_the_trash_at)
    Row(
        Modifier.fillMaxWidth().dsSurface(DS.Radius.l).padding(DS.Space.s),
        Arrangement.spacedBy(DS.Space.s),
    ) {
        DSGlyphBadge(DSGlyph.Trash, swatch = hint.swatch, size = 38.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            DSText(stringResource(hint.title), DS.Type.headline)
            DSText(stringResource(R.string.made_a_mistake_tap, message, "↶"), DS.Type.caption, color = DS.Palette.textSecondary)
        }
        DSIconButton(DSGlyph.Cross, stringResource(R.string.got_it), onClose, size = 26.dp, ground = DS.Palette.surfaceMuted, ink = DS.Palette.textSecondary)
    }
}

/** Opens everything the swipes marked: red counts deletions, violet what waits to be compressed. */
@Composable
fun SwipeTrashButton(count: Int, compressCount: Int, onOpen: () -> Unit, modifier: Modifier = Modifier) {
    val isEmpty = count == 0 && compressCount == 0
    val label = stringResource(R.string.marked_photos)
    Box(
        modifier.size(44.dp).alpha(if (isEmpty) DS.Alpha.disabled else 1f)
            .semantics { contentDescription = label; stateDescription = "$count" }
            .dsPressable(!isEmpty, 0.9f, onClick = onOpen)
            .background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape),
        Alignment.Center,
    ) {
        DSIcon(DSGlyph.Trash, size = 22.dp, weight = 0.09f)
        if (count > 0) CountChip(count, Swatch.Delete, Modifier.align(Alignment.TopEnd).offset(6.dp, (-8).dp))
        if (compressCount > 0) CountChip(compressCount, Swatch.Grape, Modifier.align(Alignment.BottomEnd).offset(7.dp, 8.dp), DSGlyph.Squeeze)
    }
}

@Composable
private fun CountChip(count: Int, swatch: Swatch, modifier: Modifier, icon: DSGlyph? = null) {
    Row(
        modifier.widthIn(min = 19.dp).height(19.dp).background(DS.Palette.background, CircleShape).padding(1.dp)
            .background(swatch.fill, CircleShape).padding(horizontal = 4.dp),
        Arrangement.Center, Alignment.CenterVertically,
    ) {
        if (icon != null) DSIcon(icon, size = 10.dp, weight = 0.16f, color = swatch.onFill)
        DSText(if (count > 99) "99+" else "$count", DS.Type.rounded(11, digits = true), color = swatch.onFill, maxLines = 1)
    }
}
