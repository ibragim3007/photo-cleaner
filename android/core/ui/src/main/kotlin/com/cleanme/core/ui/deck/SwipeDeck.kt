package com.cleanme.core.ui.deck

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.SwipeAction
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.ui.LocalSeenFlags
import com.cleanme.core.ui.LocalVaultHidden
import com.cleanme.core.ui.mode.swatch
import kotlin.math.abs
import kotlin.math.max
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Lets a screen drive the deck from its toolbar menu. */
@Stable
class SwipeDeckState {
    /** Busy with the vault, not with a question about a swipe. */
    internal var isHiding by mutableStateOf(false)
    internal var hideTop: () -> Unit = {}

    /** A card is being hidden or waits for a sheet's answer. */
    var isBusy by mutableStateOf(false)
        internal set

    /** Hides the top card in the vault. */
    fun hide() = hideTop()
}

@Composable
fun rememberSwipeDeckState() = remember { SwipeDeckState() }

/** The number of cards a deck shows at once; hand it no more than this. */
const val DECK_DEPTH = 4

/**
 * Interactive photo pile with its action bar.
 *
 * - Drag left, right, up or down: the card turns, takes a flat tint and a stamp. Release past the
 *   threshold, or flick, to throw it. The next card is live the instant one is thrown.
 * - Undo brings the last card back from the side it left.
 * - Pinch lifts the top card over the whole screen.
 */
@Composable
fun SwipeDeck(
    /** The visible pile, top card first. */
    cards: List<SwipeCard>,
    style: SwipeDeckStyle,
    onSwipe: (SwipeCard, intent: SwipeDirection) -> Unit,
    modifier: Modifier = Modifier,
    state: SwipeDeckState = rememberSwipeDeckState(),
    canUndo: Boolean = false,
    /** Takes the last swipe back; returns its intent. */
    onUndo: () -> SwipeDirection? = { null },
    /** A line under each button and under the stamp, e.g. how much the action frees. */
    caption: ((SwipeCard, SwipeDirection) -> String?)? = null,
    /** Swipes that ask first (album, share): the card waits, `true` throws it. */
    confirms: Map<SwipeAction, suspend (SwipeCard) -> Boolean> = emptyMap(),
    /** Moves the item into the vault; `true` once it's gone from the library. */
    onHide: (suspend (SwipeCard) -> Boolean)? = null,
    /** The first-run guide is up: cards wait off screen until it's dismissed. */
    isDealHeld: Boolean = false,
    /** At the end of the action bar: the queue of marked items. */
    trailing: (@Composable () -> Unit)? = null,
    /** Layered over each card's photo, e.g. a playing video. */
    media: @Composable BoxScope.(card: SwipeCard, isTop: Boolean) -> Unit = { _, _ -> },
) {
    val visible = cards.take(DECK_DEPTH)
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val density = LocalDensity.current
    val flags = LocalSeenFlags.current
    val reduceMotion = LocalReduceMotion.current
    val engine = remember { DeckEngine(scope) }
    engine.visible = visible
    engine.style = style
    engine.density = density.density
    val currentOnSwipe by rememberUpdatedState(onSwipe)
    val currentCaption by rememberUpdatedState(caption)
    var trashHint by remember { mutableStateOf<SwipeTrashHint?>(null) }

    fun commitThrow(card: SwipeCard, direction: SwipeDirection, velocity: Offset, intent: SwipeDirection, look: SwipeActionStyle, speaks: Boolean) {
        haptics.play(
            when (intent) {
                SwipeDirection.Left -> DSHaptics.Pattern.SwipeDelete
                SwipeDirection.Right -> DSHaptics.Pattern.SwipeKeep
                else -> DSHaptics.Pattern.SwipeSave
            },
        )
        engine.launch(card, CardDecision(direction, look, if (speaks) currentCaption?.invoke(card, intent) else null), velocity)
        currentOnSwipe(card, intent)
        val hint = style.trashHint
        if (intent == SwipeDirection.Left && hint != null && !flags.isSeen(hint.key)) {
            flags.markSeen(hint.key)
            scope.launch {
                // Let the thrown card clear the screen first.
                delay(450)
                trashHint = hint
            }
        }
    }

    /** [direction] is where the card flies; a swipe that asks first waits for the answer. */
    fun throwTop(direction: SwipeDirection, velocity: Offset = Offset.Zero) {
        val card = engine.visible.firstOrNull() ?: return
        if (state.isBusy || engine.isZooming) return
        val throwIt = { v: Offset -> commitThrow(card, direction, v, style.intent(direction), style[direction], style.speaksIntent(direction)) }
        val ask = if (style.allowsVertical) confirms[style.gestures.action(direction)] else null
        if (ask == null) return throwIt(velocity)
        state.isBusy = true
        haptics.play(DSHaptics.Pattern.Tap)
        engine.settle()
        scope.launch {
            val isConfirmed = try { ask(card) } finally { state.isBusy = false }
            if (isConfirmed && engine.visible.firstOrNull()?.id == card.id) throwIt(Offset.Zero)
        }
    }

    /** A button for an action no swipe carries: the card leaves by that action's own side. */
    fun press(intent: SwipeDirection) {
        val direction = style.direction(intent)
        if (direction != null) return throwTop(direction)
        val card = engine.visible.firstOrNull()?.takeIf { !state.isBusy && !engine.isZooming } ?: return
        commitThrow(card, intent, Offset.Zero, intent, SwipeAction.of(intent).style, speaks = true)
    }

    fun undo() {
        if (state.isBusy) return
        val intent = onUndo() ?: return
        trashHint = null
        haptics.play(DSHaptics.Pattern.SwipeUndo)
        engine.flyBack(style.direction(intent) ?: intent)
    }

    state.hideTop = hide@{
        val card = engine.visible.firstOrNull() ?: return@hide
        val hide = onHide ?: return@hide
        if (state.isBusy) return@hide
        haptics.play(DSHaptics.Pattern.Tap)
        state.isBusy = true
        state.isHiding = true
        scope.launch {
            try { if (hide(card)) haptics.play(DSHaptics.Pattern.Keep) } finally {
                state.isBusy = false
                state.isHiding = false
            }
        }
    }

    LaunchedEffect(isDealHeld, engine.size) {
        if (!isDealHeld && engine.size != IntSize.Zero) engine.deal(reduceMotion)
    }

    Box(modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().navigationBarsPadding().padding(horizontal = DS.Space.l, vertical = DS.Space.s)) {
            Box(
                Modifier.weight(1f).fillMaxWidth().zIndex(1f)
                    .onSizeChanged { engine.size = it }
                    .deckGestures(engine, state) { direction, velocity -> throwTop(direction, velocity) },
            ) {
                val peek = if (style.isMinimal) 0.dp else 12.dp
                visible.forEachIndexed { depth, card ->
                    key(card.id) {
                        val isTop = depth == 0
                        Box(
                            Modifier.fillMaxSize().padding(top = peek * 2).zIndex((DECK_DEPTH - depth).toFloat())
                                .graphicsLayer { with(engine) { placePileCard(card.id, depth, peek.toPx(), style.isMinimal, reduceMotion) } }
                                .then(if (isTop) topSemantics(card, style, ::throwTop) else Modifier.clearAndSetSemantics {}),
                        ) {
                            val direction = if (isTop) engine.direction else null
                            SwipeCardView(
                                card, style.isMinimal,
                                decision = direction?.let {
                                    CardDecision(it, style[it], if (style.speaksIntent(it)) caption?.invoke(card, style.intent(it)) else null)
                                },
                                progress = { if (isTop) engine.progress else 0f },
                                isArmed = isTop && engine.isArmed,
                                dimming = { 0.16f * engine.level(depth) },
                                isZoomed = isTop && engine.isZooming,
                                media = { media(card, isTop) },
                            )
                            if (isTop && !style.isMinimal && onHide != null && !LocalVaultHidden.current) {
                                CornerControl(!engine.isMoving, Modifier.align(Alignment.TopStart)) {
                                    HideChip(state.isHiding, Modifier.dsPressable(!state.isBusy) { state.hide() })
                                }
                            }
                        }
                    }
                }
                for (flying in engine.flying) {
                    key(flying) {
                        Box(
                            Modifier.fillMaxSize().padding(top = peek * 2).zIndex(DECK_DEPTH + 1f).clearAndSetSemantics {}
                                .graphicsLayer { with(engine) { place(flying.offset.value, reduceMotion) } },
                        ) {
                            SwipeCardView(
                                flying.card, style.isMinimal, flying.decision,
                                progress = { engine.progress(flying.offset.value, flying.decision.direction) },
                                media = { media(flying.card, false) },
                            )
                        }
                    }
                }
            }
            DeckActionBar(
                style, visible.firstOrNull(), caption, { intent ->
                    val direction = style.direction(intent)
                    if (direction != null && engine.direction == direction) engine.progress else 0f
                },
                canUndo && !state.isBusy, trashHint?.swatch, ::undo, ::press, trailing,
                Modifier.padding(top = if (style.isMinimal) DS.Space.m else DS.Space.xl),
            )
        }
        AnimatedVisibility(
            trashHint != null,
            Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(horizontal = DS.Space.l).padding(bottom = 100.dp).zIndex(3f),
            slideInVertically { it / 2 } + fadeIn(), slideOutVertically { it / 3 } + fadeOut(),
        ) {
            trashHint?.let { SwipeTrashHintCard(it) { trashHint = null } }
        }
        LaunchedEffect(trashHint) {
            if (trashHint == null) return@LaunchedEffect
            delay(7000)
            trashHint = null
        }
        if (state.isHiding && style.isMinimal) HidingVeil(Modifier.align(Alignment.Center))
    }
}

@Composable
private fun topSemantics(card: SwipeCard, style: SwipeDeckStyle, throwTop: (SwipeDirection) -> Unit): Modifier {
    val resources = LocalResources.current
    val directions = if (style.allowsVertical) SwipeDirection.entries else listOf(SwipeDirection.Left, SwipeDirection.Right)
    return Modifier.semantics {
        contentDescription = listOfNotNull(card.title, card.subtitle, style.hint(resources)).joinToString(". ")
        customActions = directions.map { direction ->
            CustomAccessibilityAction(resources.getString(style[direction].description)) { throwTop(direction); true }
        }
    }
}

/** A quiet spinner on the vault's color while a photo is being encrypted. */
@Composable
private fun HidingVeil(modifier: Modifier) {
    var isLong by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(350); isLong = true }
    if (isLong) {
        Box(modifier.size(72.dp).background(Swatch.Vault.fill, DS.Shape.l), Alignment.Center) {
            DSIcon(DSGlyph.Lock, size = 34.dp, color = Swatch.Vault.onFill)
        }
    }
}

/** Drags and pinches of the top card, measured against the deck so the moving card doesn't matter. */
private fun Modifier.deckGestures(engine: DeckEngine, state: SwipeDeckState, onThrow: (SwipeDirection, Offset) -> Unit): Modifier =
    pointerInput(engine) {
        val slop = 5.dp.toPx()
        awaitEachGesture {
            // Controls on the card (a video's timeline) take their touches first.
            val down = awaitFirstDown()
            if (state.isBusy || engine.visible.isEmpty()) return@awaitEachGesture
            val tracker = VelocityTracker()
            tracker.addPosition(down.uptimeMillis, down.position)
            var isDragging = false
            var start = down.position
            while (true) {
                val event = awaitPointerEvent()
                val pressed = event.changes.filter { it.pressed }
                if (pressed.size >= 2) {
                    // A second finger disarms even a drag that was about to count.
                    if (isDragging) engine.settle()
                    isDragging = false
                    val centroid = event.calculateCentroid()
                    if (centroid != Offset.Unspecified) engine.zoom(event.calculateZoom(), centroid)
                    event.changes.forEach { it.consume() }
                    continue
                }
                if (engine.isZooming) {
                    engine.endZoom()
                    event.changes.forEach { it.consume() }
                    break
                }
                val change = event.changes.firstOrNull { it.id == down.id } ?: break
                if (change.isConsumed && !isDragging) break
                tracker.addPosition(change.uptimeMillis, change.position)
                if (!change.pressed) {
                    if (isDragging) {
                        val v = tracker.calculateVelocity()
                        engine.release(Offset(v.x, v.y), onThrow)
                    }
                    break
                }
                if (!isDragging && (change.position - start).getDistance() > slop) {
                    isDragging = true
                    start = change.position
                }
                if (isDragging && change.positionChanged()) {
                    engine.drag(change.position - start)
                    change.consume()
                }
            }
            if (engine.isZooming) engine.endZoom()
        }
    }

/** Where every card is. Read from draw lambdas, so moving a card redraws without recomposing. */
@Stable
internal class DeckEngine(private val scope: CoroutineScope) {
    @Stable
    class Flying(val card: SwipeCard, val decision: CardDecision, start: Offset) {
        val offset = Animatable(start, Offset.VectorConverter)
    }

    var visible: List<SwipeCard> = emptyList()
    var style: SwipeDeckStyle = SwipeDeckStyle.Photos
    var density = 1f
    var size by mutableStateOf(IntSize.Zero)
    val flying = mutableStateListOf<Flying>()

    private val offset = Animatable(Offset.Zero, Offset.VectorConverter)

    /** How far the pile still has to step forward after a throw. */
    private val lag = Animatable(0f)
    private val dealt = List(DECK_DEPTH) { Animatable(0f) }
    private var isDealt = false

    private var zoomScale by mutableStateOf(1f)
    private var zoomShift by mutableStateOf(Offset.Zero)
    private var zoomAnchor = Offset.Unspecified
    private var zoomReturn: Job? = null
    var isZooming by mutableStateOf(false)
        private set

    /** Where recent cards flew: a share ends as a keep but left by its own side. */
    private val thrownFrom = ArrayDeque<Pair<Long, SwipeDirection>>()

    private val horizontal get() = max(90 * density, size.width * 0.3f)
    private val vertical get() = max(110 * density, size.height * 0.22f)

    val direction: SwipeDirection? by derivedStateOf { direction(offset.value) }
    val progress: Float get() = direction?.let { progress(offset.value, it) } ?: 0f
    val isArmed: Boolean by derivedStateOf { progress >= 1f && offset.isRunning.not() }
    val isMoving: Boolean by derivedStateOf { offset.value.getDistance() > 1f || isZooming }

    /** Up and down win only when the drag is clearly vertical. */
    private fun direction(o: Offset): SwipeDirection? = when {
        style.allowsVertical && abs(o.y) > 8 * density && abs(o.y) > abs(o.x) * 1.2f -> if (o.y < 0) SwipeDirection.Up else SwipeDirection.Down
        o.x < -2 * density -> SwipeDirection.Left
        o.x > 2 * density -> SwipeDirection.Right
        else -> null
    }

    fun progress(o: Offset, direction: SwipeDirection): Float =
        (if (direction.dy != 0) abs(o.y) / vertical else abs(o.x) / horizontal).coerceIn(0f, 1f)

    /** A card's place in the pile: 0 on top; cards behind move forward as the top one is dragged away. */
    fun level(depth: Int): Float = if (depth == 0) lag.value else max(0f, depth - progress + lag.value)

    fun drag(to: Offset) {
        scope.launch { offset.snapTo(to) }
    }

    fun settle() {
        scope.launch { offset.animateTo(Offset.Zero, DS.Motion.springOf(0.45f, 0.62f)) }
    }

    fun release(velocity: Offset, onThrow: (SwipeDirection, Offset) -> Unit) {
        val o = offset.value
        val direction = direction(o)
        val predicted = o + velocity * 0.4f
        val counts = direction != null && (
            progress(o, direction) >= 1f ||
                // Flicks count even if the finger didn't travel far.
                (if (direction.dy != 0) predicted.y * direction.dy > size.height * 0.8f else predicted.x * direction.dx > size.width * 0.9f)
            )
        if (counts) onThrow(direction, velocity)
        // Thrown, the card has already left through `flying`; asked about, it comes back anyway.
        if (!counts) settle()
    }

    fun launch(card: SwipeCard, decision: CardDecision, velocity: Offset) {
        val start = offset.value
        val flight = Flying(card, decision, start)
        thrownFrom.removeAll { it.first == card.id }
        thrownFrom.addLast(card.id to decision.direction)
        if (thrownFrom.size > 30) thrownFrom.removeFirst()
        flying += flight
        val target = offscreen(decision.direction, start, 1.5f) +
            (if (decision.direction.dy != 0) Offset(velocity.x * 0.08f, 0f) else Offset(0f, velocity.y * 0.12f))
        val step = 1 - progress
        scope.launch {
            // The pile stands exactly where the drag left it, then steps forward.
            lag.snapTo(step)
            offset.snapTo(Offset.Zero)
            lag.animateTo(0f, DS.Motion.springOf(0.4f, 0.86f))
        }
        scope.launch {
            flight.offset.animateTo(target, DS.Motion.springOf(0.42f, 0.9f), velocity)
            flying -= flight
        }
    }

    /** The restored card appears off screen on the side it left from and springs back. */
    fun flyBack(fallback: SwipeDirection) {
        flying.clear()
        val direction = thrownFrom.removeLastOrNull()?.second ?: fallback
        scope.launch {
            lag.snapTo(0f)
            offset.snapTo(offscreen(direction, Offset(0f, -40 * density), 1.3f))
            offset.animateTo(Offset.Zero, DS.Motion.springOf(0.6f, 0.75f))
        }
    }

    private fun offscreen(direction: SwipeDirection, from: Offset, scale: Float): Offset {
        val w = max(size.width.toFloat(), 300 * density)
        val h = max(size.height.toFloat(), 500 * density)
        return if (direction.dy != 0) Offset(from.x, direction.dy * h * scale) else Offset(direction.dx * w * scale, from.y)
    }

    /** Cards fly up from below one after another. */
    fun deal(isInstant: Boolean) {
        if (isDealt) return
        isDealt = true
        dealt.forEachIndexed { depth, value ->
            scope.launch {
                if (isInstant) return@launch value.snapTo(1f)
                delay((DECK_DEPTH - 1 - depth) * 80L)
                value.animateTo(1f, DS.Motion.springOf(0.75f, 0.78f))
            }
        }
    }

    // Zoom

    fun zoom(change: Float, centroid: Offset) {
        if (!isZooming) {
            zoomReturn?.cancel()
            isZooming = true
            zoomAnchor = centroid
            zoomScale = 1f
            zoomShift = Offset.Zero
        }
        zoomScale = (zoomScale * change).coerceIn(1f, 5f)
        // The same point of the photo stays under the moving fingers.
        val center = Offset(size.width / 2f, size.height / 2f)
        zoomShift = (centroid - center) - (zoomAnchor - center) * zoomScale
    }

    fun endZoom() {
        isZooming = false
        val (scale, shift) = zoomScale to zoomShift
        zoomReturn = scope.launch {
            Animatable(1f).animateTo(0f, DS.Motion.springOf(0.32f, 0.9f)) {
                zoomScale = 1 + (scale - 1) * value
                zoomShift = shift * value
            }
        }
    }

    // Placing

    fun androidx.compose.ui.graphics.GraphicsLayerScope.placePileCard(id: Long, depth: Int, peek: Float, isMinimal: Boolean, reduceMotion: Boolean) {
        val level = level(depth)
        val deal = dealt.getOrNull(depth)?.value ?: 1f
        // A stable “messy pile” turn per photo; it straightens as the card reaches the top.
        val seed = (id * 2654435761L ushr 8) and 1023
        val pile = if (isMinimal) 0f else (if (seed and 1 == 0L) -1 else 1) * (2 + seed / 1023f * 2.5f)
        val settle = level.coerceIn(0f, 1f)
        alpha = ((if (isMinimal) 2f else DECK_DEPTH - 1f) - level).coerceIn(0f, 1f)
        if (depth == 0) place(offset.value, reduceMotion)
        val scale = 1 - 0.05f * level
        scaleX = scale * if (depth == 0) zoomScale else 1f
        scaleY = scaleX
        if (depth != 0) transformOrigin = TransformOrigin(0.5f, 0f)
        rotationZ += pile * settle + (1 - deal) * pile * 4
        translationX += pile * 1.2f * settle * density + if (depth == 0) zoomShift.x else 0f
        translationY += -peek * level + (1 - deal) * (size.height + (160 + depth * 50) * density) + if (depth == 0) zoomShift.y else 0f
        if (depth == 0 && zoomScale > 1.001f) {
            transformOrigin = TransformOrigin.Center
            clip = false
        }
    }

    fun androidx.compose.ui.graphics.GraphicsLayerScope.place(o: Offset, reduceMotion: Boolean) {
        translationX = o.x
        translationY = o.y
        transformOrigin = TransformOrigin(0.5f, 1f)
        rotationZ = o.x / density / 16
        if (!reduceMotion) {
            rotationY = (o.x / density / 28).coerceIn(-20f, 20f)
            cameraDistance = 14 * density
        }
    }
}
