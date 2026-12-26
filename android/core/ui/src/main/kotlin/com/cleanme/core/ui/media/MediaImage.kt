package com.cleanme.core.ui.media

import android.content.Context
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.crossfade
import coil3.size.Precision
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.media.uri
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.Picture
import com.cleanme.core.resources.DSFormat

/** A request for a library photo, or a video's first frame, decoded no larger than [side] pixels. */
fun mediaRequest(context: Context, item: MediaItem, side: Int, crossfade: Boolean = true): ImageRequest =
    ImageRequest.Builder(context)
        .data(item.uri)
        .memoryCacheKey("${item.id}-${item.modifiedAt}-$side")
        // A smaller copy already in memory stands in while this one loads.
        .placeholderMemoryCacheKey("${item.id}-${item.modifiedAt}-$THUMB")
        .size(side)
        .precision(Precision.INEXACT)
        .crossfade(if (crossfade) 180 else 0)
        .build()

private const val THUMB = 384

/** A photo or a video's frame from the library. [size]: roughly how large it's shown. */
@Composable
fun MediaImage(item: MediaItem, size: Dp, modifier: Modifier = Modifier, scale: ContentScale = ContentScale.Crop) {
    val context = LocalContext.current
    val pixels = with(LocalDensity.current) { size.roundToPx() }.let { if (it <= THUMB) THUMB else it }
    val request = remember(item.id, item.modifiedAt, pixels) { mediaRequest(context, item, pixels) }
    AsyncImage(request, null, modifier, contentScale = scale)
}

/** The user's picture, or a bundled one in demos. */
@Composable
fun PictureImage(picture: Picture, size: Dp, modifier: Modifier = Modifier, scale: ContentScale = ContentScale.Crop) {
    when (picture) {
        is Picture.Library -> MediaImage(picture.item, size, modifier, scale)
        is Picture.Bundled -> {
            val id = bundledPicture(picture.name)
            if (id != 0) Image(painterResource(id), null, modifier, contentScale = scale)
        }
    }
}

/** Demo pictures by name; they ship with the app module, so no feature depends on another's resources. */
@Composable
@DrawableRes
fun bundledPicture(name: String): Int {
    val context = LocalContext.current
    return remember(name) {
        @Suppress("DiscouragedApi")
        context.resources.getIdentifier(name, "drawable", context.packageName)
    }
}

/** A rounded square thumbnail with a hairline edge; a video shows its length. */
@Composable
fun MediaThumb(
    item: MediaItem,
    modifier: Modifier = Modifier,
    size: Dp = 120.dp,
    radius: Dp = DS.Radius.m,
    showsBadges: Boolean = true,
    overlay: @Composable BoxScope.() -> Unit = {},
) {
    val shape = DS.Shape.of(radius)
    Box(
        modifier.aspectRatio(1f).clip(shape).background(DS.Palette.surfaceMuted)
            .border(DS.Line.hairline, DS.Palette.hairline, shape),
    ) {
        MediaImage(item, size, Modifier.fillMaxSize())
        if (showsBadges && (item.isVideo || item.isFavorite)) MediaBadges(item, Modifier.align(Alignment.BottomCenter))
        overlay()
    }
}

/** A heart for favorites and the length of a video, on a flat band that reads over any photo. */
@Composable
fun MediaBadges(item: MediaItem, modifier: Modifier = Modifier) {
    Row(
        modifier.fillMaxWidth().background(Color.Black.copy(alpha = 0.45f)).padding(horizontal = 6.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (item.isFavorite) DSIcon(DSGlyph.HeartFill, size = 11.dp, color = Color.White) else Spacer(Modifier.size(1.dp))
        Spacer(Modifier.weight(1f))
        if (item.isVideo) DSText(DSFormat.duration(item.durationMs), DS.Type.rounded(11, digits = true), color = Color.White)
    }
}
