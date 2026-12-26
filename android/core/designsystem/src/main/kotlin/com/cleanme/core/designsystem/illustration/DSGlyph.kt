package com.cleanme.core.designsystem.illustration

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import java.time.Clock
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * The app's icons, drawn by hand in a unit square and stroked with round caps, so they scale
 * cleanly from 16 to 64 dp and match the soft brand shapes.
 */
enum class DSGlyph(val isFilled: Boolean = false) {
    Gem, Squeeze, Frame, Chip, Shield, Sparkle, Feather, SoundOn, SoundOff, Live, GridSpot, Copies, Phone, Gear,
    Document, Star, Trash, Compare, Grid, Cards, Lock, Unlock, Restore, Restart, More, Share, Trophy,

    // Everyday symbols iOS takes from SF Symbols.
    Check, Cross, Plus, Minus, ChevronLeft, ChevronRight, ChevronDown, ChevronUp, ArrowRight, ArrowUp, ArrowDown,
    ArrowUpRight, Undo, Refresh, Gift, Clock, Calendar, Photo, Images, Video, Bell, Eye, EyeOff, Envelope, Bubble,
    Person, Lightning, Infinity, Warning, Info, Folder, Search, Moon, Hand, Backspace, Fingerprint, Chart, Tag, Drive,
    Cloud, Text, Zoom, Pencil, Pin, Swap,

    HeartFill(true), StarFill(true), PlayFill(true), PauseFill(true), FlameFill(true), CrownFill(true), DotFill(true), ThumbUpFill(true),
    ;

    internal fun path(size: Size): Path = GlyphPen(size).also { it.draw(this) }.path
}

/** A glyph's outline in a box of [size], for illustrations that draw it themselves. */
fun glyphPath(glyph: DSGlyph, size: Size): Path = glyph.path(size)

@Composable
fun DSIcon(
    glyph: DSGlyph,
    modifier: Modifier = Modifier,
    size: Dp = 22.dp,
    /** Stroke width as a share of the size. */
    weight: Float = 0.085f,
    color: Color = DS.Palette.textPrimary,
) {
    Spacer(
        modifier.size(size).drawWithCache {
            val path = glyph.path(this.size)
            val width = maxOf(1.4.dp.toPx(), this.size.width * weight)
            val style = if (glyph.isFilled) Fill else Stroke(width, cap = StrokeCap.Round, join = StrokeJoin.Round)
            onDrawBehind { drawPath(path, color, style = style) }
        },
    )
}

/** A glyph in the swatch's ink on its soft rounded square. */
@Composable
fun DSGlyphBadge(glyph: DSGlyph, modifier: Modifier = Modifier, swatch: Swatch = Swatch.Ocean, size: Dp = DS.Size.iconBadge) {
    Box(
        modifier.size(size).background(swatch.soft, DS.Shape.of(size * 0.32f)),
        contentAlignment = Alignment.Center,
    ) {
        DSIcon(glyph, size = size * 0.5f, color = swatch.ink)
    }
}

private class GlyphPen(private val size: Size) {
    val path = Path()
    private val w = size.width
    private val h = size.height

    private fun move(x: Double, y: Double) = path.moveTo((x * w).toFloat(), (y * h).toFloat())
    private fun line(x: Double, y: Double) = path.lineTo((x * w).toFloat(), (y * h).toFloat())
    private fun quad(cx: Double, cy: Double, x: Double, y: Double) =
        path.quadraticTo((cx * w).toFloat(), (cy * h).toFloat(), (x * w).toFloat(), (y * h).toFloat())

    private fun cubic(ax: Double, ay: Double, bx: Double, by: Double, x: Double, y: Double) = path.cubicTo(
        (ax * w).toFloat(), (ay * h).toFloat(), (bx * w).toFloat(), (by * h).toFloat(), (x * w).toFloat(), (y * h).toFloat(),
    )

    private fun poly(vararg xy: Double, closed: Boolean = false) {
        move(xy[0], xy[1])
        for (i in 2 until xy.size step 2) line(xy[i], xy[i + 1])
        if (closed) path.close()
    }

    private fun rounded(x: Double, y: Double, width: Double, height: Double, radius: Double) = path.addRoundRect(
        RoundRect(rect(x, y, width, height), CornerRadius((radius * w).toFloat())),
    )

    private fun oval(x: Double, y: Double, side: Double) = path.addOval(rect(x, y, side, side))

    private fun rect(x: Double, y: Double, width: Double, height: Double) =
        Rect(Offset((x * w).toFloat(), (y * h).toFloat()), Size((width * w).toFloat(), (height * h).toFloat()))

    private fun arc(cx: Double, cy: Double, radius: Double, start: Double, sweep: Double) =
        path.addArc(rect(cx - radius, cy - radius, radius * 2, radius * 2), start.toFloat(), sweep.toFloat())

    private fun star(cy: Double, outer: Double, inner: Double) {
        val points = DoubleArray(20)
        for (i in 0 until 10) {
            val radius = if (i % 2 == 0) outer else inner
            val angle = (i * 36.0 - 90) * PI / 180
            points[i * 2] = 0.5 + radius * cos(angle)
            points[i * 2 + 1] = cy + radius * sin(angle)
        }
        poly(*points, closed = true)
    }

    fun draw(glyph: DSGlyph) {
        when (glyph) {
            DSGlyph.Gem -> {
                poly(0.28, 0.16, 0.72, 0.16, 0.92, 0.40, 0.5, 0.88, 0.08, 0.40, closed = true)
                poly(0.08, 0.40, 0.92, 0.40)
                poly(0.42, 0.16, 0.35, 0.40, 0.5, 0.88)
                poly(0.58, 0.16, 0.65, 0.40, 0.5, 0.88)
            }
            DSGlyph.Squeeze -> {
                rounded(0.37, 0.22, 0.26, 0.56, 0.07)
                poly(0.06, 0.5, 0.25, 0.5)
                poly(0.16, 0.39, 0.25, 0.5, 0.16, 0.61)
                poly(0.94, 0.5, 0.75, 0.5)
                poly(0.84, 0.39, 0.75, 0.5, 0.84, 0.61)
            }
            DSGlyph.Frame -> {
                poly(0.1, 0.34, 0.1, 0.16, 0.28, 0.16)
                poly(0.72, 0.16, 0.9, 0.16, 0.9, 0.34)
                poly(0.9, 0.66, 0.9, 0.84, 0.72, 0.84)
                poly(0.28, 0.84, 0.1, 0.84, 0.1, 0.66)
                poly(0.42, 0.36, 0.64, 0.5, 0.42, 0.64, closed = true)
            }
            DSGlyph.Chip -> {
                rounded(0.24, 0.24, 0.52, 0.52, 0.1)
                rounded(0.41, 0.41, 0.18, 0.18, 0.04)
                for (t in doubleArrayOf(0.38, 0.62)) {
                    poly(t, 0.08, t, 0.24)
                    poly(t, 0.76, t, 0.92)
                    poly(0.08, t, 0.24, t)
                    poly(0.76, t, 0.92, t)
                }
            }
            DSGlyph.Shield -> {
                move(0.5, 0.08)
                quad(0.68, 0.18, 0.86, 0.22)
                line(0.86, 0.46)
                cubic(0.86, 0.70, 0.70, 0.84, 0.5, 0.92)
                cubic(0.30, 0.84, 0.14, 0.70, 0.14, 0.46)
                line(0.14, 0.22)
                quad(0.32, 0.18, 0.5, 0.08)
                path.close()
                poly(0.34, 0.50, 0.46, 0.62, 0.67, 0.39)
            }
            DSGlyph.Sparkle -> path.addPath(sparklePath(Size(w * 0.8f, h * 0.8f)), Offset(w * 0.1f, h * 0.1f))
            DSGlyph.Feather -> {
                poly(0.16, 0.86, 0.62, 0.40)
                move(0.30, 0.72)
                cubic(0.24, 0.40, 0.52, 0.12, 0.86, 0.14)
                cubic(0.88, 0.48, 0.60, 0.74, 0.30, 0.72)
            }
            DSGlyph.SoundOn, DSGlyph.SoundOff -> {
                poly(0.10, 0.38, 0.24, 0.38, 0.46, 0.18, 0.46, 0.82, 0.24, 0.62, 0.10, 0.62, closed = true)
                if (glyph == DSGlyph.SoundOn) {
                    move(0.62, 0.36); quad(0.70, 0.50, 0.62, 0.64)
                    move(0.74, 0.24); quad(0.90, 0.50, 0.74, 0.76)
                } else {
                    poly(0.62, 0.38, 0.86, 0.62)
                    poly(0.86, 0.38, 0.62, 0.62)
                }
            }
            DSGlyph.Live -> {
                oval(0.4, 0.4, 0.2)
                oval(0.24, 0.24, 0.52)
                repeat(14) { arc(0.5, 0.5, 0.42, it * 360.0 / 14, 7.0) }
            }
            DSGlyph.Copies -> {
                rounded(0.32, 0.32, 0.56, 0.56, 0.12)
                move(0.12, 0.62); line(0.12, 0.24); quad(0.12, 0.12, 0.24, 0.12); line(0.62, 0.12)
                poly(0.47, 0.60, 0.57, 0.70, 0.74, 0.51)
            }
            DSGlyph.Phone -> {
                rounded(0.24, 0.08, 0.52, 0.84, 0.13)
                poly(0.44, 0.18, 0.56, 0.18)
                poly(0.42, 0.82, 0.58, 0.82)
            }
            DSGlyph.Gear -> {
                val points = mutableListOf<Double>()
                fun polar(radius: Double, degrees: Double) {
                    points += 0.5 + radius * cos(degrees * PI / 180)
                    points += 0.5 + radius * sin(degrees * PI / 180)
                }
                repeat(8) {
                    val mid = it * 45.0 - 90
                    polar(0.33, mid - 15); polar(0.44, mid - 8); polar(0.44, mid + 8); polar(0.33, mid + 15)
                }
                poly(*points.toDoubleArray(), closed = true)
                oval(0.37, 0.37, 0.26)
            }
            DSGlyph.Document -> {
                move(0.58, 0.08); line(0.30, 0.08); quad(0.18, 0.08, 0.18, 0.20); line(0.18, 0.80)
                quad(0.18, 0.92, 0.30, 0.92); line(0.70, 0.92); quad(0.82, 0.92, 0.82, 0.80); line(0.82, 0.32)
                path.close()
                poly(0.58, 0.08, 0.58, 0.32, 0.82, 0.32)
                poly(0.34, 0.54, 0.66, 0.54)
                poly(0.34, 0.72, 0.56, 0.72)
            }
            DSGlyph.Star -> star(0.54, 0.42, 0.19)
            DSGlyph.StarFill -> star(0.54, 0.48, 0.23)
            DSGlyph.Trash -> {
                poly(0.12, 0.24, 0.88, 0.24)
                move(0.38, 0.24); line(0.38, 0.16); quad(0.38, 0.10, 0.44, 0.10); line(0.56, 0.10)
                quad(0.62, 0.10, 0.62, 0.16); line(0.62, 0.24)
                move(0.20, 0.24); line(0.25, 0.80); quad(0.26, 0.91, 0.36, 0.91); line(0.64, 0.91)
                quad(0.74, 0.91, 0.75, 0.80); line(0.80, 0.24)
                poly(0.42, 0.42, 0.42, 0.74)
                poly(0.58, 0.42, 0.58, 0.74)
            }
            DSGlyph.Compare -> {
                move(0.44, 0.18); line(0.24, 0.18); quad(0.10, 0.18, 0.10, 0.32); line(0.10, 0.68)
                quad(0.10, 0.82, 0.24, 0.82); line(0.44, 0.82)
                move(0.56, 0.18); line(0.76, 0.18); quad(0.90, 0.18, 0.90, 0.32); line(0.90, 0.68)
                quad(0.90, 0.82, 0.76, 0.82); line(0.56, 0.82)
                poly(0.5, 0.06, 0.5, 0.38)
                poly(0.5, 0.62, 0.5, 0.94)
                oval(0.38, 0.38, 0.24)
            }
            DSGlyph.Grid -> for (row in 0..1) for (column in 0..1) {
                rounded(0.11 + column * 0.44, 0.11 + row * 0.44, 0.34, 0.34, 0.102)
            }
            DSGlyph.Cards -> {
                // The card leans the way it's being thrown.
                val card = Path().apply {
                    addRoundRect(RoundRect(rect(0.30, 0.19, 0.40, 0.62), CornerRadius(w * 0.09f)))
                }
                card.transform(
                    Matrix().apply {
                        translate(w / 2, h / 2)
                        rotateZ(16f)
                        translate(-w / 2, -h / 2)
                    },
                )
                path.addPath(card)
                poly(0.17, 0.38, 0.06, 0.5, 0.17, 0.62)
                poly(0.83, 0.38, 0.94, 0.5, 0.83, 0.62)
            }
            DSGlyph.Lock, DSGlyph.Unlock -> {
                rounded(0.18, 0.44, 0.64, 0.48, 0.14)
                if (glyph == DSGlyph.Lock) {
                    move(0.32, 0.44); line(0.32, 0.30); cubic(0.32, 0.06, 0.68, 0.06, 0.68, 0.30); line(0.68, 0.44)
                } else {
                    move(0.32, 0.44); line(0.32, 0.24); cubic(0.32, 0.0, 0.68, 0.0, 0.68, 0.24); line(0.68, 0.31)
                }
                oval(0.45, 0.57, 0.1)
                poly(0.5, 0.67, 0.5, 0.76)
            }
            DSGlyph.Restore -> {
                move(0.16, 0.36); line(0.60, 0.36); cubic(0.92, 0.36, 0.92, 0.84, 0.60, 0.84); line(0.32, 0.84)
                poly(0.34, 0.18, 0.16, 0.36, 0.34, 0.54)
            }
            DSGlyph.Undo -> {
                move(0.18, 0.40); line(0.60, 0.40); cubic(0.90, 0.40, 0.90, 0.82, 0.60, 0.82); line(0.40, 0.82)
                poly(0.36, 0.20, 0.16, 0.40, 0.36, 0.60)
            }
            DSGlyph.Restart -> {
                arc(0.5, 0.54, 0.33, -90.0, 295.0)
                poly(0.60, 0.07, 0.47, 0.21, 0.60, 0.35)
            }
            DSGlyph.Refresh -> {
                arc(0.5, 0.5, 0.34, -40.0, 290.0)
                poly(0.80, 0.10, 0.78, 0.30, 0.58, 0.28)
            }
            DSGlyph.More -> for (x in doubleArrayOf(0.2, 0.5, 0.8)) oval(x - 0.04, 0.46, 0.08)
            DSGlyph.Share -> {
                move(0.34, 0.40); line(0.28, 0.40); quad(0.18, 0.40, 0.18, 0.50); line(0.18, 0.78)
                quad(0.18, 0.88, 0.28, 0.88); line(0.72, 0.88); quad(0.82, 0.88, 0.82, 0.78); line(0.82, 0.50)
                quad(0.82, 0.40, 0.72, 0.40); line(0.66, 0.40)
                poly(0.5, 0.62, 0.5, 0.10)
                poly(0.35, 0.25, 0.5, 0.10, 0.65, 0.25)
            }
            DSGlyph.Trophy -> {
                move(0.27, 0.12); line(0.73, 0.12); line(0.73, 0.36); cubic(0.73, 0.70, 0.27, 0.70, 0.27, 0.36)
                path.close()
                for (side in doubleArrayOf(-1.0, 1.0)) {
                    move(0.5 + side * 0.23, 0.20); line(0.5 + side * 0.41, 0.20)
                    quad(0.5 + side * 0.41, 0.46, 0.5 + side * 0.20, 0.47)
                }
                poly(0.5, 0.62, 0.5, 0.86)
                poly(0.31, 0.88, 0.69, 0.88)
            }
            DSGlyph.GridSpot -> for (row in 0..2) for (column in 0..2) {
                val x = 0.10 + column * 0.29
                val y = 0.10 + row * 0.29
                if (row == 1 && column == 1) {
                    rounded(x, y, 0.22, 0.22, 0.066)
                    rounded(x + 0.066, y + 0.066, 0.088, 0.088, 0.026)
                } else {
                    rounded(x + 0.048, y + 0.048, 0.124, 0.124, 0.05)
                }
            }

            DSGlyph.Check -> poly(0.16, 0.54, 0.40, 0.76, 0.84, 0.26)
            DSGlyph.Cross -> { poly(0.22, 0.22, 0.78, 0.78); poly(0.78, 0.22, 0.22, 0.78) }
            DSGlyph.Plus -> { poly(0.5, 0.16, 0.5, 0.84); poly(0.16, 0.5, 0.84, 0.5) }
            DSGlyph.Minus -> poly(0.16, 0.5, 0.84, 0.5)
            DSGlyph.ChevronLeft -> poly(0.62, 0.16, 0.30, 0.5, 0.62, 0.84)
            DSGlyph.ChevronRight -> poly(0.38, 0.16, 0.70, 0.5, 0.38, 0.84)
            DSGlyph.ChevronDown -> poly(0.16, 0.36, 0.5, 0.68, 0.84, 0.36)
            DSGlyph.ChevronUp -> poly(0.16, 0.64, 0.5, 0.32, 0.84, 0.64)
            DSGlyph.ArrowRight -> { poly(0.12, 0.5, 0.86, 0.5); poly(0.56, 0.20, 0.86, 0.5, 0.56, 0.80) }
            DSGlyph.ArrowUp -> { poly(0.5, 0.88, 0.5, 0.14); poly(0.20, 0.44, 0.5, 0.14, 0.80, 0.44) }
            DSGlyph.ArrowDown -> { poly(0.5, 0.12, 0.5, 0.86); poly(0.20, 0.56, 0.5, 0.86, 0.80, 0.56) }
            DSGlyph.ArrowUpRight -> { poly(0.20, 0.80, 0.78, 0.22); poly(0.34, 0.20, 0.80, 0.20, 0.80, 0.66) }
            DSGlyph.Swap -> {
                poly(0.12, 0.34, 0.86, 0.34); poly(0.66, 0.14, 0.86, 0.34, 0.66, 0.54)
                poly(0.88, 0.70, 0.14, 0.70); poly(0.32, 0.52, 0.14, 0.70, 0.32, 0.88)
            }
            DSGlyph.Gift -> {
                rounded(0.10, 0.30, 0.80, 0.18, 0.05)
                move(0.17, 0.48); line(0.17, 0.82); quad(0.17, 0.90, 0.25, 0.90); line(0.75, 0.90)
                quad(0.83, 0.90, 0.83, 0.82); line(0.83, 0.48)
                poly(0.5, 0.30, 0.5, 0.90)
                move(0.5, 0.30); cubic(0.30, 0.30, 0.20, 0.10, 0.34, 0.10); cubic(0.44, 0.10, 0.5, 0.20, 0.5, 0.30)
                move(0.5, 0.30); cubic(0.70, 0.30, 0.80, 0.10, 0.66, 0.10); cubic(0.56, 0.10, 0.5, 0.20, 0.5, 0.30)
            }
            DSGlyph.Clock -> { oval(0.12, 0.12, 0.76); poly(0.5, 0.28, 0.5, 0.52, 0.66, 0.62) }
            DSGlyph.Calendar -> {
                rounded(0.12, 0.18, 0.76, 0.70, 0.14)
                poly(0.12, 0.40, 0.88, 0.40)
                poly(0.32, 0.08, 0.32, 0.26)
                poly(0.68, 0.08, 0.68, 0.26)
            }
            DSGlyph.Photo -> {
                rounded(0.10, 0.16, 0.80, 0.68, 0.14)
                oval(0.26, 0.30, 0.13)
                poly(0.12, 0.74, 0.38, 0.52, 0.54, 0.66, 0.68, 0.50, 0.88, 0.68)
            }
            DSGlyph.Images -> {
                rounded(0.10, 0.28, 0.66, 0.60, 0.12)
                move(0.28, 0.12); line(0.78, 0.12); quad(0.90, 0.12, 0.90, 0.24); line(0.90, 0.70)
                poly(0.12, 0.78, 0.34, 0.58, 0.48, 0.70, 0.58, 0.60, 0.74, 0.74)
            }
            DSGlyph.Video -> {
                rounded(0.08, 0.24, 0.58, 0.52, 0.12)
                poly(0.66, 0.46, 0.90, 0.30, 0.90, 0.70, 0.66, 0.54)
            }
            DSGlyph.Bell -> {
                move(0.18, 0.70); quad(0.28, 0.60, 0.28, 0.42); cubic(0.28, 0.10, 0.72, 0.10, 0.72, 0.42)
                quad(0.72, 0.60, 0.82, 0.70); path.close()
                move(0.40, 0.84); quad(0.5, 0.94, 0.60, 0.84)
            }
            DSGlyph.Eye, DSGlyph.EyeOff -> {
                move(0.06, 0.5); quad(0.28, 0.20, 0.5, 0.20); quad(0.72, 0.20, 0.94, 0.5)
                quad(0.72, 0.80, 0.5, 0.80); quad(0.28, 0.80, 0.06, 0.5); path.close()
                oval(0.37, 0.37, 0.26)
                if (glyph == DSGlyph.EyeOff) poly(0.16, 0.12, 0.84, 0.88)
            }
            DSGlyph.Envelope -> { rounded(0.08, 0.20, 0.84, 0.60, 0.12); poly(0.14, 0.28, 0.5, 0.56, 0.86, 0.28) }
            DSGlyph.Bubble -> {
                move(0.26, 0.14); line(0.74, 0.14); quad(0.90, 0.14, 0.90, 0.30); line(0.90, 0.56)
                quad(0.90, 0.72, 0.74, 0.72); line(0.46, 0.72); line(0.26, 0.90); line(0.26, 0.72)
                quad(0.10, 0.72, 0.10, 0.56); line(0.10, 0.30); quad(0.10, 0.14, 0.26, 0.14); path.close()
            }
            DSGlyph.Person -> { oval(0.33, 0.12, 0.34); move(0.14, 0.88); cubic(0.14, 0.52, 0.86, 0.52, 0.86, 0.88) }
            DSGlyph.Lightning -> poly(0.56, 0.08, 0.20, 0.56, 0.48, 0.56, 0.42, 0.92, 0.80, 0.42, 0.52, 0.42, closed = true)
            DSGlyph.Infinity -> {
                move(0.5, 0.5); cubic(0.36, 0.24, 0.06, 0.24, 0.06, 0.5); cubic(0.06, 0.76, 0.36, 0.76, 0.5, 0.5)
                cubic(0.64, 0.24, 0.94, 0.24, 0.94, 0.5); cubic(0.94, 0.76, 0.64, 0.76, 0.5, 0.5)
            }
            DSGlyph.Warning -> {
                poly(0.5, 0.12, 0.92, 0.86, 0.08, 0.86, closed = true)
                poly(0.5, 0.40, 0.5, 0.60)
                poly(0.5, 0.735, 0.5, 0.74)
            }
            DSGlyph.Info -> { oval(0.10, 0.10, 0.80); poly(0.5, 0.46, 0.5, 0.70); poly(0.5, 0.295, 0.5, 0.30) }
            DSGlyph.Folder -> {
                move(0.10, 0.74); line(0.10, 0.26); quad(0.10, 0.18, 0.18, 0.18); line(0.38, 0.18); line(0.48, 0.30)
                line(0.82, 0.30); quad(0.90, 0.30, 0.90, 0.38); line(0.90, 0.74); quad(0.90, 0.82, 0.82, 0.82)
                line(0.18, 0.82); quad(0.10, 0.82, 0.10, 0.74); path.close()
            }
            DSGlyph.Search -> { oval(0.12, 0.12, 0.56); poly(0.61, 0.61, 0.88, 0.88) }
            DSGlyph.Zoom -> {
                oval(0.12, 0.12, 0.56); poly(0.61, 0.61, 0.88, 0.88)
                poly(0.40, 0.28, 0.40, 0.52); poly(0.28, 0.40, 0.52, 0.40)
            }
            DSGlyph.Moon -> {
                move(0.40, 0.10); cubic(0.10, 0.60, 0.50, 0.96, 0.90, 0.66); cubic(0.60, 0.72, 0.30, 0.50, 0.40, 0.10)
                path.close()
            }
            DSGlyph.Hand -> {
                move(0.40, 0.56); line(0.40, 0.18); quad(0.40, 0.10, 0.47, 0.10); quad(0.54, 0.10, 0.54, 0.18)
                line(0.54, 0.44); line(0.76, 0.50); quad(0.84, 0.53, 0.83, 0.62); line(0.79, 0.82)
                quad(0.77, 0.90, 0.69, 0.90); line(0.46, 0.90); quad(0.40, 0.90, 0.36, 0.85); line(0.17, 0.62)
                quad(0.22, 0.52, 0.32, 0.56); line(0.40, 0.64)
            }
            DSGlyph.Backspace -> {
                poly(0.34, 0.20, 0.90, 0.20, 0.90, 0.80, 0.34, 0.80, 0.08, 0.5, closed = true)
                poly(0.50, 0.38, 0.72, 0.62); poly(0.72, 0.38, 0.50, 0.62)
            }
            DSGlyph.Fingerprint -> {
                arc(0.5, 0.5, 0.40, 200.0, 140.0)
                move(0.22, 0.66); cubic(0.24, 0.24, 0.76, 0.24, 0.78, 0.56); line(0.76, 0.72)
                move(0.34, 0.80); cubic(0.38, 0.62, 0.36, 0.42, 0.5, 0.42); cubic(0.66, 0.42, 0.64, 0.66, 0.60, 0.86)
                move(0.5, 0.56); quad(0.50, 0.76, 0.46, 0.90)
            }
            DSGlyph.Chart -> { poly(0.18, 0.84, 0.18, 0.56); poly(0.5, 0.84, 0.5, 0.18); poly(0.82, 0.84, 0.82, 0.38) }
            DSGlyph.Tag -> {
                poly(0.12, 0.14, 0.48, 0.14, 0.88, 0.54, 0.54, 0.88, 0.12, 0.48, closed = true)
                oval(0.26, 0.27, 0.09)
            }
            DSGlyph.Drive -> {
                rounded(0.10, 0.54, 0.80, 0.30, 0.09)
                poly(0.12, 0.58, 0.26, 0.18, 0.74, 0.18, 0.88, 0.58)
                poly(0.70, 0.69, 0.72, 0.69)
            }
            DSGlyph.Cloud -> {
                move(0.28, 0.78); cubic(0.02, 0.78, 0.02, 0.44, 0.26, 0.44); cubic(0.28, 0.12, 0.70, 0.14, 0.72, 0.42)
                cubic(0.98, 0.42, 0.98, 0.78, 0.74, 0.78); path.close()
            }
            DSGlyph.Text -> { poly(0.14, 0.26, 0.86, 0.26); poly(0.14, 0.5, 0.86, 0.5); poly(0.14, 0.74, 0.58, 0.74) }
            DSGlyph.Pencil -> {
                poly(0.16, 0.84, 0.20, 0.64, 0.70, 0.14, 0.86, 0.30, 0.36, 0.80, closed = true)
                poly(0.58, 0.26, 0.74, 0.42)
            }
            DSGlyph.Pin -> {
                move(0.5, 0.92); cubic(0.10, 0.56, 0.14, 0.10, 0.5, 0.10); cubic(0.86, 0.10, 0.90, 0.56, 0.5, 0.92)
                path.close()
                oval(0.38, 0.30, 0.24)
            }

            DSGlyph.HeartFill -> {
                move(0.5, 0.88); cubic(0.02, 0.56, 0.02, 0.12, 0.29, 0.12); quad(0.43, 0.12, 0.5, 0.28)
                quad(0.57, 0.12, 0.71, 0.12); cubic(0.98, 0.12, 0.98, 0.56, 0.5, 0.88); path.close()
            }
            DSGlyph.PlayFill -> {
                move(0.24, 0.18); quad(0.24, 0.08, 0.34, 0.13); line(0.84, 0.43); quad(0.94, 0.5, 0.84, 0.57)
                line(0.34, 0.87); quad(0.24, 0.92, 0.24, 0.82); path.close()
            }
            DSGlyph.PauseFill -> { rounded(0.22, 0.12, 0.20, 0.76, 0.07); rounded(0.58, 0.12, 0.20, 0.76, 0.07) }
            DSGlyph.FlameFill -> {
                move(0.52, 0.04); cubic(0.56, 0.26, 0.86, 0.36, 0.86, 0.64); cubic(0.86, 0.84, 0.70, 0.96, 0.5, 0.96)
                cubic(0.30, 0.96, 0.14, 0.84, 0.14, 0.62); cubic(0.14, 0.46, 0.24, 0.38, 0.28, 0.26)
                quad(0.36, 0.32, 0.38, 0.42); cubic(0.50, 0.32, 0.54, 0.20, 0.52, 0.04); path.close()
            }
            DSGlyph.CrownFill -> {
                poly(0.08, 0.26, 0.30, 0.46, 0.5, 0.14, 0.70, 0.46, 0.92, 0.26, 0.82, 0.70, 0.18, 0.70, closed = true)
                rounded(0.18, 0.77, 0.64, 0.11, 0.05)
            }
            DSGlyph.DotFill -> oval(0.1, 0.1, 0.8)
            DSGlyph.ThumbUpFill -> {
                rounded(0.06, 0.42, 0.18, 0.48, 0.07)
                move(0.30, 0.46); line(0.46, 0.12); quad(0.49, 0.05, 0.56, 0.07); quad(0.68, 0.11, 0.66, 0.24); line(0.63, 0.38)
                line(0.82, 0.38); quad(0.96, 0.39, 0.94, 0.53); line(0.88, 0.80); quad(0.85, 0.92, 0.73, 0.92); line(0.46, 0.92)
                quad(0.36, 0.92, 0.30, 0.86); path.close()
            }
        }
    }
}

/** Four-point sparkle, as on the app icon. */
fun sparklePath(size: Size): Path = Path().apply {
    val cx = size.width / 2
    val cy = size.height / 2
    val dx = size.width * 0.07f
    val dy = size.height * 0.07f
    moveTo(cx, 0f)
    quadraticTo(cx + dx, cy - dy, size.width, cy)
    quadraticTo(cx + dx, cy + dy, cx, size.height)
    quadraticTo(cx - dx, cy + dy, 0f, cy)
    quadraticTo(cx - dx, cy - dy, cx, 0f)
    close()
}
