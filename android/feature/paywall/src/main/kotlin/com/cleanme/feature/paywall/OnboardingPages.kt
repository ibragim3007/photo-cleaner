package com.cleanme.feature.paywall

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.EaseIn
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.Picture
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.ui.showcase.FanCard
import com.cleanme.core.ui.showcase.PhotoFan
import com.cleanme.core.ui.showcase.PhotoMark
import com.cleanme.core.ui.showcase.PhotoTile
import com.cleanme.core.ui.showcase.sweptAway
import kotlin.math.abs
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

/** The heading of a page in onboarding: the same spot and style on every step. */
@Composable
internal fun PageHeading(title: AnnotatedString, subtitle: String?, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().padding(horizontal = DS.Space.l).padding(top = DS.Space.l), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
        DSText(title, DS.Type.display, align = TextAlign.Center)
        if (subtitle != null) DSText(subtitle, DS.Type.body, color = DS.Palette.textSecondary, align = TextAlign.Center)
    }
}

/** [text] with [part] in the brand's ink. */
@Composable
private fun highlighted(text: String, part: String): AnnotatedString = buildAnnotatedString {
    append(text)
    val start = text.indexOf(part)
    if (start >= 0) addStyle(SpanStyle(color = DS.Palette.accentInk), start, start + part.length)
}

/**
 * “You can get back 14 GB” over the photos and videos it's made of, already marked. “Continue” sweeps
 * them away.
 */
@Composable
internal fun FoundPage(insights: PaywallInsights, onContinue: () -> Unit) {
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val reduceMotion = LocalReduceMotion.current
    val amount = dsFormat.bytes(insights.reclaimable)
    /** The marks land one by one, and everything marked falls off. */
    val marks = remember { List(6) { Animatable(if (reduceMotion) 1f else 0f) } }
    val sweep = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        if (reduceMotion) return@LaunchedEffect
        delay(800)
        haptics.play(List(6) { DSHaptics.Beat(it * 130, 0.45f) })
        marks.forEachIndexed { index, mark -> launch { delay(index * 130L); mark.animateTo(1f, DS.Motion.springOf(0.4f, 0.55f)) } }
    }
    val leaving = { index: Int -> ((sweep.value * 1.3f) - index * 0.06f).coerceIn(0f, 1f) }
    // The kinds that have pictures to show, the most telling first; three at most.
    val shown = remember(insights) {
        listOf(ClutterCategory.Kind.Videos, ClutterCategory.Kind.Similar, ClutterCategory.Kind.Screenshots, ClutterCategory.Kind.Motion, ClutterCategory.Kind.Compress).mapNotNull { kind ->
            val category = insights.categories.firstOrNull { it.kind == kind } ?: return@mapNotNull null
            // One frame isn't a series.
            category.takeIf { insights.samples(kind).size >= if (kind == ClutterCategory.Kind.Similar) 2 else 1 }
        }.take(3)
    }
    val rest = insights.categories - shown.toSet()
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        PageHeading(highlighted(stringResource(R.string.you_can_get_back, amount), amount), stringResource(R.string.found_in_your_library_what_goes), Modifier.dsAppear(0))
        Column(Modifier.weight(1f).padding(horizontal = DS.Space.screen, vertical = DS.Space.l), Arrangement.spacedBy(DS.Space.grid, Alignment.CenterVertically)) {
            shown.firstOrNull()?.let { FoundCard(it, insights, isWide = true, marks, leaving, Modifier.weight(1f, fill = false).heightIn(max = 300.dp).fillMaxWidth().dsAppear(1)) }
            if (shown.size > 1) {
                Row(Modifier.weight(0.9f, fill = false).heightIn(max = 260.dp).dsAppear(2), Arrangement.spacedBy(DS.Space.grid)) {
                    for (category in shown.drop(1)) FoundCard(category, insights, isWide = shown.size == 2, marks, leaving, Modifier.weight(1f).fillMaxHeight())
                }
            }
            if (rest.isNotEmpty()) RestLine(rest, Modifier.dsAppear(3))
        }
        Box(Modifier.navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.s).dsAppear(5)) {
            DSPrimaryButton(stringResource(R.string.text_continue), {
                if (sweep.isRunning || sweep.value > 0) return@DSPrimaryButton
                haptics.play(DSHaptics.Pattern.Delete)
                scope.launch {
                    sweep.animateTo(1f, tween(if (reduceMotion) 100 else 460, easing = EaseIn))
                    onContinue()
                }
            })
        }
    }
}

@Composable
private fun FoundCard(category: ClutterCategory, insights: PaywallInsights, isWide: Boolean, marks: List<Animatable<Float, *>>, leaving: (Int) -> Float, modifier: Modifier) {
    val format = dsFormat
    val samples = insights.samples(category.kind)
    val isFilm = category.kind == ClutterCategory.Kind.Videos || category.kind == ClutterCategory.Kind.Compress
    Column(modifier.dsSurface().padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s)) {
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) {
            if (isFilm) {
                // The heaviest video big, the next ones beside it.
                val mark = if (category.kind == ClutterCategory.Kind.Compress) PhotoMark.Compress else PhotoMark.Delete
                val films = samples.take(if (isWide) 3 else 1)
                val tile: @Composable (Int, Modifier) -> Unit = { index, place ->
                    PhotoTile(films[index].picture, place.sweptAway(index) { leaving(index) }, mark, { marks[index].value }, films[index].bytes.takeIf { it > 0 }?.let(format::bytes), isVideo = true)
                }
                Row(Modifier.fillMaxSize(), Arrangement.spacedBy(DS.Space.xs)) {
                    tile(0, Modifier.weight(1f).fillMaxHeight())
                    if (films.size > 1) {
                        Column(Modifier.fillMaxWidth(0.36f).fillMaxHeight(), Arrangement.spacedBy(DS.Space.xs)) {
                            for (index in 1..films.lastIndex) tile(index, Modifier.weight(1f).fillMaxWidth())
                        }
                    }
                }
            } else {
                val aspect = if (category.kind == ClutterCategory.Kind.Screenshots) 1.6f else 4 / 3f
                // As tall as the card allows, with room for the tilt and the marks.
                val width = minOf((maxHeight - 20.dp) / aspect, maxWidth * 0.5f).coerceAtLeast(20.dp)
                val start = if (category.kind == ClutterCategory.Kind.Similar) 2 else 3
                PhotoFan(
                    samples.take(3).mapIndexed { index, sample ->
                        FanCard(
                            sample.picture,
                            when (category.kind) {
                                // The best frame of the series stays.
                                ClutterCategory.Kind.Similar -> if (index == 0) PhotoMark.Keep else PhotoMark.Delete
                                ClutterCategory.Kind.Motion -> PhotoMark.Still
                                else -> PhotoMark.Delete
                            },
                        )
                    },
                    width, aspect = aspect, spread = 0.46f, marked = { marks[(start + it).coerceAtMost(5)].value }, markSize = 24.dp, leaving = leaving,
                )
            }
        }
        val detail: @Composable (Modifier) -> Unit = { DSFittingText(category.detail, if (isWide) DS.Type.headline else DS.Type.caption, it, if (isWide) DS.Palette.textPrimary else DS.Palette.textSecondary, minScale = 0.7f) }
        val size: @Composable () -> Unit = { DSText(format.bytes(category.bytes), DS.Type.cardTitle.copy(fontFeatureSettings = "tnum"), maxLines = 1) }
        // Side by side the two lines stack; a wide card says it in one.
        if (isWide) Row(Modifier.padding(horizontal = DS.Space.xxs), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically) { detail(Modifier.weight(1f)); size() }
        else Column(Modifier.padding(horizontal = DS.Space.xxs)) { detail(Modifier); size() }
    }
}

/** What has no card of its own, so the cards add up to the number on top. */
@Composable
private fun RestLine(rest: List<ClutterCategory>, modifier: Modifier) {
    Row(modifier.fillMaxWidth().dsSurface().padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
        Row(horizontalArrangement = Arrangement.spacedBy((-6).dp)) {
            for (category in rest.take(3)) {
                Box(Modifier.background(DS.Palette.surface, CircleShape).padding(2.dp).size(26.dp).background(category.kind.swatch.fill, CircleShape), Alignment.Center) {
                    DSIcon(category.kind.glyph, size = 14.dp, weight = 0.12f, color = category.kind.swatch.onFill)
                }
            }
        }
        DSFittingText(rest.joinToString(", ") { it.title }, DS.Type.callout, Modifier.weight(1f), DS.Palette.textSecondary, minScale = 0.7f)
        DSText("+ ${dsFormat.bytes(rest.sumOf { it.bytes })}", DS.Type.headline.copy(fontFeatureSettings = "tnum"), maxLines = 1)
    }
}

/** What the cleanup leaves: free space against now, or a library that much lighter. */
@Composable
internal fun ResultPage(insights: PaywallInsights, onContinue: () -> Unit) {
    val format = dsFormat
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val gain = insights.gain
    val grown = remember { Animatable(if (reduceMotion) 1f else 0f) }
    LaunchedEffect(Unit) {
        if (!reduceMotion) haptics.play(listOf(DSHaptics.Beat(500, 0.35f, 500), DSHaptics.Beat(1150, 0.9f)))
        grown.animateTo(1f, tween(1000, 500, CubicBezierEasing(0.2f, 0.8f, 0.2f, 1f)))
    }
    val before = format.bytes(gain.before)
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen, vertical = DS.Space.l), Arrangement.spacedBy(DS.Space.xl, Alignment.CenterVertically),
            Alignment.CenterHorizontally,
        ) {
            Column(Modifier.dsAppear(0), Arrangement.spacedBy(DS.Space.xxs), Alignment.CenterHorizontally) {
                DSText(stringResource(if (gain.isFreeSpace) R.string.your_phone_will_have else R.string.your_library_will_take_up), DS.Type.title, align = TextAlign.Center)
                CountingBytes(gain.after, 72, gain.before, 500)
                DSText(
                    if (gain.isFreeSpace) stringResource(R.string.free_instead_of_now, before) else stringResource(R.string.instead_of_now, before), DS.Type.body, color = DS.Palette.textSecondary,
                    align = TextAlign.Center,
                )
            }
            BeforeAfterBars(gain, Modifier.padding(vertical = DS.Space.s).dsAppear(1)) { grown.value }
            Column(Modifier.dsAppear(3), Arrangement.spacedBy(DS.Space.s), Alignment.CenterHorizontally) {
                DSText(stringResource(R.string.thats_enough_room_for), DS.Type.callout, color = DS.Palette.textSecondary)
                Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.grid)) {
                    val photos = insights.photosWorth
                    Equivalent(DSGlyph.Photo, Swatch.Ocean, format.number(photos), DSFormat.unitWord(pluralStringResource(R.plurals.onboarding_newphotosword, photos, photos)), Modifier.weight(1f))
                    // A camera writes about 60 MB a minute at Full HD, 30 fps.
                    val minutes = (insights.reclaimable / 60_000_000).toInt().coerceAtLeast(1)
                    Equivalent(
                        DSGlyph.Video, Swatch.Sunset, if (minutes >= 60) stringResource(R.string.h, minutes / 60) else stringResource(R.string.min, minutes), stringResource(R.string.of_full_hd_video), Modifier.weight(1f),
                    )
                }
            }
        }
        Box(Modifier.navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.s).dsAppear(4)) { DSPrimaryButton(stringResource(R.string.text_continue), onContinue) }
    }
}

@Composable
private fun Equivalent(glyph: DSGlyph, swatch: Swatch, value: String, label: String, modifier: Modifier) {
    Row(modifier.dsSurface().padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
        DSGlyphBadge(glyph, swatch = swatch, size = 36.dp)
        Column {
            DSFittingText("≈ $value", DS.Type.headline.copy(fontFeatureSettings = "tnum"), minScale = 0.7f)
            DSFittingText(label, DS.Type.caption, color = DS.Palette.textSecondary, minScale = 0.7f)
        }
    }
}

/**
 * Two bars to scale: now, and after the cleanup. What changes stands out on the second: a blue
 * stretch when space is added, a dashed outline when the library sheds it.
 */
@Composable
private fun BeforeAfterBars(gain: PaywallInsights.Gain, modifier: Modifier, grown: () -> Float) {
    val format = dsFormat
    val gains = gain.after > gain.before
    val change = abs(gain.after - gain.before)
    val gray = DS.Palette.surfacePressed
    val accent = DS.Palette.accent
    val outline = DS.Palette.textTertiary
    Column(modifier, Arrangement.spacedBy(DS.Space.l)) {
        for (isAfter in listOf(false, true)) {
            Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                    DSText(stringResource(if (isAfter) R.string.after_cleanup else if (gain.isFreeSpace) R.string.free_now else R.string.library_now), DS.Type.headline, maxLines = 1)
                    DSText(
                        format.bytes(if (isAfter) gain.after else gain.before), DS.Type.title.copy(fontFeatureSettings = "tnum"), color = if (isAfter) DS.Palette.accentInk else DS.Palette.textPrimary, maxLines = 1,
                    )
                }
                BoxWithConstraints(Modifier.fillMaxWidth().height(48.dp)) {
                    // Room for the label inside the changed part, however small it is.
                    val changed = maxOf(104.dp, maxWidth * (change.toDouble() / maxOf(1, gain.before, gain.after)).toFloat())
                    val shared = maxOf(48.dp, maxWidth - changed)
                    Box(Modifier.fillMaxSize().drawBehind {
                        val radius = CornerRadius(size.height / 2)
                        val sharedPx = shared.toPx()
                        when {
                            !isAfter -> drawRoundRect(gray, size = Size(if (gains) sharedPx else size.width, size.height), cornerRadius = radius)
                            gains -> {
                                drawRoundRect(accent, size = Size(sharedPx + (size.width - sharedPx) * grown(), size.height), cornerRadius = radius)
                                clipRect(right = sharedPx) { drawRoundRect(gray, size = Size(sharedPx + size.height, size.height), cornerRadius = radius) }
                            }
                            else -> {
                                drawRoundRect(outline, cornerRadius = radius, style = Stroke(1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))
                                drawRoundRect(accent, size = Size(size.width - (size.width - sharedPx) * grown(), size.height), cornerRadius = radius)
                            }
                        }
                    })
                    if (isAfter) {
                        Box(Modifier.offset(x = shared).width(maxWidth - shared).fillMaxHeight().graphicsLayer { alpha = ((grown() - 0.6f) / 0.4f).coerceIn(0f, 1f) }, Alignment.Center) {
                            DSFittingText("${if (gains) "+" else "−"}${format.bytes(change)}", DS.Type.cardTitle.copy(fontFeatureSettings = "tnum"), color = if (gains) Color.White else DS.Palette.textSecondary)
                        }
                    }
                }
            }
        }
    }
}

/** The photos worth making room for, what Premium does with this library, and the plan. */
@Composable
internal fun PlansPage(state: PaywallUiState, insights: PaywallInsights, freeDaily: Int, footer: @Composable () -> Unit) {
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Column(
            // Clear of the cross in the corner.
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen).padding(top = DS.Space.xxxl, bottom = DS.Space.l),
            Arrangement.spacedBy(DS.Space.l, Alignment.CenterVertically), Alignment.CenterHorizontally,
        ) {
            val best = state.best
            // Their place is held while they're being picked. Nothing here is marked to go.
            if (best == null || best.isNotEmpty()) BestFan(best, 100.dp, Modifier.dsAppear(0))
            DSText(
                stringResource(if (insights.hasFindings && best?.isEmpty() != true) R.string.room_for_more_moments_like_these else R.string.clean_without_limits), DS.Type.display, Modifier.dsAppear(1),
                align = TextAlign.Center,
            )
            Benefits(insights, freeDaily, Modifier.dsAppear(2))
        }
        Box(Modifier.dsAppear(3)) { footer() }
    }
}

/** The best photos, or blank ones until they're known. An odd number, so the fan is even. */
@Composable
internal fun BestFan(best: List<Picture>?, width: Dp, modifier: Modifier = Modifier) {
    val shown = best?.take(5)
    val cards = shown?.take(if (shown.size % 2 == 0) (shown.size - 1).coerceAtLeast(0) else shown.size)?.map { FanCard(it) } ?: List(5) { FanCard(null) }
    PhotoFan(cards, width, modifier.fillMaxWidth().height(width * 4 / 3 + DS.Space.m), spread = 0.58f, tilt = 7f, rim = DS.Palette.background)
}

/** What Premium does with this very library, in three lines. */
@Composable
internal fun Benefits(insights: PaywallInsights, freeDaily: Int, modifier: Modifier = Modifier) {
    val lines = listOf(
        // One or two are no reason to pay.
        if (insights.extras >= 10) pluralStringResource(R.plurals.delete_extra_photos_and_videos, insights.extras, insights.extras) else stringResource(R.string.all_duplicates_and_similar_photos),
        if (insights.compressibleVideos > 1) pluralStringResource(R.plurals.compress_videos_to_half_the_size, insights.compressibleVideos, insights.compressibleVideos)
        else stringResource(R.string.compress_photos_and_videos_without_limits),
        // A handful fits the free daily portion anyway.
        if (insights.photoCount > freeDaily) pluralStringResource(R.plurals.sort_photos_without_limits, insights.photoCount, insights.photoCount) else stringResource(R.string.no_daily_limits),
    )
    Column(modifier, Arrangement.spacedBy(DS.Space.s)) {
        for (line in lines) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                DSIcon(DSGlyph.Check, Modifier.padding(top = 4.dp), 15.dp, 0.16f, DS.Palette.accentInk)
                DSText(line, DS.Type.body, weight = FontWeight.Medium)
            }
        }
    }
}
