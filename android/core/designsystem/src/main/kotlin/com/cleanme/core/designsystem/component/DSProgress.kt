package com.cleanme.core.designsystem.component

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.dsShake
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import kotlinx.coroutines.delay

/** Thick flat ring: a muted track and a solid arc with round caps. */
@Composable
fun DSProgressRing(
    progress: Float,
    modifier: Modifier = Modifier,
    swatch: Swatch = Swatch.Ocean,
    lineWidth: Dp = 14.dp,
    track: Color = DS.Palette.surfaceMuted,
    content: @Composable BoxScope.() -> Unit = {},
) {
    val value by animateFloatAsState(progress.coerceIn(0f, 1f), tween(350), label = "ring")
    val fill = swatch.fill
    Box(
        modifier.semantics(mergeDescendants = true) { progressBarRangeInfo = ProgressBarRangeInfo(value, 0f..1f) },
        Alignment.Center,
    ) {
        Canvas(Modifier.fillMaxSize()) { ring(value, track, fill, lineWidth.toPx()) }
        Box(Modifier.padding(lineWidth * 1.9f), Alignment.Center, content = content)
    }
}

/** Small ring for chips and rows. Turns into a solid badge with a check once complete. */
@Composable
fun DSMiniRing(
    progress: Float,
    modifier: Modifier = Modifier,
    swatch: Swatch = Swatch.Ocean,
    lineWidth: Dp = 3.5.dp,
    doneSwatch: Swatch = Swatch.Keep,
) {
    val value by animateFloatAsState(progress.coerceIn(0f, 1f), DS.Motion.standard(), label = "ring")
    val track = DS.Palette.stroke
    val fill = swatch.fill
    val done = doneSwatch.fill
    val onDone = doneSwatch.onFill
    Canvas(modifier) {
        if (value >= 0.999f) {
            drawCircle(done)
            drawPath(checkPath(size), onDone, style = Stroke(size.width * 0.12f, cap = StrokeCap.Round, join = StrokeJoin.Round))
        } else {
            ring(value, track, fill, lineWidth.toPx())
        }
    }
}

private fun DrawScope.ring(value: Float, track: Color, fill: Color, width: Float) {
    val inset = width / 2
    val box = Size(size.width - width, size.height - width)
    drawArc(track, 0f, 360f, false, Offset(inset, inset), box, style = Stroke(width))
    if (value > 0) drawArc(fill, -90f, 360 * value, false, Offset(inset, inset), box, style = Stroke(width, cap = StrokeCap.Round))
}

internal fun checkPath(size: Size): Path = Path().apply {
    moveTo(size.width * 0.28f, size.height * 0.52f)
    lineTo(size.width * 0.44f, size.height * 0.67f)
    lineTo(size.width * 0.73f, size.height * 0.36f)
}

/** One solid bar that fills up. */
@Composable
fun DSProgressBar(
    progress: Float,
    modifier: Modifier = Modifier,
    height: Dp = 8.dp,
    fill: Color = DS.Palette.accent,
    track: Color = DS.Palette.surfaceMuted,
) {
    val value by animateFloatAsState(progress.coerceIn(0f, 1f), DS.Motion.standard(), label = "bar")
    Canvas(modifier.fillMaxWidth().height(height)) {
        val radius = CornerRadius(size.height / 2)
        drawRoundRect(track, cornerRadius = radius)
        if (value > 0.001f) drawRoundRect(fill, size = Size(maxOf(size.height, size.width * value), size.height), cornerRadius = radius)
    }
}

/** Round selection mark for media grids: the check draws itself in and the badge pops. */
@Composable
fun DSSelectionCheck(isOn: Boolean, modifier: Modifier = Modifier, swatch: Swatch = Swatch.Ocean, size: Dp = 26.dp) {
    val on by animateFloatAsState(if (isOn) 1f else 0f, DS.Motion.springOf(0.32f, 0.58f), label = "check")
    val scrim = DS.Palette.scrim
    val fill = swatch.fill
    val onFill = swatch.onFill
    Canvas(modifier.size(size)) {
        val shown = on.coerceIn(0f, 1f)
        drawCircle(scrim, alpha = 1 - shown)
        drawCircle(fill, radius = this.size.width / 2 * (0.3f + 0.7f * on), alpha = shown)
        val ring = maxOf(1.5.dp.toPx(), this.size.width * 0.08f)
        drawCircle(Color.White, radius = this.size.width / 2 - ring / 2, style = Stroke(ring))
        if (shown > 0.02f) {
            val measure = androidx.compose.ui.graphics.PathMeasure().apply { setPath(checkPath(this@Canvas.size), false) }
            val part = Path().also { measure.getSegment(0f, measure.length * shown, it) }
            drawPath(part, onFill, style = Stroke(this.size.width * 0.12f, cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}

/** One slice of a [DSDonut]. */
data class DSSlice(val id: String, val value: Double, val color: Color, val label: String? = null)

/**
 * A flat donut chart: solid slices separated by thin gaps, sweeping in on appear. Tap a slice to
 * select it: it grows outward.
 */
@Composable
fun DSDonut(slices: List<DSSlice>, selection: String?, onSelect: (String?) -> Unit, modifier: Modifier = Modifier) {
    val reveal = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        delay(150)
        reveal.animateTo(1f, DS.Motion.springOf(0.9f, 0.9f))
    }
    val lift = remember { Animatable(1f) }
    LaunchedEffect(selection) {
        lift.snapTo(0f)
        lift.animateTo(1f, DS.Motion.standard())
    }
    val haptics = LocalHaptics.current
    val measurer = rememberTextMeasurer()
    val style = DS.Type.rounded(13).copy(color = Color.White)
    Canvas(
        modifier.pointerInput(slices, selection) {
            detectTapGestures { at ->
                haptics.play(DSHaptics.Pattern.Tap)
                val id = DonutLayout(Size(size.width.toFloat(), size.height.toFloat()), 6.dp.toPx()).hit(at, slices)
                onSelect(if (id == selection) null else id)
            }
        },
    ) {
        val geo = DonutLayout(size, 6.dp.toPx())
        val spans = geo.spans(slices, reveal.value)
        for (span in spans) {
            val outer = geo.outer + geo.pop * (if (span.slice.id == selection) lift.value else 0f)
            val path = if (spans.size == 1) geo.fullRing(outer) else geo.sector(span, outer, 3.dp.toPx()) ?: continue
            drawPath(path, span.slice.color)
        }
        if (reveal.value <= 0.9f) return@Canvas
        for (span in spans) {
            val label = span.slice.label ?: continue
            if (span.end - span.start <= 0.5) continue
            val radius = (geo.outer + geo.inner) / 2
            val mid = (span.start + span.end) / 2
            val text = measurer.measure(label, style)
            drawText(
                text,
                topLeft = geo.center + Offset(
                    (radius * cos(mid)).toFloat() - text.size.width / 2f,
                    (radius * sin(mid)).toFloat() - text.size.height / 2f,
                ),
                alpha = ((reveal.value - 0.9f) * 10).coerceIn(0f, 1f),
            )
        }
    }
}

private class DonutLayout(size: Size, val pop: Float) {
    class Span(val slice: DSSlice, val start: Double, val end: Double)

    val center = Offset(size.width / 2, size.height / 2)
    val outer = maxOf(12f, minOf(size.width, size.height) / 2 - pop)
    val inner = outer - maxOf(10f, outer * 0.34f)

    /** Angles of every slice, clockwise from the top. */
    fun spans(slices: List<DSSlice>, reveal: Float): List<Span> {
        val visible = slices.filter { it.value > 0 }
        val total = visible.sumOf { it.value }
        if (total <= 0) return emptyList()
        // Lift tiny slices to a visible share, taking the difference from the big ones.
        val shares = visible.map { it.value / total }
        val borrowed = shares.filter { it < MIN_SHARE }.sumOf { MIN_SHARE - it }
        val big = shares.filter { it >= MIN_SHARE }.sum()
        val sweep = 2 * PI * reveal.coerceIn(0f, 1f)
        var angle = -PI / 2
        return visible.mapIndexed { index, slice ->
            val share = shares[index]
            val drawn = if (big <= 0) share else if (share < MIN_SHARE) MIN_SHARE else share - borrowed * share / big
            Span(slice, angle, angle + drawn * sweep).also { angle += drawn * sweep }
        }
    }

    fun hit(at: Offset, slices: List<DSSlice>): String? {
        val d = at - center
        val distance = hypot(d.x, d.y)
        if (distance < inner - 30 || distance > outer + pop + 30) return null
        var angle = atan2(d.y, d.x).toDouble()
        if (angle < -PI / 2) angle += 2 * PI
        return spans(slices, 1f).firstOrNull { angle >= it.start && angle < it.end }?.slice?.id
    }

    fun fullRing(outer: Float) = Path().apply {
        fillType = PathFillType.EvenOdd
        addOval(Rect(center, outer))
        addOval(Rect(center, inner))
    }

    fun sector(span: Span, outer: Float, gap: Float): Path? {
        val o0 = Math.toDegrees(span.start + gap / 2 / outer).toFloat()
        val o1 = Math.toDegrees(span.end - gap / 2 / outer).toFloat()
        val i0 = Math.toDegrees(span.start + gap / 2 / inner).toFloat()
        val i1 = Math.toDegrees(span.end - gap / 2 / inner).toFloat()
        if (o1 <= o0 || i1 <= i0) return null
        return Path().apply {
            arcTo(Rect(center, outer), o0, o1 - o0, true)
            arcTo(Rect(center, inner), i1, i0 - i1, false)
            close()
        }
    }

    private companion object {
        const val MIN_SHARE = 0.035
    }
}

/**
 * Flat card about a long job that's running. Bump [nudge] to shake it and light its border, when
 * the person comes back mid-job.
 */
@Composable
fun DSJobNotice(
    title: String,
    message: String,
    modifier: Modifier = Modifier,
    swatch: Swatch = Swatch.Ocean,
    isActive: Boolean = true,
    nudge: Int = 0,
) {
    val haptics = LocalHaptics.current
    var isLit by remember { mutableStateOf(false) }
    val glow by animateFloatAsState(if (isLit) 1f else 0f, tween(if (isLit) 200 else 800), label = "glow")
    LaunchedEffect(nudge) {
        if (nudge == 0) return@LaunchedEffect
        haptics.play(DSHaptics.Pattern.Tap)
        isLit = true
        delay(2200)
        isLit = false
    }
    val turn = if (isActive && !LocalReduceMotion.current) {
        rememberInfiniteTransition(label = "work").animateFloat(0f, 360f, infiniteRepeatable(tween(1100, easing = LinearEasing)), label = "turn").value
    } else {
        -90f
    }
    val ink = swatch.ink
    Row(
        modifier.dsShake(nudge).fillMaxWidth().dsSurface(DS.Radius.l)
            .border(DS.Line.emphasis, ink.copy(alpha = glow), DS.Shape.l)
            .padding(start = DS.Space.s, end = DS.Space.m, top = DS.Space.s, bottom = DS.Space.s),
        Arrangement.spacedBy(DS.Space.s),
        Alignment.CenterVertically,
    ) {
        Box(Modifier.size(DS.Size.iconBadge).background(swatch.soft, DS.Shape.m), Alignment.Center) {
            DSIcon(DSGlyph.Phone, size = 30.dp, weight = 0.075f, color = ink)
            Canvas(Modifier.size(9.dp)) { drawArc(ink, turn, 245f, false, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round)) }
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            DSText(title, DS.Type.headline)
            DSText(message, DS.Type.caption, color = DS.Palette.textSecondary)
        }
    }
}

/** A quiet dot, e.g. a live marker. */
@Composable
fun DSDot(color: Color, modifier: Modifier = Modifier, size: Dp = 8.dp) {
    Box(modifier.size(size).background(color, CircleShape))
}
