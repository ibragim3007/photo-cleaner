package com.cleanme.core.designsystem.illustration

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.unit.Dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch

/**
 * Flat white “photo frame”: the core brand glyph, like the app icon. White in both themes because
 * it sits on colored tiles. Where two cards overlap on one color, pass [outline] (usually the
 * tile's color) to keep their edges apart.
 */
@Composable
fun DSMediaCard(isVideo: Boolean, width: Dp, modifier: Modifier = Modifier, outline: Color? = null) {
    val sun = Swatch.Gold.fill
    val far = Swatch.Sky.fill
    val near = Swatch.Ocean.fill
    val sky = Swatch.Sky.soft
    val film = Swatch.Grape.fill
    val radius = width * 0.2f
    val edge = width * 0.03f
    Box(
        modifier
            .size(width, width * 0.8f)
            .drawBehind {
                if (outline != null) {
                    val e = edge.toPx()
                    drawRoundRect(
                        outline, Offset(-e, -e), Size(size.width + e * 2, size.height + e * 2),
                        CornerRadius(radius.toPx() + e),
                    )
                }
            }
            .background(Color.White, DS.Shape.of(radius))
            .padding(width * 0.085f)
            .clip(DS.Shape.of(radius * 0.7f)),
    ) {
        Canvas(Modifier.fillMaxSize()) {
            if (isVideo) {
                drawRect(film)
                drawCircle(Color.White, size.width * 0.17f)
                drawPath(playPath(size.width * 0.15f), film, Offset(size.width / 2 - size.width * 0.06f, size.height / 2 - size.width * 0.075f))
            } else {
                drawRect(sky)
                drawCircle(sun, size.width * 0.12f, Offset(size.width * 0.75f, size.height * 0.3f))
                drawPath(mountainPath(size, 0.7f, 0.5f, 0.42f), far)
                drawPath(mountainPath(size, 0.34f, 0.38f, 0.52f), near)
            }
        }
    }
}

private fun DrawScope.drawPath(path: Path, color: Color, at: Offset) {
    path.translate(at)
    drawPath(path, color)
}

private fun playPath(side: Float) = Path().apply {
    moveTo(0f, 0f)
    lineTo(side * 0.92f, side / 2)
    lineTo(0f, side)
    close()
}

/** Soft rounded mountain; [spread] is the half-width of its base relative to the width. */
fun mountainPath(size: Size, peakX: Float, peakY: Float, spread: Float): Path = Path().apply {
    val px = peakX * size.width
    val py = peakY * size.height
    val half = spread * size.width
    val base = size.height + 1
    moveTo(px - half, base)
    cubicTo(px - half * 0.55f, base - (base - py) * 0.55f, px - half * 0.28f, py, px, py)
    cubicTo(px + half * 0.28f, py, px + half * 0.55f, base - (base - py) * 0.55f, px + half, base)
    close()
}

/** A solid swatch disc with a white ring and icon: a sticker that reads on tiles and photos. */
@Composable
fun DSGlossyBadge(glyph: DSGlyph, swatch: Swatch, size: Dp, modifier: Modifier = Modifier, isLight: Boolean = false) {
    val ground = if (isLight) {
        Modifier.background(swatch.soft, CircleShape)
    } else {
        Modifier.background(swatch.fill, CircleShape).border(size * 0.07f, Color.White, CircleShape)
    }
    Box(modifier.size(size).then(ground), contentAlignment = Alignment.Center) {
        DSIcon(glyph, size = size * 0.46f, weight = 0.14f, color = if (isLight) swatch.ink else swatch.onFill)
    }
}

/** Two flat sparkles, as on the app icon. */
@Composable
fun DSSparkles(size: Dp, modifier: Modifier = Modifier, color: Color = Color.White) {
    Box(modifier.size(size * 1.2f)) {
        DSSparkle(size, color = color)
        DSSparkle(size * 0.5f, Modifier.offset(size * 0.87f, size * 0.75f), color)
    }
}

@Composable
fun DSSparkle(size: Dp, modifier: Modifier = Modifier, color: Color = Color.White) {
    Canvas(modifier.size(size)) { drawPath(sparklePath(this.size), color) }
}
