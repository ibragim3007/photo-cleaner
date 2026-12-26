package com.cleanme.feature.onboarding.intro

import android.os.Build
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.resources.R
import kotlin.math.PI
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sin

private typealias G = CleanseGeometry
private typealias S = CleanseScript

/**
 * The intro's centerpiece at its design size: the box, the photos, the beam and the dust. A pure
 * function of [time]. [showsLabel]: the status over the box, only while the intro plays.
 */
@Composable
internal fun CleanseHero(time: State<Float>, scene: CleanseScene, photos: CleansePhotos?, isSettled: Boolean, showsLabel: Boolean, modifier: Modifier = Modifier) {
    val surface = DS.Palette.surface
    val accent = DS.Palette.accent
    val hairline = DS.Palette.hairline
    val stroke = DS.Palette.stroke
    val alarmGround = Swatch.Delete.soft
    val alarmInk = Swatch.Delete.ink
    val dissolve = rememberDissolve(accent, DS.Palette.accentInk)
    Box(modifier.requiredSize(G.WIDTH.dp, G.HEIGHT.dp), Alignment.Center) {
        Box(
            Modifier.fillMaxSize().graphicsLayer {
                val t = time.value
                val appear = springCurve(t, 0.6f, 0.8f)
                translationX = S.shake(t) * density
                scaleX = 0.9f + 0.1f * appear
                scaleY = scaleX
                alpha = (t / 0.3f).coerceIn(0f, 1f)
                // The messy pile leans a little and straightens up as it's cleaned.
                rotationZ = -3 * S.tilt(t)
            },
        ) {
            Canvas(Modifier.fillMaxSize()) {
                val t = time.value
                val corner = CornerRadius(G.CORNER.dp.toPx())
                val alarm = S.alarm(t)
                drawRoundRect(surface, cornerRadius = corner)
                drawRoundRect(alarmGround, cornerRadius = corner, alpha = alarm)
                drawRoundRect(hairline, cornerRadius = corner, style = Stroke(1.dp.toPx()))
                val pulse = if (t > S.FILL_END && t < S.SWEEP_START + 0.4f) 0.5f + 0.5f * sin((t - S.FILL_END) * 2 * PI.toFloat() * 2.4f) else 0.5f
                drawRoundRect(alarmInk, cornerRadius = corner, style = Stroke(2.dp.toPx()), alpha = alarm * (0.6f + 0.4f * pulse))
                drawRoundRect(accent, cornerRadius = corner, style = Stroke(2.dp.toPx()), alpha = S.calm(t))
                freeSlots(t, stroke)
            }
            FreeRoom(time, isSettled, Modifier.align(Alignment.TopCenter).offset(y = G.FREE_CENTER_Y.dp).layout { measurable, constraints ->
                val placed = measurable.measure(constraints)
                layout(placed.width, 0) { placed.place(0, -placed.height / 2) }
            })
            if (photos != null) {
                // Everything that spills past the box.
                val stage = Modifier.requiredSize((G.WIDTH + G.STAGE_SIDE * 2).dp, (G.HEIGHT + G.STAGE_TOP + G.STAGE_BOTTOM).dp).offset(y = ((G.STAGE_BOTTOM - G.STAGE_TOP) / 2).dp)
                Canvas(stage.graphicsLayer {
                    val t = time.value
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && dissolve != null && t > S.SWEEP_START - 0.05f && t < S.SWEEP_END + 0.3f) renderEffect = dissolve.effect((S.front(t) + G.STAGE_TOP) * density, density)
                }) {
                    val t = time.value
                    if (t < S.SWEEP_END + 0.3f) inBox { for (index in scene.junk) drawTile(scene.tiles[index], t, photos, surface, fadesAtFront = dissolve == null) }
                }
                Canvas(stage) {
                    val t = time.value
                    inBox {
                        for (index in scene.kept) drawTile(scene.tiles[index], t, photos, surface)
                        if (t > S.SWEEP_START && t < S.SWEEP_END) beam(t, accent)
                        if (t > S.SWEEP_START && t < S.SWEEP_END + 2.2f) dust(t, scene, photos, accent)
                    }
                }
            }
        }
        AnimatedVisibility(showsLabel, Modifier.align(Alignment.TopCenter).offset(y = (-104).dp), fadeIn(tween(350)), fadeOut(tween(350))) { StatusLabel(time) }
    }
}

/** Draws in the box's own coordinates, one unit a dp. */
private inline fun DrawScope.inBox(block: DrawScope.() -> Unit) {
    val unit = density
    withTransform({
        scale(unit, unit, Offset.Zero)
        translate(G.STAGE_SIDE, G.STAGE_TOP)
    }) { block() }
}

/** The empty top half once the keepers have settled: dashed slots that fade out behind the count. */
private fun DrawScope.freeSlots(t: Float, color: Color) {
    if (t < S.SETTLE_START + 0.25f) return
    val unit = density
    withTransform({ scale(unit, unit, Offset.Zero) }) {
        val dash = Stroke(1.1f, pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.5f, 4f)))
        for (row in 0 until G.FIRST_KEPT_ROW) {
            val start = S.SETTLE_START + 0.3f + (G.FIRST_KEPT_ROW - 1 - row) * 0.07f
            val shown = smoothstep(start, start + 0.35f, t)
            for (column in 0 until G.COLUMNS) {
                val center = G.center(column, row)
                val fromCount = hypot((center.x - G.WIDTH / 2) / 118, (center.y - G.FREE_CENTER_Y) / 68)
                val side = G.TILE * (0.8f + 0.2f * shown) - 2
                drawRoundRect(
                    color, center - Offset(side / 2, side / 2), Size(side, side), CornerRadius(G.TILE_CORNER), dash, shown * (0.1f + 0.9f * smoothstep(0.7f, 1.35f, fromCount)),
                )
            }
        }
    }
}

private val tilePath = Path().apply {
    addRoundRect(RoundRect(-G.TILE / 2, -G.TILE / 2, G.TILE / 2, G.TILE / 2, CornerRadius(G.TILE_CORNER)))
}

/** [fadesAtFront]: phones without shaders fade a junk photo out as the beam passes it. */
private fun DrawScope.drawTile(tile: CleanseTile, t: Float, photos: CleansePhotos, border: Color, fadesAtFront: Boolean = false) {
    val pose = tile.pose(t) ?: return
    var opacity = pose.opacity
    if (fadesAtFront) opacity *= 1 - smoothstep(-0.2f, 1.2f, (S.front(t) - pose.center.y) / S.BAND)
    if (opacity <= 0.01f) return
    val half = G.TILE / 2
    withTransform({
        translate(pose.center.x, pose.center.y)
        rotate(pose.rotation * 180 / PI.toFloat(), Offset.Zero)
        scale(pose.scale, pose.scale, Offset.Zero)
    }) {
        clipPath(tilePath) {
            when (val look = tile.look) {
                is CleanseTile.Look.Photo -> photo(photos.photos[look.index], tile, opacity)
                is CleanseTile.Look.Blurred -> photo(photos.blurred(look.index), tile, opacity)
                is CleanseTile.Look.Dark -> {
                    photo(photos.photos[look.index], tile, opacity)
                    drawRect(Color.Black, Offset(-half, -half), Size(G.TILE, G.TILE), 0.58f * opacity)
                }
                is CleanseTile.Look.Screenshot -> screenshot(look.variant, opacity)
            }
            if (pose.flash > 0.01f) drawRect(border, Offset(-half, -half), Size(G.TILE, G.TILE), 0.6f * pose.flash)
        }
        // A thin ground-colored frame keeps overlapping photos apart.
        drawPath(tilePath, border, opacity, Stroke(1.5f))
    }
}

private fun DrawScope.photo(image: ImageBitmap, tile: CleanseTile, opacity: Float) {
    // The window of the photo that fills the tile.
    val side = (minOf(image.width, image.height) / tile.zoom).toInt()
    val origin = IntOffset(((image.width - side) * tile.anchor.x).toInt(), ((image.height - side) * tile.anchor.y).toInt())
    withTransform({ translate(-G.TILE / 2, -G.TILE / 2); scale(G.TILE / 100, G.TILE / 100, Offset.Zero) }) {
        drawImage(image, origin, IntSize(side, side), IntOffset.Zero, IntSize(100, 100), opacity)
    }
}

private val screenshotAccents = listOf(Color(0xFF3B6BFF), Color(0xFF2ECC7A), Color(0xFFFF9433), Color(0xFFFF5485), Color(0xFF8F61FF))
private fun screenshotGround(variant: Int) = if (variant % 2 == 1) Color(0xFF1C1C21) else Color(0xFFF6F6F7)

/** A fake app screen: an article, a chat or a photo grid, light or dark, in its own accent. */
private fun DrawScope.screenshot(variant: Int, opacity: Float) {
    val s = G.TILE
    val isDark = variant % 2 == 1
    val accent = screenshotAccents[variant % screenshotAccents.size]
    fun ink(level: Float) = (if (isDark) 0.85f - level * 0.55f else 0.2f + level * 0.6f).let { Color(it, it, it) }
    fun box(x: Float, y: Float, width: Float, height: Float, color: Color, alpha: Float = 1f, radius: Float = height / 2) =
        drawRoundRect(color, Offset((x - 0.5f) * s, (y - 0.5f) * s), Size(width * s, height * s), CornerRadius(radius * s), alpha = alpha * opacity)
    drawRect(screenshotGround(variant), Offset(-s / 2, -s / 2), Size(s, s), opacity)
    box(0.1f, 0.06f, 0.18f, 0.035f, ink(0.6f))
    box(0.74f, 0.06f, 0.16f, 0.035f, ink(0.6f))
    when (variant % 3) {
        0 -> {
            box(0.12f, 0.17f, 0.5f, 0.075f, ink(0f))
            box(0.12f, 0.32f, 0.76f, 0.26f, accent, 0.85f, 0.06f)
            box(0.12f, 0.65f, 0.72f, 0.045f, ink(0.7f))
            box(0.12f, 0.74f, 0.6f, 0.045f, ink(0.7f))
            box(0.12f, 0.83f, 0.66f, 0.045f, ink(0.7f))
        }
        1 -> {
            box(0.3f, 0.16f, 0.4f, 0.06f, ink(0.2f))
            listOf(Triple(0.1f, 0.52f, false), Triple(0.4f, 0.5f, true), Triple(0.1f, 0.42f, false), Triple(0.34f, 0.56f, true)).forEachIndexed { n, (x, width, isMine) ->
                box(x, 0.3f + n * 0.155f, width, 0.11f, if (isMine) accent else ink(0.8f), if (isMine) 0.9f else 0.55f, 0.05f)
            }
        }
        else -> {
            box(0.1f, 0.16f, 0.42f, 0.07f, ink(0f))
            repeat(9) { box(0.1f + it % 3 * 0.275f, 0.3f + it / 3 * 0.215f, 0.25f, 0.19f, accent, 0.35f + 0.13f * ((it + variant) % 5), 0.03f) }
        }
    }
}

/** The sweep: one solid blue line across the box. */
private fun DrawScope.beam(t: Float, color: Color) {
    val p = (t - S.SWEEP_START) / (S.SWEEP_END - S.SWEEP_START)
    val strength = smoothstep(0f, 0.07f, p) * (1 - smoothstep(0.86f, 1f, p))
    drawRoundRect(color, Offset(-14f, S.front(t) - 2), Size(G.WIDTH + 28, 4f), CornerRadius(2f), alpha = strength)
}

private val speck = FloatArray(5)

/** The junk crumbles into specks that turn from the photo's color to the brand's blue. */
private fun DrawScope.dust(t: Float, scene: CleanseScene, photos: CleansePhotos, accent: Color) {
    for (particle in scene.specks) {
        if (!particle.at(t, speck)) continue
        val base = when (val look = scene.tiles[particle.tile].look) {
            is CleanseTile.Look.Photo -> photos.color(look.index, particle.unit)
            is CleanseTile.Look.Blurred -> photos.color(look.index, particle.unit)
            is CleanseTile.Look.Dark -> lerp(Color.Black, photos.color(look.index, particle.unit), 0.4f)
            is CleanseTile.Look.Screenshot ->
                if (particle.unit.y in 0.3f..0.7f && particle.unit.x > 0.35f) screenshotAccents[look.variant % screenshotAccents.size] else screenshotGround(look.variant)
        }
        val (x, y, size) = speck
        drawRoundRect(
            lerp(base, accent, speck[4]), Offset(x - size / 2, y - size / 2), Size(size, size), CornerRadius(size * if (particle.isSparkle) 0.5f else 0.3f), alpha = speck[3].coerceIn(0f, 1f),
        )
    }
}

/** What's happening, with a ring of the used space. */
@Composable
private fun StatusLabel(time: State<Float>) {
    val phase by remember { derivedStateOf { if (time.value < S.SWEEP_START + 0.15f) 0 else if (time.value < S.SETTLE_END - 0.1f) 1 else 2 } }
    val tint = if (phase == 0) Swatch.Delete.ink else DS.Palette.accentInk
    val track = DS.Palette.surfaceMuted
    Row(
        Modifier.graphicsLayer { alpha = smoothstep(0.2f, 0.55f, time.value) }.background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape)
            .padding(horizontal = DS.Space.s, vertical = DS.Space.xs),
        Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically,
    ) {
        Canvas(Modifier.size(18.dp).padding(1.5.dp)) {
            val line = Stroke(3.dp.toPx(), cap = StrokeCap.Round)
            drawCircle(track, style = line)
            drawArc(tint, -90f, 360 * S.level(time.value), false, style = line)
        }
        AnimatedContent(phase, label = "status", transitionSpec = { fadeIn(tween(300)) togetherWith fadeOut(tween(200)) }) {
            DSText(
                stringResource(when (it) { 0 -> R.string.storage_full; 1 -> R.string.cleaning_up; else -> R.string.space_freed_up }), DS.Type.caption, color = if (it == 0) tint else DS.Palette.textPrimary, maxLines = 1,
                weight = FontWeight.SemiBold,
            )
        }
    }
}

/** “Room for 1,000+ new photos”, counted up in the free half while the box glides into its slot. */
@Composable
private fun FreeRoom(time: State<Float>, isSettled: Boolean, modifier: Modifier) {
    val count = remember { Animatable(if (isSettled) S.FREED_PHOTOS.toFloat() else 0f) }
    val plus = remember { Animatable(if (isSettled) 1f else 0f) }
    val isDue by remember { derivedStateOf { time.value >= S.COUNT_START } }
    LaunchedEffect(isDue) {
        if (!isDue) return@LaunchedEffect
        count.animateTo(S.FREED_PHOTOS.toFloat(), tween((S.COUNT_DURATION * 1000).toInt(), easing = CubicBezierEasing(0.33f, 1f, 0.68f, 1f)))
        plus.animateTo(1f, DS.Motion.springOf(0.38f, 0.5f))
    }
    fun Modifier.rise(delay: Float) = graphicsLayer {
        val shown = smoothstep(S.COUNT_START - 0.05f + delay, S.COUNT_START + 0.35f + delay, time.value)
        alpha = shown
        translationY = 12.dp.toPx() * (1 - shown)
        scaleX = 0.94f + 0.06f * shown
        scaleY = scaleX
    }
    // The box is a picture, scaled as a whole: its text doesn't follow the font size.
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(density.density, 1f)) {
        Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
            DSText(stringResource(R.string.room_for), DS.Type.rounded(18, FontWeight.SemiBold), Modifier.rise(-0.1f), DS.Palette.textSecondary)
            Row(Modifier.rise(0f), verticalAlignment = Alignment.CenterVertically) {
                val style = DS.Type.rounded(56, FontWeight.ExtraBold, digits = true).copy(lineHeight = 58.sp)
                DSText(dsFormat.number(count.value.roundToInt()), style, color = DS.Palette.accentInk, maxLines = 1)
                DSText("+", style, Modifier.graphicsLayer {
                    scaleX = 0.2f + 0.8f * plus.value
                    scaleY = scaleX
                    alpha = plus.value.coerceIn(0f, 1f)
                    transformOrigin = TransformOrigin(0f, 1f)
                }, DS.Palette.accentInk)
            }
            DSText(stringResource(R.string.new_photos_2), DS.Type.rounded(18, FontWeight.SemiBold), Modifier.rise(0.1f), DS.Palette.textSecondary)
        }
    }
}
