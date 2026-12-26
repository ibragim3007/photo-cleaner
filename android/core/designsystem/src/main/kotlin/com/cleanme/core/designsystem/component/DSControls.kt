package com.cleanme.core.designsystem.component

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.dsPressable
import kotlin.math.abs
import kotlin.math.roundToInt

/** Flat switch: a muted track that fills with the swatch, and a white knob that stretches while pressed. */
@Composable
fun DSToggle(
    checked: Boolean,
    onChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    swatch: Swatch = Swatch.Ocean,
    label: String = "",
    enabled: Boolean = true,
) {
    val haptics = LocalHaptics.current
    val source = remember { MutableInteractionSource() }
    val isPressed by source.collectIsPressedAsState()
    val track by animateColorAsState(if (checked) swatch.fill else DS.Palette.surfaceMuted, label = "track")
    val knob by animateDpAsState(if (isPressed) 34.dp else 27.dp, DS.Motion.press(), label = "knob")
    val x by animateDpAsState(if (checked) 52.dp - 2.5.dp - knob else 2.5.dp, DS.Motion.springOf(0.34f, 0.72f), label = "x")
    Box(
        modifier
            .size(52.dp, 32.dp)
            .alpha(if (enabled) 1f else DS.Alpha.disabled)
            .semantics { contentDescription = label }
            .toggleable(checked, source, null, enabled, Role.Switch) {
                haptics.play(DSHaptics.Pattern.Select)
                onChange(it)
            }
            .background(track, CircleShape),
    ) {
        Box(
            Modifier.align(Alignment.CenterStart).offset(x).size(knob, 27.dp)
                .background(Color.White, CircleShape).border(0.5.dp, DS.Palette.hairline, CircleShape),
        )
    }
}

/** Segmented control: a muted capsule with a solid indicator that glides between options. */
@Composable
fun <T> DSSegmentedPicker(
    selection: T,
    options: List<T>,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    swatch: Swatch = Swatch.Ocean,
    height: Int = 48,
    label: @Composable (option: T, isSelected: Boolean, ink: Color) -> Unit,
) {
    val haptics = LocalHaptics.current
    val index = options.indexOf(selection).coerceAtLeast(0)
    val position by animateFloatAsState(index.toFloat(), DS.Motion.standard(), label = "segment")
    val ground by animateColorAsState(swatch.fill, label = "ground")
    val gap = DS.Space.xxs
    BoxWithConstraints(modifier.fillMaxWidth().background(DS.Palette.surfaceMuted, CircleShape).padding(gap)) {
        val width = (maxWidth - gap * (options.size - 1)) / options.size
        Box(Modifier.offset((width + gap) * position).size(width, height.dp).background(ground, CircleShape))
        Row(horizontalArrangement = Arrangement.spacedBy(gap)) {
            for (option in options) {
                val isSelected = option == selection
                Box(
                    Modifier
                        .weight(1f)
                        .height(height.dp)
                        .semantics { selected = isSelected }
                        .dsPressable(pressedScale = 0.96f, role = Role.Tab) {
                            if (!isSelected) {
                                haptics.play(DSHaptics.Pattern.Select)
                                onSelect(option)
                            }
                        },
                    Alignment.Center,
                ) { label(option, isSelected, if (isSelected) swatch.onFill else DS.Palette.textSecondary) }
            }
        }
    }
}

/** A segmented picker of plain words. */
@Composable
fun <T> DSSegmentedPicker(
    selection: T,
    options: List<Pair<T, String>>,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    swatch: Swatch = Swatch.Ocean,
    height: Int = 40,
) {
    DSSegmentedPicker(selection, options.map { it.first }, onSelect, modifier, swatch, height) { option, _, ink ->
        DSFittingText(options.first { it.first == option }.second, DS.Type.rounded(15), Modifier.padding(horizontal = 6.dp), ink)
    }
}

/** A choice among several, as a capsule: muted, or outlined in the brand blue once picked. */
@Composable
fun DSChip(title: String, isOn: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val haptics = LocalHaptics.current
    Box(
        modifier
            .semantics { selected = isOn }
            .dsPressable {
                haptics.play(DSHaptics.Pattern.Select)
                onClick()
            }
            .clip(CircleShape)
            .background(if (isOn) DS.Palette.accentSoft else DS.Palette.surfaceMuted)
            .border(DS.Line.emphasis, if (isOn) DS.Palette.accent else Color.Transparent, CircleShape)
            .heightIn(min = 40.dp)
            .padding(horizontal = DS.Space.s, vertical = DS.Space.xs),
        Alignment.Center,
    ) {
        DSText(title, DS.Type.callout, color = if (isOn) DS.Palette.accentInk else DS.Palette.textPrimary, weight = FontWeight.Medium)
    }
}

/**
 * Flat slider: muted track, solid fill, white thumb, step dots, a value bubble while dragging, a
 * rubber-band stretch past the ends and a haptic tick on every step.
 */
@Composable
fun DSSlider(
    value: Float,
    onChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    range: ClosedFloatingPointRange<Float> = 0f..1f,
    step: Float = 0.05f,
    swatch: Swatch = Swatch.Ocean,
    marks: List<Float> = emptyList(),
    label: String = "",
    enabled: Boolean = true,
    valueText: (Float) -> String = { "${(it * 100).roundToInt()}%" },
) {
    val haptics = LocalHaptics.current
    var isDragging by remember { mutableStateOf(false) }
    var overshoot by remember { mutableFloatStateOf(0f) }
    val stretch by animateFloatAsState(overshoot, DS.Motion.springOf(0.4f, 0.55f), label = "stretch")
    val lift by animateFloatAsState(if (isDragging) 1f else 0f, DS.Motion.springOf(0.3f, 0.7f), label = "lift")
    val span = range.endInclusive - range.start
    fun fraction(of: Float) = if (span > 0) ((of - range.start) / span).coerceIn(0f, 1f) else 0f
    val shown by animateFloatAsState(fraction(value), DS.Motion.springOf(0.22f, 0.86f), label = "value")
    val latest by rememberUpdatedState(value)
    val change by rememberUpdatedState(onChange)

    fun set(next: Float) {
        val stepped = if (step > 0) (next / step).roundToInt() * step else next
        val clamped = stepped.coerceIn(range)
        if (abs(clamped - latest) > 1e-4f) {
            haptics.play(DSHaptics.Pattern.Select)
            change(clamped)
        }
    }

    val trackColor = DS.Palette.surfaceMuted
    val fill = swatch.fill
    val onFill = swatch.onFill
    val dot = DS.Palette.textTertiary
    BoxWithConstraints(
        modifier
            .fillMaxWidth()
            .height(44.dp)
            .alpha(if (enabled) 1f else DS.Alpha.disabled)
            .semantics {
                contentDescription = label
                stateDescription = valueText(value)
                progressBarRangeInfo = ProgressBarRangeInfo(value, range)
                setProgress { set(it); true }
            }
            .pointerInput(enabled, range, step) {
                if (!enabled) return@pointerInput
                val thumb = 30.dp.toPx()
                fun move(x: Float) {
                    val usable = size.width - thumb
                    val raw = (x - thumb / 2) / usable
                    val past = if (raw < 0) x - thumb / 2 else if (raw > 1) x - thumb / 2 - usable else 0f
                    overshoot = if (past == 0f) 0f else (if (past > 0) 1 else -1) * minOf(abs(past) * 0.12f, 10.dp.toPx())
                    set(range.start + raw.coerceIn(0f, 1f) * span)
                }
                awaitEachGesture {
                    val down = awaitFirstDown()
                    down.consume()
                    isDragging = true
                    move(down.position.x)
                    horizontalDrag(down.id) {
                        it.consume()
                        move(it.position.x)
                    }
                    isDragging = false
                    overshoot = 0f
                }
            }
            .graphicsLayer {
                scaleX = 1 + abs(stretch) / size.width.coerceAtLeast(1f)
                transformOrigin = androidx.compose.ui.graphics.TransformOrigin(if (stretch < 0) 1f else 0f, 0.5f)
            },
    ) {
        val usable = maxWidth - 30.dp
        val thumbX = 15.dp + usable * shown
        Box(
            Modifier.fillMaxWidth().fillMaxHeight().drawBehind {
                val h = 10.dp.toPx()
                val y = (size.height - h) / 2
                val radius = CornerRadius(h / 2)
                drawRoundRect(trackColor, Offset(0f, y), Size(size.width, h), radius)
                drawRoundRect(fill, Offset(0f, y), Size(maxOf(h, thumbX.toPx() + h / 2), h), radius)
                for (mark in marks) {
                    val x = 15.dp.toPx() + usable.toPx() * fraction(mark)
                    drawCircle(if (x <= thumbX.toPx()) onFill else dot, 2.dp.toPx(), Offset(x, size.height / 2))
                }
            },
        )
        Box(
            Modifier.align(Alignment.CenterStart).offset(thumbX - 15.dp).size(30.dp)
                .graphicsLayer { scaleX = 1 + 0.1f * lift; scaleY = scaleX }
                .background(Color.White, CircleShape).border(1.dp, DS.Palette.stroke, CircleShape),
        )
        if (lift > 0.01f) {
            Box(
                Modifier.offset(thumbX, (-24).dp).layout { measurable, _ ->
                    val placeable = measurable.measure(androidx.compose.ui.unit.Constraints())
                    layout(0, 0) { placeable.place(-placeable.width / 2, 0) }
                }.graphicsLayer {
                    alpha = lift.coerceIn(0f, 1f)
                    scaleX = 0.6f + 0.4f * lift
                    scaleY = scaleX
                }.background(fill, CircleShape).padding(horizontal = DS.Space.s, vertical = 6.dp),
            ) { DSText(valueText(value), DS.Type.caption.copy(fontFeatureSettings = "tnum"), color = onFill, weight = FontWeight.Bold) }
        }
    }
}

/** Small page indicator: the current page is a tinted pill, the rest are dots. */
@Composable
fun DSPageDots(count: Int, index: Int, modifier: Modifier = Modifier, tint: Color = DS.Palette.accent, inactive: Color = DS.Palette.stroke) {
    Row(modifier, Arrangement.spacedBy(DS.Space.xxs)) {
        repeat(count) { page ->
            val width by animateDpAsState(if (page == index) 14.dp else 6.dp, DS.Motion.standard(), label = "dot")
            Box(Modifier.width(width).height(6.dp).background(if (page == index) tint else inactive, CircleShape))
        }
    }
}

/** A row that takes the whole width and dims while pressed. */
@Composable
fun Modifier.dsRowClick(enabled: Boolean = true, onClick: () -> Unit): Modifier {
    val source = remember { MutableInteractionSource() }
    val isPressed by source.collectIsPressedAsState()
    val ground by animateColorAsState(if (isPressed) DS.Palette.surfacePressed else Color.Transparent, label = "row")
    return background(ground).clickable(source, null, enabled, role = Role.Button, onClick = onClick)
}
