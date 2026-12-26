package com.cleanme.core.ui.showcase

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.Picture
import com.cleanme.core.ui.media.PictureImage
import kotlin.math.abs

/** What the app will do with a photo, stamped on its corner. */
enum class PhotoMark(val glyph: DSGlyph, val swatch: Swatch) {
    Delete(DSGlyph.Trash, Swatch.Delete), Keep(DSGlyph.Check, Swatch.Keep), Compress(DSGlyph.Squeeze, Swatch.Grape), Still(DSGlyph.Live, Swatch.Gold)
}

/** One of the user's photos filling its frame. [marked] 0…1: the stamp lands. */
@Composable
fun PhotoTile(
    picture: Picture?,
    modifier: Modifier = Modifier,
    mark: PhotoMark? = null,
    marked: () -> Float = { 1f },
    /** “1.2 GB” in the corner; a video says there that it's a video. */
    caption: String? = null,
    isVideo: Boolean = false,
    radius: Dp = DS.Radius.m,
    markSize: Dp = 28.dp,
    isMarkLeading: Boolean = false,
    rim: Color = DS.Palette.surface,
) {
    val shape = DS.Shape.of(radius)
    Box(modifier) {
        Box(Modifier.fillMaxSize().background(rim, DS.Shape.of(radius + 2.5.dp)).padding(2.5.dp).clip(shape).background(DS.Palette.surfaceMuted)) {
            if (picture != null) PictureImage(picture, 320.dp, Modifier.fillMaxSize())
            if (caption != null) {
                Row(
                    Modifier.align(Alignment.BottomStart).padding(DS.Space.xs).background(DS.Palette.scrim, CircleShape).padding(horizontal = DS.Space.xs, vertical = 3.dp),
                    Arrangement.spacedBy(DS.Space.xxs), Alignment.CenterVertically,
                ) {
                    if (isVideo) DSIcon(DSGlyph.PlayFill, size = 10.dp, color = Color.White)
                    DSText(caption, DS.Type.rounded(13, digits = true), color = Color.White, maxLines = 1)
                }
            } else if (isVideo) {
                Box(Modifier.align(Alignment.Center).size(32.dp).background(DS.Palette.scrim, CircleShape), Alignment.Center) { DSIcon(DSGlyph.PlayFill, size = 13.dp, color = Color.White) }
            }
        }
        if (mark != null) {
            Box(
                Modifier.align(if (isMarkLeading) Alignment.TopStart else Alignment.TopEnd).offset(if (isMarkLeading) (-7).dp else 7.dp, (-7).dp).size(markSize).graphicsLayer {
                    val shown = marked()
                    scaleX = shown
                    scaleY = shown
                    alpha = shown.coerceIn(0f, 1f)
                }.background(mark.swatch.fill, CircleShape),
                Alignment.Center,
            ) { DSIcon(mark.glyph, size = markSize * 0.5f, weight = 0.13f, color = mark.swatch.onFill) }
        }
    }
}

data class FanCard(val picture: Picture?, val mark: PhotoMark? = null, val isVideo: Boolean = false)

/** Photos spread like a hand of cards, the first one in the middle and on top. */
@Composable
fun PhotoFan(
    cards: List<FanCard>,
    width: Dp,
    modifier: Modifier = Modifier,
    aspect: Float = 4 / 3f,
    /** How far a neighbor sticks out, as a share of the width. */
    spread: Float = 0.55f,
    tilt: Float = 8f,
    marked: (Int) -> Float = { 1f },
    markSize: Dp = 28.dp,
    /** 0…1: the photos marked to go fall off. */
    leaving: (Int) -> Float = { 0f },
    rim: Color = DS.Palette.surface,
) {
    Box(modifier, Alignment.Center) {
        cards.forEachIndexed { index, card ->
            // 0, −1, 1, −2, 2: out from the middle.
            val slot = ((index + 1) / 2) * if (index % 2 == 0) 1f else -1f
            PhotoTile(
                card.picture,
                Modifier.zIndex(-abs(slot)).size(width, width * aspect).graphicsLayer {
                    translationX = slot * width.toPx() * spread
                    translationY = abs(slot) * width.toPx() * 0.07f
                    rotationZ = slot * tilt
                    scaleX = 1 - 0.1f * abs(slot)
                    scaleY = scaleX
                }.sweptAway(index) { if (card.mark == PhotoMark.Keep) 0f else leaving(index) },
                card.mark, { marked(index) }, markSize = markSize, isMarkLeading = slot < 0, isVideo = card.isVideo, rim = rim,
            )
        }
    }
}

/** How a photo leaves the screen when it's cleaned: it tips, shrinks and drops. */
fun Modifier.sweptAway(index: Int, progress: () -> Float): Modifier = graphicsLayer {
    val gone = progress()
    scaleX = 1 - 0.65f * gone
    scaleY = scaleX
    rotationZ = gone * if (index % 2 == 0) 24f else -24f
    translationY = 170.dp.toPx() * gone
    alpha = 1 - gone
}
