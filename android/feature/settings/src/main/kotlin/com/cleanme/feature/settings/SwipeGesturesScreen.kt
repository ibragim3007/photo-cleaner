package com.cleanme.feature.settings

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.animateOffsetAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.hilt.lifecycle.viewmodel.compose.hiltViewModel
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.swipe.SwipeGestures
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSPillButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsScreen
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.SwipeAction
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.model.SwipeGestureMap
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.deck.SwipeActionStyle
import com.cleanme.core.ui.deck.phrase
import com.cleanme.core.ui.deck.style
import com.cleanme.core.ui.media.bundledPicture
import com.cleanme.core.ui.mode.glyph
import com.cleanme.core.ui.mode.swatch
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject

@HiltViewModel
class SwipeGesturesViewModel @Inject constructor(val gestures: SwipeGestures) : ViewModel()

/**
 * What each of the four swipes does on the photo and video decks. A card sits in the middle with four of
 * the five actions around it, exactly where the finger would throw it. Tap a direction, then the action
 * it should carry: the two trade places, or the old one steps off the board, so every swipe always
 * means something.
 */
@Composable
fun SwipeGesturesScreen() {
    val model = hiltViewModel<SwipeGesturesViewModel>()
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val map by model.gestures.map.collectAsStateWithLifecycle()
    var selected by rememberSaveable { mutableStateOf(SwipeDirection.Left) }
    Column(Modifier.dsScreen()) {
        DSTopBar(stringResource(R.string.swipes_2), navigator::back) {
            if (!map.isStandard) DSPillButton(stringResource(R.string.reset), { haptics.play(DSHaptics.Pattern.Undo); model.gestures.reset() }, height = 34.dp)
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.s, bottom = DS.Space.xxl),
            Arrangement.spacedBy(DS.Space.xl), Alignment.CenterHorizontally,
        ) {
            Compass(map, selected, Modifier.dsAppear(0)) {
                if (it != selected) haptics.play(DSHaptics.Pattern.Tap)
                selected = it
            }
            Picker(map, selected, Modifier.dsAppear(1)) {
                haptics.play(DSHaptics.Pattern.Save)
                model.gestures.assign(it, selected)
            }
            DSText(stringResource(R.string.for_swipe_photos_and_swipe_videos), DS.Type.caption, Modifier.dsAppear(2), DS.Palette.textTertiary, TextAlign.Center)
        }
    }
}

private val SwipeDirection.x: Int get() = if (this == SwipeDirection.Left) -1 else if (this == SwipeDirection.Right) 1 else 0
private val SwipeDirection.y: Int get() = if (this == SwipeDirection.Up) -1 else if (this == SwipeDirection.Down) 1 else 0
private val SwipeDirection.chevron: DSGlyph
    get() = when (this) {
        SwipeDirection.Left -> DSGlyph.ChevronLeft
        SwipeDirection.Right -> DSGlyph.ChevronRight
        SwipeDirection.Up -> DSGlyph.ChevronUp
        SwipeDirection.Down -> DSGlyph.ChevronDown
    }

/** “Swipe left” and the five actions it can carry; the current one is filled. */
@Composable
private fun Picker(map: SwipeGestureMap, selected: SwipeDirection, modifier: Modifier, onAssign: (SwipeAction) -> Unit) {
    val current = map.action(selected)
    Column(modifier.fillMaxWidth().dsSurface().padding(DS.Space.s).padding(top = DS.Space.xxs), Arrangement.spacedBy(DS.Space.m), Alignment.CenterHorizontally) {
        DSIconText(selected.chevron, stringResource(R.string.swipe_2, stringResource(selected.phrase)), DS.Type.headline, iconSize = 14.dp, gap = DS.Space.xs)
        Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
            for (action in SwipeAction.entries) {
                val isOn = action == current
                val look = action.style
                val ground by animateColorAsState(if (isOn) look.swatch.soft else Color.Transparent, label = "ground")
                Column(
                    Modifier.weight(1f).semantics { this.selected = isOn }.dsPressable(pressedScale = 0.94f) { if (!isOn) onAssign(action) }.background(ground, DS.Shape.m).padding(vertical = DS.Space.s),
                    Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally,
                ) {
                    ActionBadge(look, isOn, 40.dp)
                    DSFittingText(
                        stringResource(look.label), DS.Type.caption.copy(fontWeight = FontWeight.SemiBold), color = if (isOn) DS.Palette.textPrimary else DS.Palette.textSecondary, minScale = 0.7f,
                        align = TextAlign.Center,
                    )
                }
            }
        }
    }
}

private const val CARD_WIDTH = 124
private const val CARD_HEIGHT = 166
private const val SLOT = 84
private const val GAP = 30

/** The card leans toward the chosen direction and takes its color; badges that trade places glide across. */
@Composable
private fun Compass(map: SwipeGestureMap, selected: SwipeDirection, modifier: Modifier, onSelect: (SwipeDirection) -> Unit) {
    val action = map.action(selected)
    val look = action.style
    val lean by animateOffsetAsState(Offset(selected.x.toFloat(), selected.y.toFloat()), DS.Motion.springOf(0.42f, 0.74f), label = "lean")
    val edge by animateColorAsState(look.swatch.fill, label = "edge")
    Box(modifier.size((CARD_WIDTH + 2 * (GAP + SLOT)).dp, (CARD_HEIGHT + 2 * (GAP + SLOT)).dp), Alignment.Center) {
        Box(
            Modifier.graphicsLayer {
                translationX = lean.x * 12.dp.toPx()
                translationY = lean.y * 12.dp.toPx()
                rotationZ = lean.x * 6
                transformOrigin = TransformOrigin(0.5f, 1f)
            }.size(CARD_WIDTH.dp, CARD_HEIGHT.dp).clip(DS.Shape.l).background(DS.Palette.surfaceMuted).border(3.dp, edge, DS.Shape.l),
            Alignment.Center,
        ) {
            Image(painterResource(bundledPicture("story_canoe")), null, Modifier.fillMaxSize().padding(3.dp).clip(DS.Shape.of(DS.Radius.l - 3.dp)), contentScale = ContentScale.Crop)
            AnimatedContent(look, label = "action", transitionSpec = { (scaleIn(initialScale = 0.6f) + fadeIn()) togetherWith (scaleOut(targetScale = 0.6f) + fadeOut()) }) { ActionBadge(it, true, 46.dp) }
        }
        for (direction in SwipeDirection.entries) {
            // The chosen arrow rides ahead of the leaning card instead of slipping under it.
            val push = if (direction == selected) 9 else 0
            DSIcon(
                direction.chevron, Modifier.offset((direction.x * (CARD_WIDTH / 2 + GAP / 2 + 2 + push)).dp, (direction.y * (CARD_HEIGHT / 2 + GAP / 2 + 2 + push)).dp), 16.dp, 0.15f,
                if (direction == selected) map.action(direction).style.swatch.ink else DS.Palette.textTertiary,
            )
        }
        // Keyed by action, so a swap moves the two badges instead of swapping their art.
        for (item in SwipeAction.entries) key(item) {
            val direction = map.direction(item)
            var last by remember { mutableStateOf(direction ?: SwipeDirection.Down) }
            if (direction != null) last = direction
            val place = Offset(last.x * (CARD_WIDTH / 2f + GAP + SLOT / 2f), last.y * (CARD_HEIGHT / 2f + GAP + SLOT / 2f))
            val at by animateOffsetAsState(place, DS.Motion.springOf(0.5f, 0.78f), label = "slot")
            AnimatedVisibility(direction != null, Modifier.offset(at.x.dp, at.y.dp), fadeIn(), fadeOut()) { Slot(item, last, last == selected) { onSelect(last) } }
        }
    }
}

@Composable
private fun Slot(action: SwipeAction, direction: SwipeDirection, isOn: Boolean, onClick: () -> Unit) {
    val look = action.style
    val shown by animateFloatAsState(if (isOn) 1f else 0f, DS.Motion.springOf(0.42f, 0.74f), label = "slot")
    val description = stringResource(R.string.swipe_2, stringResource(direction.phrase)) + ": " + stringResource(look.label)
    Column(
        Modifier.size(SLOT.dp).graphicsLayer { scaleX = 1 + 0.06f * shown; scaleY = scaleX }.semantics { selected = isOn; contentDescription = description }.dsPressable(pressedScale = 0.9f, onClick = onClick),
        Arrangement.spacedBy(6.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        val ring = look.swatch.ink
        Box(Modifier.drawBehind { drawCircle(ring, size.width / 2 + 4.dp.toPx(), style = Stroke(2.dp.toPx()), alpha = shown.coerceIn(0f, 1f)) }) { ActionBadge(look, true, 54.dp) }
        DSText(stringResource(look.label), DS.Type.caption, color = if (isOn) DS.Palette.textPrimary else DS.Palette.textSecondary, maxLines = 1, weight = FontWeight.SemiBold)
    }
}

/** A solid circle with a white icon, or the swatch's soft ground with the icon in its ink. */
@Composable
private fun ActionBadge(look: SwipeActionStyle, isFilled: Boolean, size: Dp) {
    Box(Modifier.size(size).background(if (isFilled) look.swatch.fill else look.swatch.soft, CircleShape), Alignment.Center) {
        DSIcon(look.glyph, size = size * 0.46f, weight = 0.13f, color = if (isFilled) look.swatch.onFill else look.swatch.ink)
    }
}
