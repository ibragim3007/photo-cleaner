package com.cleanme.core.ui.deck

import android.os.Build
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.resources.R
import com.cleanme.core.ui.media.mediaRequest
import com.cleanme.core.ui.mode.glyph
import kotlin.math.max
import kotlin.math.min

/** One card of a deck: a library item with a short caption. */
@Immutable
data class SwipeCard(val item: MediaItem, val title: String? = null, val subtitle: String? = null) {
    val id: Long get() = item.id
}

/** What a dragged card shows of the decision being made. */
@Immutable
internal data class CardDecision(
    val direction: SwipeDirection,
    val look: SwipeActionStyle,
    /** Small line under the stamp, e.g. how much space it frees. */
    val detail: String?,
)

/**
 * A photo card: the photo over its own blurred bleed, a caption, and the flat tint and stamp of the
 * decision. [progress] is read while drawing, so dragging doesn't recompose the card.
 */
@Composable
internal fun SwipeCardView(
    card: SwipeCard,
    isMinimal: Boolean,
    decision: CardDecision?,
    progress: () -> Float,
    modifier: Modifier = Modifier,
    isArmed: Boolean = false,
    /** Darkens cards lower in the pile. */
    dimming: () -> Float = { 0f },
    /** A pinch wants to see detail: load more pixels. */
    isZoomed: Boolean = false,
    media: @Composable BoxScope.() -> Unit = {},
) {
    val shape = DS.Shape.xl
    val scrim = DS.Palette.scrim
    Box(
        modifier.fillMaxSize().clip(shape).background(DS.Palette.surfaceMuted)
            .drawWithContent {
                drawContent()
                val amount = dimming().coerceIn(0f, 1f)
                if (amount > 0.001f) drawRect(scrim, alpha = amount)
            },
    ) {
        CardPhoto(card.item, isZoomed)
        media()
        Box(Modifier.align(Alignment.BottomCenter).graphicsLayer { alpha = 1 - progress() }) { Caption(card, isMinimal) }
        if (decision != null) {
            val fill = decision.look.swatch.fill
            Box(Modifier.fillMaxSize().graphicsLayer { alpha = progress() }) {
                Box(Modifier.fillMaxSize().background(fill.copy(alpha = 0.32f)).border(3.dp, fill, shape))
                Stamp(decision, isArmed, Modifier.align(Alignment.Center).graphicsLayer {
                    val p = progress()
                    val scale = 0.55f + 0.45f * p
                    scaleX = scale
                    scaleY = scale
                    rotationZ = decision.direction.dx * -14f * (1 - p)
                })
            }
        }
        Box(Modifier.fillMaxSize().border(0.5.dp, DS.Palette.hairline, shape))
    }
}

@Composable
private fun CardPhoto(item: MediaItem, isZoomed: Boolean) {
    val context = LocalContext.current
    val screen = LocalWindowInfo.current.containerSize
    val side = max(screen.width, screen.height).coerceIn(800, 2400)
    var isLoaded by remember(item.id) { mutableStateOf(false) }
    var isFailed by remember(item.id) { mutableStateOf(false) }
    if (!isLoaded && !isFailed) Box(Modifier.fillMaxSize(), Alignment.Center) { DSSpinner(color = DS.Palette.textSecondary) }
    if (isFailed) Box(Modifier.fillMaxSize(), Alignment.Center) { DSIcon(DSGlyph.Photo, size = 40.dp, color = DS.Palette.textTertiary) }
    // The bleed: a tiny copy stretched over the card. Upscaling alone already softens it.
    val bleed = remember(item.id) { mediaRequest(context, item, 48) }
    AsyncImage(
        bleed, null,
        Modifier.fillMaxSize().graphicsLayer { scaleX = 1.15f; scaleY = 1.15f; alpha = if (isLoaded) 0.9f else 0f }
            .then(if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Modifier.blur(24.dp) else Modifier),
        contentScale = ContentScale.Crop,
    )
    val request = remember(item.id, item.modifiedAt, isZoomed) { mediaRequest(context, item, if (isZoomed) min(side * 2, 4096) else side) }
    AsyncImage(
        request, null, Modifier.fillMaxSize().featherEdges(item.aspectRatio),
        onSuccess = { isLoaded = true }, onError = { isFailed = true },
        contentScale = ContentScale.Fit,
    )
}

/** Melts the edges where the photo ends inside the card into its bleed. */
private fun Modifier.featherEdges(aspect: Float): Modifier =
    graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
        drawContent()
        val card = size.width / size.height
        val feather = 18.dp.toPx()
        val clear = listOf(Color.Transparent, Color.Black, Color.Black, Color.Transparent)
        if (aspect > card * 1.01f) {
            val h = size.width / aspect
            val top = (size.height - h) / 2
            val f = (feather / size.height)
            drawRect(
                Brush.verticalGradient(
                    top / size.height to clear[0], top / size.height + f to clear[1],
                    1 - top / size.height - f to clear[2], 1 - top / size.height to clear[3],
                ),
                blendMode = BlendMode.DstIn,
            )
        } else if (aspect < card * 0.99f) {
            val w = size.height * aspect
            val left = (size.width - w) / 2
            val f = feather / size.width
            drawRect(
                Brush.horizontalGradient(
                    left / size.width to clear[0], left / size.width + f to clear[1],
                    1 - left / size.width - f to clear[2], 1 - left / size.width to clear[3],
                ),
                blendMode = BlendMode.DstIn,
            )
        }
    }

/** One quiet line for photos; other decks keep a two-line plate. */
@Composable
private fun Caption(card: SwipeCard, isMinimal: Boolean) {
    if (card.title == null && card.subtitle == null && !card.item.isFavorite) return
    if (isMinimal) {
        Row(
            Modifier.fillMaxWidth()
                .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.68f))))
                .padding(start = DS.Space.l, end = DS.Space.l, top = DS.Space.xxxl, bottom = DS.Space.m),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            DSText(
                listOfNotNull(card.title, card.subtitle).joinToString(" · "), DS.Type.rounded(14, FontWeight.Medium),
                Modifier.weight(1f), Color.White, maxLines = 1,
            )
            if (card.item.isFavorite) DSIcon(DSGlyph.HeartFill, size = 15.dp, color = Color.White)
        }
    } else {
        Row(Modifier.fillMaxWidth().padding(DS.Space.m), verticalAlignment = Alignment.Bottom) {
            if (card.title != null || card.subtitle != null) {
                Column(Modifier.clip(DS.Shape.m).background(Color.Black.copy(alpha = 0.45f)).padding(DS.Space.s, DS.Space.xs)) {
                    card.title?.let { DSText(it, DS.Type.headline, color = Color.White, maxLines = 1) }
                    card.subtitle?.let { DSText(it, DS.Type.caption, color = Color.White, maxLines = 1) }
                }
            }
            Spacer(Modifier.weight(1f))
            if (card.item.isFavorite) {
                Box(Modifier.size(34.dp).background(Color.Black.copy(alpha = 0.45f), CircleShape), Alignment.Center) {
                    DSIcon(DSGlyph.HeartFill, size = 16.dp, color = Color.White)
                }
            }
        }
    }
}

@Composable
private fun Stamp(decision: CardDecision, isArmed: Boolean, modifier: Modifier) {
    val click by androidx.compose.animation.core.animateFloatAsState(if (isArmed) 1.1f else 1f, DS.Motion.springOf(0.28f, 0.5f), label = "armed")
    val swatch = decision.look.swatch
    val label = stringResource(decision.look.label)
    Column(
        modifier.graphicsLayer { scaleX = click; scaleY = click },
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterHorizontally,
    ) {
        SwipeActionBadge(decision.look, 88.dp)
        Column(
            Modifier.background(swatch.fill, DS.Shape.l).padding(horizontal = DS.Space.l, vertical = DS.Space.xs),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            DSText(label, DS.Type.title, color = swatch.onFill, maxLines = 1)
            if (decision.detail != null && decision.detail != label) DSText(decision.detail, DS.Type.headline, color = swatch.onFill, maxLines = 1)
        }
    }
}

/**
 * Flat round badge for a swipe action. [fill] 1 is a solid circle with a white icon, 0 a neutral
 * one with the icon in the swatch's ink; in between they cross-fade.
 */
@Composable
fun SwipeActionBadge(look: SwipeActionStyle, size: Dp, modifier: Modifier = Modifier, fill: () -> Float = { 1f }) {
    Box(modifier.size(size).background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape), Alignment.Center) {
        DSIcon(look.glyph, size = size * 0.42f, weight = 0.14f, color = look.swatch.ink)
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = fill().coerceIn(0f, 1f) }.background(look.swatch.fill, CircleShape), Alignment.Center) {
            DSIcon(look.glyph, size = size * 0.42f, weight = 0.14f, color = look.swatch.onFill)
        }
    }
}

/** The capsule in the card's corner that says exactly what it does: “Hide”. */
@Composable
internal fun HideChip(isBusy: Boolean, modifier: Modifier = Modifier) {
    Row(
        modifier.clip(CircleShape).background(Color.Black.copy(alpha = 0.45f)).padding(horizontal = 12.dp, vertical = 10.dp),
        Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
    ) {
        if (isBusy) DSSpinner(size = 16.dp, color = Color.White) else DSIcon(DSGlyph.Lock, size = 16.dp, weight = 0.13f, color = Color.White)
        DSText(stringResource(if (isBusy) R.string.hiding else R.string.hide), DS.Type.rounded(15, FontWeight.SemiBold), color = Color.White)
    }
}

/** Fades a corner control away the moment the card moves. */
@Composable
internal fun CornerControl(isVisible: Boolean, modifier: Modifier, content: @Composable () -> Unit) {
    AnimatedVisibility(isVisible, modifier.padding(DS.Space.s), fadeIn(), fadeOut()) { content() }
}
