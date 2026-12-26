package com.cleanme.feature.home

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.LocalDarkTheme
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.dsRowClick
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsShimmer
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.Picture
import com.cleanme.core.model.SwipeGift
import com.cleanme.core.resources.R
import com.cleanme.core.ui.gift.WigglingGiftBox
import com.cleanme.core.ui.media.PictureImage
import com.cleanme.core.ui.mode.ModeGround
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.mode.glyph
import com.cleanme.core.ui.mode.hint
import com.cleanme.core.ui.mode.swatch
import com.cleanme.core.ui.mode.title
import kotlin.math.abs

/**
 * Up to three photos held like a hand of cards, the first in front. One that is still loading is a
 * plain card, so nothing jumps when it arrives.
 */
@Composable
internal fun PhotoFan(
    pictures: List<Picture?>,
    card: DpSize,
    modifier: Modifier = Modifier,
    isVideo: Boolean = false,
    /** How far the side cards stick out, as a share of the width. */
    spread: Float = 0.5f,
    tilt: Float = 9f,
    /** The edge around each photo: the ground's color cuts the cards apart, white frames them. */
    rim: Color = DS.Palette.surfaceMuted,
    rimWidth: Dp = 3.dp,
) {
    Box(modifier, Alignment.TopCenter) {
        pictures.take(3).forEachIndexed { index, picture ->
            // Two cards lean apart; three have an upright one in the middle.
            val slot = if (pictures.size == 2) floatArrayOf(0.5f, -0.5f)[index] else floatArrayOf(0f, -1f, 1f)[index]
            Box(
                Modifier.zIndex(-index.toFloat()).offset(card.width * spread * slot, card.height * 0.08f * abs(slot)).graphicsLayer { rotationZ = slot * tilt }
                    .background(rim, DS.Shape.m).padding(rimWidth).size(card).clip(DS.Shape.of(DS.Radius.m - 2.dp)).background(DS.Palette.surfacePressed),
                Alignment.Center,
            ) {
                if (picture != null) PictureImage(picture, maxOf(card.width, card.height), Modifier.fillMaxSize())
                if (isVideo && index == 0 && picture != null) {
                    Box(Modifier.size(34.dp).background(DS.Palette.scrim, CircleShape), Alignment.Center) { DSIcon(DSGlyph.PlayFill, size = 14.dp, color = Color.White) }
                }
            }
        }
    }
}

@Composable
internal fun SwipeTiles(state: HomeUiState, onOpen: (AppMode) -> Unit) {
    val isMarked = state.highlight?.mode.let { it == AppMode.SwipePhotos || it == AppMode.SwipeVideos }
    Row(
        // Room above for the “Start here” tab on a tile's top edge.
        Modifier.dsAppear(2).padding(top = if (isMarked) DS.Space.xs else 0.dp).height(IntrinsicSize.Min), Arrangement.spacedBy(DS.Space.grid),
    ) {
        val quota = state.quota
        ModeTile(AppMode.SwipePhotos, state.photoDeck, state.highlight, Modifier.weight(1f), {
            when {
                state.isPremium -> TileText(stringResource(R.string.no_limit))
                state.gift != null -> TileText(" ")
                quota.remaining == 0 -> TileText(stringResource(R.string.more_tomorrow))
                else -> {
                    TileText(pluralStringResource(R.plurals.swipes, quota.remaining, quota.remaining))
                    if (quota.streak > 0) DSIconText(DSGlyph.FlameFill, "${quota.streak}", DS.Type.caption, color = LocalTileInk.current, iconSize = 13.dp, gap = 2.dp)
                }
            }
        }) { onOpen(AppMode.SwipePhotos) }
        ModeTile(AppMode.SwipeVideos, state.videoDeck, state.highlight, Modifier.weight(1f), {
            when (val figure = state.figures[AppMode.SwipeVideos]) {
                is ModeFigure.Found -> TileText("${figure.count} · ${dsFormat.bytes(figure.bytes)}")
                is ModeFigure.Clean -> TileText(figure.text)
                else -> if (state.hasAccess) Box(Modifier.padding(vertical = 3.dp).size(96.dp, 12.dp).background(DS.Palette.surfacePressed, CircleShape)) else TileText(" ")
            }
        }) { onOpen(AppMode.SwipeVideos) }
    }
}

private val LocalTileInk = compositionLocalOf { Color.Unspecified }

@Composable
private fun TileText(text: String) = DSFittingText(text, DS.Type.caption.copy(fontFeatureSettings = "tnum"), color = LocalTileInk.current, minScale = 0.8f)

/**
 * A swipe mode: its name, today's figure and the user's own shots rising from the bottom edge like a
 * deck ready to be sorted.
 */
@Composable
private fun ModeTile(
    mode: AppMode,
    /** `null` while the library is being read, empty when there are none. */
    pictures: List<Picture>?,
    highlight: Highlight?,
    modifier: Modifier,
    detail: @Composable RowScope.() -> Unit,
    onClick: () -> Unit,
) {
    val isHighlighted = highlight?.mode == mode
    val ground by animateColorAsState(if (isHighlighted) Swatch.Recommendation.fill else DS.Palette.surfaceMuted, label = "ground")
    val hint = stringResource(mode.hint)
    Box(modifier.fillMaxHeight().dsPressable(pressedScale = 0.96f, onClickLabel = hint, onClick = onClick)) {
        Column(
            Modifier.fillMaxSize().clip(DS.Shape.l).background(ground).dsShimmer(DS.Shape.l, isHighlighted).padding(top = DS.Space.l),
            Arrangement.spacedBy(DS.Space.m),
        ) {
            Column(Modifier.padding(horizontal = DS.Space.m), Arrangement.spacedBy(2.dp)) {
                DSFittingText(stringResource(mode.title), DS.Type.button, color = if (isHighlighted) Color.White else DS.Palette.textPrimary, minScale = 0.8f)
                CompositionLocalProvider(LocalTileInk provides if (isHighlighted) Color.White else DS.Palette.textSecondary) {
                    Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xxs), verticalAlignment = Alignment.CenterVertically) {
                        val bytes = highlight?.bytes ?: 0
                        if (isHighlighted && bytes > 0) TileText(stringResource(R.string.frees_up_to, dsFormat.bytes(bytes))) else detail()
                    }
                }
            }
            Spacer(Modifier.weight(1f))
            // The cards run past the tile's bottom edge, which cuts them off.
            Box(Modifier.fillMaxWidth().height(96.dp), Alignment.TopCenter) {
                if (pictures?.isEmpty() == true) {
                    ModeIllustration(mode, 88.dp, ground = if (isHighlighted) ModeGround.Accent else ModeGround.Muted)
                } else {
                    PhotoFan(
                        pictures ?: List(3) { null }, DpSize(84.dp, 112.dp), Modifier.wrapContentHeight(Alignment.Top, unbounded = true),
                        mode == AppMode.SwipeVideos, 0.4f, 10f, ground,
                    )
                }
            }
        }
        if (isHighlighted) {
            DSIconText(
                DSGlyph.Sparkle, stringResource(R.string.start_here), DS.Type.overline,
                Modifier.offset(DS.Space.s, (-15).dp).background(DS.Palette.background, CircleShape).padding(3.dp)
                    .background(Swatch.Recommendation.fill, CircleShape).padding(horizontal = 10.dp, vertical = 4.dp),
                Color.White, 11.dp, maxLines = 1,
            )
        }
    }
}

/**
 * A mode in Home's list: what it finds on the left, what it frees on the right. The figures line up
 * in one column, so the biggest win is easy to spot.
 */
@Composable
internal fun HomeModeRow(mode: AppMode, figure: ModeFigure?, isHighlighted: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().background(if (isHighlighted) DS.Palette.accentSoft else Color.Transparent).dsRowClick(onClick = onClick)
            .padding(horizontal = DS.Space.s, vertical = 10.dp),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        DSGlyphBadge(if (mode == AppMode.CompressVideos) DSGlyph.Frame else mode.glyph, swatch = mode.swatch)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            DSText(stringResource(mode.title), DS.Type.headline)
            val ink = if (isHighlighted) DS.Palette.accentInk else DS.Palette.textSecondary
            when {
                isHighlighted -> DSText(stringResource(R.string.start_here), DS.Type.caption, color = ink)
                figure is ModeFigure.Found -> DSText(figure.count, DS.Type.caption, color = ink)
                figure is ModeFigure.Clean -> DSText(figure.text, DS.Type.caption, color = ink)
                figure is ModeFigure.Searching -> Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalAlignment = Alignment.CenterVertically) {
                    SearchingDots(mode.swatch.ink)
                    DSText(stringResource(R.string.searching_2), DS.Type.caption, color = ink)
                }
                figure is ModeFigure.Loading -> Box(Modifier.padding(vertical = 2.dp).size(72.dp, 13.dp).background(DS.Palette.surfacePressed, CircleShape))
                else -> DSText(stringResource(mode.tagline), DS.Type.caption, color = ink)
            }
        }
        when (figure) {
            is ModeFigure.Found -> DSText(dsFormat.bytes(figure.bytes), DS.Type.headline.copy(fontFeatureSettings = "tnum"), maxLines = 1)
            is ModeFigure.Clean -> DSIcon(DSGlyph.Check, size = 15.dp, weight = 0.15f, color = Swatch.Keep.ink)
            is ModeFigure.Unchecked -> DSText(stringResource(R.string.check), DS.Type.headline, color = DS.Palette.accentInk, maxLines = 1)
            else -> Unit
        }
        DSIcon(DSGlyph.ChevronRight, size = 13.dp, weight = 0.15f, color = DS.Palette.textTertiary)
    }
}

/** What the mode is for, while it has no figures to show. */
private val AppMode.tagline: Int
    get() = when (this) {
        AppMode.SimilarPhotos -> R.string.duplicates_and_bursts
        AppMode.JunkPhotos -> R.string.blurry_and_dark_shots
        AppMode.LivePhotos -> R.string.same_shot_no_video
        AppMode.Tournament -> R.string.two_photos_pick_the_best
        else -> R.string.lighter_nothing_deleted
    }

/** Three dots lighting up in turn: a scan at work. */
@Composable
private fun SearchingDots(color: Color) {
    val step by rememberInfiniteTransition(label = "dots").animateFloat(0f, 3f, infiniteRepeatable(tween(900, easing = LinearEasing)), label = "dots")
    Row(horizontalArrangement = Arrangement.spacedBy(2.5.dp)) {
        repeat(3) { index -> Box(Modifier.size(4.5.dp).graphicsLayer { alpha = if (step.toInt() == index) 1f else 0.3f }.background(color, CircleShape)) }
    }
}

/**
 * The card on top of Home while today's gift waits: the one solid card on the screen, with a sweeping
 * shine and a gift box that bobs and now and then wiggles.
 */
@Composable
internal fun SwipeGiftCard(gift: SwipeGift, onClick: () -> Unit) {
    // Deep coral keeps the white lettering legible in the dark theme.
    val coral = Color(0xFFBF2350)
    val ink = Swatch.Sunset.onFill
    val isDark = LocalDarkTheme.current
    Row(
        Modifier.dsAppear(1).dsPressable(onClickLabel = stringResource(R.string.open_the_gift), onClick = onClick).fillMaxWidth().clip(DS.Shape.xl)
            .background(if (isDark) coral else Swatch.Sunset.fill).dsShimmer(DS.Shape.xl, !isDark, restMs = 2400).padding(DS.Space.l),
        Arrangement.spacedBy(DS.Space.m), Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(DS.Space.xs)) {
            val isStreak = gift.streakDay > 1
            DSIconText(
                if (isStreak) DSGlyph.FlameFill else DSGlyph.Gift, if (isStreak) stringResource(R.string.day_2, gift.streakDay) else stringResource(R.string.gift),
                DS.Type.overline, color = ink.copy(alpha = 0.85f), iconSize = 13.dp,
            )
            DSText(stringResource(if (gift.isWelcome) R.string.a_gift_for_you else R.string.todays_swipes), DS.Type.cardTitle, color = ink)
            DSText(
                stringResource(
                    if (gift.isWelcome) R.string.swipes_to_get_you_started else if (isStreak) R.string.your_streak_continues_so_you_get else R.string.come_back_every_day_to_get,
                ),
                DS.Type.callout, color = ink.copy(alpha = 0.85f),
            )
            DSIconText(
                DSGlyph.ArrowRight, stringResource(R.string.open), DS.Type.rounded(15, FontWeight.ExtraBold),
                Modifier.padding(top = DS.Space.xxs).background(Color.White, CircleShape).padding(horizontal = DS.Space.m, vertical = DS.Space.xs), coral, 14.dp, 6.dp,
                isTrailing = true,
            )
        }
        Box(Modifier.size(104.dp).background(Color.White, DS.Shape.l), Alignment.Center) { WigglingGiftBox(84.dp, bob = 3.dp) }
    }
}
