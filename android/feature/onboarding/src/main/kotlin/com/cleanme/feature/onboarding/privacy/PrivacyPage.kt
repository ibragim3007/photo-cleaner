package com.cleanme.feature.onboarding.privacy

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseInOut
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.mountainPath
import com.cleanme.core.resources.R
import com.cleanme.core.ui.gift.rememberSeconds
import com.cleanme.feature.onboarding.FittedArt
import com.cleanme.feature.onboarding.PageFooter
import com.cleanme.feature.onboarding.PageTitle
import com.cleanme.feature.onboarding.SolidBadge
import com.cleanme.feature.onboarding.pop
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val ZONE = 310f
private const val ZONE_Y = -14f
private const val PHONE_WIDTH = 120f
private const val PHONE_HEIGHT = 232f
private const val TILE = 30f
private const val TILE_GAP = 7f
private const val COLUMNS = 3
private const val ROWS = 5
private const val GALLERY_TOP = 28f

/**
 * Right before photo access: the photos are checked on the phone and never leave it. A phone with a
 * little gallery being scanned, and a safe zone that closes around it and locks. Then the photos try to
 * get out: they fly off, bump into the edge of the real screen and come back.
 */
@Composable
internal fun PrivacyPage(onContinue: () -> Unit) {
    Column(Modifier.fillMaxSize()) {
        PageTitle(stringResource(R.string.your_photos_stay_on_your_phone), stringResource(R.string.we_check_them_right_on_your), Modifier.dsAppear(1))
        // Photos fly over the title and the button on their way to the screen's edges.
        FittedArt(360.dp, 352.dp, Modifier.weight(1f).fillMaxWidth().padding(horizontal = DS.Space.screen, vertical = DS.Space.l).zIndex(1f)) { PrivacyArt() }
        PageFooter(stringResource(R.string.text_continue), onContinue, Modifier.dsAppear(3))
    }
}

@Composable
private fun PrivacyArt() {
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val seconds = rememberSeconds()
    val zone = remember { Animatable(if (reduceMotion) 1f else 0f) }
    val edge = remember { Animatable(if (reduceMotion) 1f else 0f) }
    var isLocked by remember { mutableStateOf(reduceMotion) }
    val flights = remember { mutableStateListOf<Pair<PhotoFlight, Float>>() }
    var phone by remember { mutableStateOf<LayoutCoordinates?>(null) }
    val view = LocalView.current
    val density = LocalDensity.current.density
    LaunchedEffect(Unit) {
        if (reduceMotion) return@LaunchedEffect
        // The phone and its photos land first.
        delay(900)
        launch { zone.animateTo(1f, DS.Motion.springOf(0.7f, 0.8f)) }
        launch { edge.animateTo(1f, tween(900, easing = EaseInOut)) }
        delay(950)
        isLocked = true
        haptics.play(DSHaptics.Pattern.Save)
        delay(450)
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            var index = 0
            while (true) {
                val (tile, targets) = PhotoFlight.program[index++ % PhotoFlight.program.size]
                phone?.takeIf { it.isAttached }?.let { coordinates ->
                    // The illustration may be scaled down: the real screen in the drawn phone's own pixels.
                    val screen = Rect(coordinates.windowToLocal(Offset.Zero), coordinates.windowToLocal(Offset(view.rootView.width.toFloat(), view.rootView.height.toFloat())))
                    val flight = PhotoFlight(tile, tileCenter(tile) * density, targets, screen, 62 * density)
                    haptics.play(flight.beats)
                    flights += flight to seconds.value
                }
                delay(1250)
                flights.removeAll { (flight, start) -> seconds.value - start > maxOf(flight.duration, flight.hits.last().time + PhotoFlight.FLASH) }
            }
        }
    }
    DisposableEffect(Unit) { onDispose { haptics.stop() } }

    val soft = DS.Palette.accentSoft
    val accent = DS.Palette.accent
    Canvas(Modifier.offset(y = ZONE_Y.dp).requiredSize(ZONE.dp)) {
        val center = Offset(size.width / 2, size.height / 2)
        val radius = size.width / 2
        drawCircle(soft, radius * (0.55f + 0.45f * zone.value), alpha = zone.value.coerceIn(0f, 1f))
        // A dotted edge that starts and ends at the lock, then turns slowly.
        val dots = 88
        val turn = if (edge.value < 1) 0f else seconds.value * 6
        for (index in 0 until (dots * edge.value).toInt()) {
            val angle = (90 + turn + index * 360f / dots) * PI.toFloat() / 180
            drawCircle(accent, 1.5.dp.toPx(), center + Offset(cos(angle), sin(angle)) * radius)
        }
    }
    Box(Modifier.offset(y = ZONE_Y.dp).zIndex(1f).graphicsLayer { translationY = sin(seconds.value * 2 * PI.toFloat() / 6) * -3.dp.toPx() * zone.value }) {
        DrawnPhone(scans = !reduceMotion, seconds, isOut = { tile -> flights.any { (flight, start) -> flight.tile == tile && seconds.value - start < flight.duration } }, Modifier.pop(50, 0.85f).onGloballyPositioned { phone = it })
        // Unclipped: it reaches up to the edges of the screen.
        val frame = DS.Palette.textPrimary
        val ground = DS.Palette.surface
        val colors = samples.map { it.swatch.soft to it.swatch.fill }
        val sun = Swatch.Gold.fill
        Canvas(Modifier.requiredSize(PHONE_WIDTH.dp, PHONE_HEIGHT.dp)) {
            for ((flight, start) in flights) {
                val time = seconds.value - start
                for (hit in flight.hits) edgeFlash(hit, time - hit.time, accent)
                if (time > flight.duration) continue
                val pose = flight.pose(time)
                val scale = TILE / 62 + (1 - TILE / 62) * pose.growth
                val side = 62.dp.toPx()
                withTransform({
                    translate(pose.center.x, pose.center.y)
                    scale(pose.stretchX, pose.stretchY, Offset.Zero)
                    rotate(pose.angle, Offset.Zero)
                    scale(scale, scale, Offset.Zero)
                    translate(-side / 2, -side / 2)
                }) {
                    drawRoundRect(ground, size = Size(side, side), cornerRadius = CornerRadius(side * 0.2f))
                    samplePhoto(samples[flight.tile], colors[flight.tile].first, colors[flight.tile].second, sun, side)
                    drawRoundRect(frame, size = Size(side, side), cornerRadius = CornerRadius(side * 0.2f), style = Stroke(2.5.dp.toPx()), alpha = pose.growth)
                }
            }
        }
    }
    val shown by animateFloatAsState(if (isLocked) 1f else 0.86f, DS.Motion.springOf(0.35f, 0.55f), label = "lock")
    Box(
        Modifier.offset(y = (ZONE_Y + ZONE / 2).dp).graphicsLayer {
            scaleX = zone.value * shown
            scaleY = scaleX
            alpha = zone.value.coerceIn(0f, 1f)
        }.background(DS.Palette.background, CircleShape).padding(5.dp),
    ) { SolidBadge(if (isLocked) DSGlyph.Lock else DSGlyph.Unlock, Swatch.Ocean, 54.dp) }
}

/** A photo's place in the drawn gallery, in dp. */
private fun tileCenter(index: Int): Offset {
    val gallery = TILE * COLUMNS + TILE_GAP * (COLUMNS - 1)
    return Offset((PHONE_WIDTH - gallery) / 2 + TILE / 2 + index % COLUMNS * (TILE + TILE_GAP), GALLERY_TOP + TILE / 2 + index / COLUMNS * (TILE + TILE_GAP))
}

/** A sample photo: its color, where the hill peaks and whether there's a sun. */
private class SamplePhoto(val swatch: Swatch, val x: Float, val y: Float, val hasSun: Boolean)

private val samples = listOf(
    Swatch.Ocean, Swatch.Lagoon, Swatch.Sunset, Swatch.Sky, Swatch.Amber, Swatch.Grape, Swatch.Keep, Swatch.Ocean, Swatch.Sunset, Swatch.Lagoon, Swatch.Sky, Swatch.Grape, Swatch.Amber,
    Swatch.Keep, Swatch.Ocean,
).mapIndexed { index, swatch -> SamplePhoto(swatch, floatArrayOf(0.3f, 0.62f, 0.45f, 0.7f, 0.38f)[index % 5], floatArrayOf(0.5f, 0.42f, 0.58f, 0.48f, 0.4f)[index / 2 % 5], index % 3 == 0) }

private fun DrawScope.samplePhoto(photo: SamplePhoto, soft: Color, fill: Color, sun: Color, side: Float) {
    val shape = Path().apply { addRoundRect(RoundRect(0f, 0f, side, side, CornerRadius(side * 0.2f))) }
    clipPath(shape) {
        drawRect(soft, size = Size(side, side))
        drawPath(mountainPath(Size(side, side), photo.x, photo.y, 0.62f), fill, 0.7f)
        if (photo.hasSun) drawCircle(sun, side * 0.115f, Offset(side * 0.72f, side * 0.28f))
    }
}

/** The edge lights up where it was hit: a bar that runs along it and fades. */
private fun DrawScope.edgeFlash(hit: PhotoFlight.Hit, age: Float, color: Color) {
    if (age < 0 || age >= PhotoFlight.FLASH) return
    val u = age / PhotoFlight.FLASH
    val length = (50 + 150 * (1 - (1 - u).pow(3))).dp.toPx()
    val thickness = (12 * (1 - u) + 2).dp.toPx()
    val size = if (hit.edge.x != 0) Size(thickness, length) else Size(length, thickness)
    drawRoundRect(color, hit.contact - Offset(size.width / 2, size.height / 2), size, CornerRadius(thickness / 2), alpha = 1 - u)
}

/** A flat phone outline with a small gallery and a scan line sweeping it. [isOut]: a photo is in the air. */
@Composable
private fun DrawnPhone(scans: Boolean, seconds: State<Float>, isOut: (tile: Int) -> Boolean, modifier: Modifier) {
    val frame = DS.Palette.textPrimary
    val shape = DS.Shape.of(28.dp)
    val empty = DS.Palette.surfaceMuted
    val accent = DS.Palette.accent
    val colors = samples.map { it.swatch.soft to it.swatch.fill }
    val sun = Swatch.Gold.fill
    Canvas(modifier.requiredSize(PHONE_WIDTH.dp, PHONE_HEIGHT.dp).background(DS.Palette.surface, shape).border(3.5.dp, frame, shape)) {
        drawCircle(frame, 5.dp.toPx(), Offset(size.width / 2, 15.dp.toPx()))
        drawRoundRect(frame, Offset(43.dp.toPx(), size.height - 13.dp.toPx()), Size(34.dp.toPx(), 4.dp.toPx()), CornerRadius(2.dp.toPx()), alpha = 0.85f)
        val side = TILE.dp.toPx()
        for (index in 0 until COLUMNS * ROWS) {
            val center = tileCenter(index) * density
            translate(center.x - side / 2, center.y - side / 2) {
                if (isOut(index)) drawRoundRect(empty, size = Size(side, side), cornerRadius = CornerRadius(side * 0.2f)) else {
                    samplePhoto(samples[index], colors[index].first, colors[index].second, sun, side)
                }
            }
        }
        // Once the photos are in.
        val t = seconds.value - 0.75f
        if (scans && t > 0) {
            val top = GALLERY_TOP.dp.toPx()
            val height = (TILE * ROWS + TILE_GAP * (ROWS - 1)).dp.toPx()
            val eased = EaseInOut.transform(t % 2.2f / 2.2f)
            clipRect(top = top, bottom = top + height) {
                val left = tileCenter(0).x.dp.toPx() - side / 2
                drawRoundRect(accent, Offset(left, top + (height + 3.dp.toPx()) * eased - 3.dp.toPx()), Size(size.width - left * 2, 3.dp.toPx()), CornerRadius(1.5.dp.toPx()), alpha = (t / 0.3f).coerceAtMost(1f))
            }
        }
    }
}
