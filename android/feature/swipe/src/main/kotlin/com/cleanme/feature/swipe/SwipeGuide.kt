package com.cleanme.feature.swipe

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.EaseOutBack
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.Picture
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalSeenFlags
import com.cleanme.core.ui.SeenFlags
import com.cleanme.core.ui.deck.SwipeActionBadge
import com.cleanme.core.ui.deck.SwipeActionStyle
import com.cleanme.core.ui.deck.SwipeDeckStyle
import com.cleanme.core.ui.gift.rememberSeconds
import com.cleanme.core.ui.media.PictureImage
import com.cleanme.core.ui.mode.swatch

/**
 * First-run coach mark: a small card is dragged in each of the four directions in turn, its stamp
 * lands and the matching label lights up. The labels are buttons: a tap plays that direction.
 */
internal class SwipeGuideState(val kind: MediaKind, private val flags: SeenFlags, private val isEligible: Boolean) {
    private val key = "swipeGuide.${if (kind == MediaKind.Photo) "photos" else "videos"}"
    private var isSeen by mutableStateOf(flags.isSeen(key))

    /** The guide is pending or on screen: cards wait and fly in once it's gone. */
    val isUp: Boolean get() = isEligible && !isSeen

    fun dismiss() {
        isSeen = true
        flags.markSeen(key)
    }

    @Composable
    fun Content() {
        AnimatedVisibility(isUp, enter = fadeIn(tween(300, delayMillis = 200)), exit = fadeOut(tween(220))) { SwipeGuide(kind, ::dismiss) }
    }
}

@Composable
internal fun rememberSwipeGuide(kind: MediaKind, isEligible: Boolean): SwipeGuideState {
    val flags = LocalSeenFlags.current
    return remember(kind, isEligible) { SwipeGuideState(kind, flags, isEligible) }
}

/** Where the loop is: the direction shown, how far it's dragged (0…1) and the finger's press. */
private data class GuideFrame(val direction: SwipeDirection, val drag: Float, val press: Float)

private val Order = listOf(SwipeDirection.Left, SwipeDirection.Right, SwipeDirection.Up, SwipeDirection.Down)
private const val SEGMENT = 1.55f

private fun frame(seconds: Float): GuideFrame {
    val local = seconds.coerceAtLeast(0f) % (SEGMENT * Order.size)
    val index = (local / SEGMENT).toInt().coerceAtMost(Order.lastIndex)
    val s = local - index * SEGMENT
    fun part(from: Float, to: Float) = ((s - from) / (to - from)).coerceIn(0f, 1f)
    val out = FastOutSlowInEasing.transform(part(0.2f, 0.75f))
    val back = EaseOutBack.transform(part(0.95f, 1.35f))
    return GuideFrame(Order[index], out * (1 - back), part(0f, 0.2f) - part(0.95f, 1.1f))
}

@Composable
private fun SwipeGuide(kind: MediaKind, onDone: () -> Unit) {
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val style = if (kind == MediaKind.Photo) SwipeDeckStyle.Photos else SwipeDeckStyle.Videos
    val time = rememberSeconds()
    /** The loop's clock starts here; a tapped label moves it so its turn has just begun. */
    var start by remember { mutableFloatStateOf(time.value) }
    var picked by remember { mutableStateOf<SwipeDirection?>(null) }
    val now = remember(reduceMotion) {
        derivedStateOf { if (reduceMotion) GuideFrame(picked ?: Order[0], if (picked == null) 0f else 1f, 0f) else frame(time.value - start) }
    }
    val active by remember { derivedStateOf { now.value.direction } }
    val done = { haptics.play(DSHaptics.Pattern.Tap); onDone() }
    BackHandler(onBack = done)

    Column(
        // Nothing under the guide is tappable until it's dismissed.
        Modifier.fillMaxSize().background(DS.Palette.background).pointerInput(Unit) { detectTapGestures { } }.statusBarsPadding().navigationBarsPadding(),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Spacer(Modifier.weight(1f))
        DSText(stringResource(R.string.drag_in_any_direction), DS.Type.title, Modifier.padding(horizontal = DS.Space.xl), align = TextAlign.Center)
        DSText(stringResource(R.string.each_direction_has_its_own_action), DS.Type.callout, Modifier.padding(top = DS.Space.xs), DS.Palette.textSecondary, TextAlign.Center)
        Box(Modifier.fillMaxWidth().height(470.dp), Alignment.Center) {
            for (direction in Order) {
                val (x, y) = when (direction) {
                    SwipeDirection.Left -> -(CARD_WIDTH / 2 + 88) to 0
                    SwipeDirection.Right -> CARD_WIDTH / 2 + 88 to 0
                    SwipeDirection.Up -> 0 to -(CARD_HEIGHT / 2 + 96)
                    SwipeDirection.Down -> 0 to CARD_HEIGHT / 2 + 84
                }
                GuideLabel(style[direction], reduceMotion || active == direction, Modifier.offset(x.dp, y.dp)) {
                    haptics.play(DSHaptics.Pattern.Tap)
                    picked = direction
                    start = time.value - Order.indexOf(direction) * SEGMENT - 0.001f
                }
            }
            GuideCard(kind, style, now)
        }
        Spacer(Modifier.weight(1f))
        DSPrimaryButton(stringResource(R.string.got_it), done, Modifier.padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.s))
    }
}

private const val CARD_WIDTH = 140
private const val CARD_HEIGHT = 186
private const val TRAVEL = 42

@Composable
private fun GuideLabel(look: SwipeActionStyle, isActive: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val fill by animateFloatAsState(if (isActive) 1f else 0f, tween(250), label = "label")
    Column(
        modifier.widthIn(max = 104.dp).graphicsLayer { scaleX = 1 + 0.08f * fill; scaleY = scaleX }.dsPressable(pressedScale = 0.86f, onClick = onClick).padding(DS.Space.xs),
        Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally,
    ) {
        SwipeActionBadge(look, 44.dp, fill = { fill })
        DSText(stringResource(look.label), DS.Type.caption, color = if (isActive) DS.Palette.textPrimary else DS.Palette.textTertiary, align = TextAlign.Center, weight = FontWeight.SemiBold)
    }
}

@Composable
private fun GuideCard(kind: MediaKind, style: SwipeDeckStyle, now: State<GuideFrame>) {
    val direction by remember(now) { derivedStateOf { now.value.direction } }
    val look = style[direction]
    val density = LocalDensity.current
    fun shift(): Offset = with(density) {
        val (active, drag, _) = now.value
        val travel = TRAVEL.dp.toPx() * drag
        when (active) {
            SwipeDirection.Left -> Offset(-travel, 0f)
            SwipeDirection.Right -> Offset(travel, 0f)
            SwipeDirection.Up -> Offset(0f, -travel)
            SwipeDirection.Down -> Offset(0f, travel)
        }
    }
    Box(
        Modifier.size(CARD_WIDTH.dp, CARD_HEIGHT.dp).graphicsLayer {
            val offset = shift()
            translationX = offset.x
            translationY = offset.y
            rotationZ = offset.x / TRAVEL.dp.toPx() * 9
            transformOrigin = TransformOrigin(0.5f, 1f)
        }.clip(DS.Shape.l).background(DS.Palette.surfaceMuted).border(1.dp, DS.Palette.hairline, DS.Shape.l),
        Alignment.Center,
    ) {
        PictureImage(Picture.Bundled(if (kind == MediaKind.Photo) "story_canoe" else "story_hiker"), CARD_HEIGHT.dp, Modifier.fillMaxSize())
        if (kind == MediaKind.Video) {
            Box(Modifier.size(46.dp).graphicsLayer { alpha = 1 - now.value.drag }.background(DS.Palette.scrim, CircleShape), Alignment.Center) {
                DSIcon(DSGlyph.PlayFill, size = 18.dp, color = Color.White)
            }
        }
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = 0.32f * now.value.drag }.background(look.swatch.fill))
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = now.value.drag }.border(3.dp, look.swatch.fill, DS.Shape.l))
        SwipeActionBadge(look, 52.dp, Modifier.graphicsLayer { alpha = now.value.drag; scaleX = 0.6f + 0.4f * alpha; scaleY = scaleX })
    }
    // The fingertip: a flat translucent dot with a crisp edge.
    Box(
        Modifier.size(34.dp).graphicsLayer {
            val offset = shift()
            translationX = offset.x
            translationY = offset.y + CARD_HEIGHT.dp.toPx() * 0.36f
            alpha = now.value.press
            scaleX = 1.15f - 0.15f * alpha
            scaleY = scaleX
        }.background(DS.Palette.stroke, CircleShape).border(DS.Line.emphasis, DS.Palette.textSecondary, CircleShape),
    )
}
