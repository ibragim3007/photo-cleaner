package com.cleanme.core.ui.mode

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.unit.Dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.glyphPath
import com.cleanme.core.designsystem.illustration.mountainPath
import com.cleanme.core.model.AppMode

/** What an illustration sits on. */
enum class ModeGround {
    /** The mode's solid tile: white cards with the picture in the swatch color. */
    Fill,

    /** A neutral card or screen: cards in the swatch color with a white picture. */
    Surface,

    /** Single-color artwork for Home's list and featured card. */
    Muted, Accent,
}

/** Flat illustration for each mode: solid shapes in the mode's color and white, like the app icon. */
@Composable
fun ModeIllustration(mode: AppMode, size: Dp, modifier: Modifier = Modifier, ground: ModeGround = ModeGround.Fill) {
    val swatch = if (ground == ModeGround.Accent) Swatch.Recommendation else mode.swatch
    val onColor = ground == ModeGround.Fill || ground == ModeGround.Accent
    val isPlain = ground == ModeGround.Muted || ground == ModeGround.Accent
    val pen = ModePen(
        card = if (onColor) swatch.onFill else swatch.fill,
        mark = if (onColor) swatch.fill else swatch.onFill,
        line = if (onColor) swatch.onFill else swatch.ink,
        ground = when (ground) {
            ModeGround.Fill, ModeGround.Accent -> swatch.fill
            ModeGround.Surface -> DS.Palette.surface
            ModeGround.Muted -> DS.Palette.surfaceMuted
        },
        onColor = onColor,
        own = BadgeColor(swatch.fill, swatch.onFill),
        delete = if (isPlain) null else BadgeColor(Swatch.Delete.fill, Swatch.Delete.onFill),
        keep = if (isPlain) null else BadgeColor(Swatch.Keep.fill, Swatch.Keep.onFill),
        gold = if (isPlain) null else BadgeColor(Swatch.Gold.fill, Swatch.Gold.onFill),
        badgeGround = swatch.onFill,
    )
    Canvas(modifier.size(size)) { with(pen) { draw(mode) } }
}

private class BadgeColor(val fill: Color, val onFill: Color)
private enum class CardKind { Photo, Video, Blank }

private class ModePen(
    val card: Color,
    val mark: Color,
    val line: Color,
    val ground: Color,
    val onColor: Boolean,
    val own: BadgeColor,
    val delete: BadgeColor?,
    val keep: BadgeColor?,
    val gold: BadgeColor?,
    val badgeGround: Color,
) {
    fun DrawScope.draw(mode: AppMode) {
        when (mode) {
            AppMode.SwipePhotos -> swipe(CardKind.Photo)
            AppMode.SwipeVideos -> swipe(CardKind.Video)
            AppMode.CompressPhotos -> compress(CardKind.Photo)
            AppMode.CompressVideos -> compress(CardKind.Video)
            AppMode.SimilarPhotos -> {
                card(CardKind.Photo, 0.56f, -9f, -0.15f, -0.08f)
                card(CardKind.Photo, 0.56f, 6f, 0.13f, 0.08f)
                badge(DSGlyph.Check, keep, 0.22f, 0.36f, 0.27f)
            }
            AppMode.JunkPhotos -> {
                card(CardKind.Photo, 0.54f, -12f, -0.16f, -0.06f)
                card(CardKind.Blank, 0.58f, 7f, 0.1f, 0.06f)
                badge(DSGlyph.Trash, delete, 0.24f, 0.36f, 0.27f)
            }
            AppMode.LivePhotos -> {
                for (side in floatArrayOf(-1f, 1f)) dashed(0.42f, 0.4f, 0.1f, side * 0.27f)
                card(CardKind.Photo, 0.62f, 0f, 0f, 0f)
                badge(DSGlyph.Check, keep, 0.22f, 0.29f, 0.25f)
            }
            AppMode.Tournament -> {
                card(CardKind.Photo, 0.5f, -6f, -0.22f, 0.12f)
                card(CardKind.Photo, 0.56f, 5f, 0.17f, 0.02f)
                badge(DSGlyph.CrownFill, gold, 0.26f, 0.19f, -0.26f)
            }
        }
    }

    private fun DrawScope.swipe(kind: CardKind) {
        card(kind, 0.6f, -14f, -0.15f, 0.05f)
        card(kind, 0.64f, 9f, 0.1f, -0.02f)
        badge(DSGlyph.Cross, delete, 0.24f, -0.36f, 0.27f)
        badge(DSGlyph.HeartFill, keep, 0.24f, 0.37f, -0.24f)
    }

    /** A card inside a dashed “original size” outline, arrows pointing inward. */
    private fun DrawScope.compress(kind: CardKind) {
        dashed(0.88f, 0.72f, 0.16f, 0f)
        val s = size.width
        for ((x, y, turn) in listOf(Triple(-1f, -1f, 0f), Triple(1f, -1f, 90f), Triple(1f, 1f, 180f), Triple(-1f, 1f, 270f))) {
            translate(x * s * 0.34f, y * s * 0.26f) {
                rotate(turn + 90f) {
                    val side = s * 0.09f
                    glyph(DSGlyph.ArrowUpRight, center, side, line, 0.17f)
                }
            }
        }
        card(kind, 0.46f, 0f, 0f, 0f)
        badge(DSGlyph.ArrowDown, null, 0.22f, 0.3f, 0.27f)
    }

    private fun DrawScope.dashed(width: Float, height: Float, radius: Float, x: Float) {
        val s = size.width
        val stroke = maxOf(1.5f * density, s * 0.022f)
        drawRoundRect(
            line, center + Offset(x * s - width * s / 2, -height * s / 2), Size(width * s, height * s), CornerRadius(radius * s),
            Stroke(stroke, cap = StrokeCap.Round, pathEffect = PathEffect.dashPathEffect(floatArrayOf(s * 0.055f, s * 0.05f))),
        )
    }

    /** A flat card with a ring in the ground's color, which separates overlapping cards. */
    private fun DrawScope.card(kind: CardKind, width: Float, angle: Float, x: Float, y: Float) {
        val w = size.width * width
        val h = w * 0.8f
        translate(x * size.width, y * size.height) {
            rotate(angle) {
                val origin = center - Offset(w / 2, h / 2)
                val ring = maxOf(1.5f * density, w * 0.04f)
                drawRoundRect(ground, origin, Size(w, h), CornerRadius(w * 0.2f))
                drawRoundRect(card, origin + Offset(ring, ring), Size(w - ring * 2, h - ring * 2), CornerRadius(w * 0.2f - ring))
                translate(origin.x, origin.y) { picture(kind, w, h) }
            }
        }
    }

    private fun DrawScope.picture(kind: CardKind, w: Float, h: Float) {
        when (kind) {
            CardKind.Photo -> {
                val inset = w * 0.1f
                val frame = Size(w - inset * 2, h - inset * 2)
                translate(inset, inset) {
                    clipPath(Path().apply { addRoundRect(RoundRect(Rect(Offset.Zero, frame), CornerRadius(w * 0.12f))) }) {
                        drawCircle(mark, w * 0.075f, Offset(frame.width * 0.76f, frame.height * 0.26f))
                        drawPath(mountainPath(frame, 0.72f, 0.55f, 0.4f), mark)
                        drawPath(mountainPath(frame, 0.32f, 0.38f, 0.5f), mark)
                    }
                }
            }
            CardKind.Video -> glyph(DSGlyph.PlayFill, Offset(w * 0.52f, h / 2), w * 0.3f, mark, 0f)
            CardKind.Blank -> rotate(-18f, Offset(w / 2, h / 2)) {
                drawRoundRect(mark, Offset(w * 0.22f, h / 2 - w * 0.035f), Size(w * 0.56f, w * 0.07f), CornerRadius(w))
            }
        }
    }

    /** On the mode's tile a badge is white with a colored symbol; on a neutral ground the other way round. */
    private fun DrawScope.badge(glyph: DSGlyph, color: BadgeColor?, side: Float, x: Float, y: Float) {
        val s = size.width * side
        val at = center + Offset(x * size.width, y * size.height)
        val shown = color ?: own
        val ring = maxOf(1.5f * density, s * 0.08f)
        drawCircle(ground, s / 2, at)
        drawCircle(if (onColor) badgeGround else shown.fill, s / 2 - ring, at)
        glyph(glyph, at, s * 0.44f, if (onColor) shown.fill else shown.onFill, 0.17f)
    }

    private fun DrawScope.glyph(glyph: DSGlyph, at: Offset, side: Float, color: Color, weight: Float) {
        val path = glyphPath(glyph, Size(side, side))
        translate(at.x - side / 2, at.y - side / 2) {
            drawPath(path, color, style = if (weight == 0f || glyph.isFilled) Fill else Stroke(side * weight, cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}
