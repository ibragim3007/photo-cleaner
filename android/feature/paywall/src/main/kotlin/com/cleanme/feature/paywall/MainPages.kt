package com.cleanme.feature.paywall

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseOutCubic
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSMiniRing
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSProgressRing
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.media.DeviceStorage
import com.cleanme.core.media.MediaAccess
import com.cleanme.core.model.PhotoAccess
import com.cleanme.core.model.Picture
import com.cleanme.core.resources.R
import com.cleanme.core.ui.media.rememberAccessRequest
import com.cleanme.core.ui.mode.glyph
import com.cleanme.core.ui.showcase.AccessSettingsGuide
import com.cleanme.core.ui.showcase.PhotoTile
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.drop

/** How much the library could give back, two plans side by side, one button. */
@Composable
internal fun MainPage(state: PaywallUiState, context: String?, actions: PaywallActions) {
    val insights = state.insights
    val storage = insights?.storage
    val offer = state.offer
    val plan = state.plan
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        // Level with the cross and clear of it.
        Box(Modifier.fillMaxWidth().padding(horizontal = 60.dp, vertical = DS.Space.m).heightIn(min = 32.dp).dsAppear(0), Alignment.Center) {
            if (context != null) {
                Row(
                    Modifier.background(DS.Palette.surfaceMuted, DS.Shape.l).padding(horizontal = DS.Space.s, vertical = DS.Space.xs), Arrangement.spacedBy(DS.Space.xs),
                    Alignment.CenterVertically,
                ) {
                    DSIcon(DSGlyph.Lock, size = 14.dp, weight = 0.13f, color = DS.Palette.textSecondary)
                    DSText(context, DS.Type.caption, color = DS.Palette.textSecondary)
                }
            } else if (state.hasFindings && storage != null) StorageChip(storage)
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen).padding(top = DS.Space.s, bottom = DS.Space.l), Arrangement.spacedBy(DS.Space.xl),
            Alignment.CenterHorizontally,
        ) {
            when {
                insights != null && state.hasFindings -> {
                    Column(Modifier.dsAppear(1), Arrangement.spacedBy(DS.Space.xxs), Alignment.CenterHorizontally) {
                        // Without a reason on top, the chip is up there instead.
                        if (context != null && storage != null) StorageChip(storage, Modifier.padding(bottom = DS.Space.xs))
                        DSText(stringResource(R.string.you_can_free_up), DS.Type.headline, color = DS.Palette.textSecondary)
                        CountingBytes(state.reclaimable, 68)
                        DSText(
                            pluralStringResource(R.plurals.thats_room_for_new_photos, insights.photosWorth, insights.photosWorth), DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center,
                        )
                    }
                    ClutterBreakdown(insights.categories, Modifier.dsAppear(3))
                    insights.visibleGain?.let { GainComparison(it, Modifier.dsAppear(5)) }
                }
                storage != null -> {
                    StorageHero(storage)
                    PlainBenefits(Modifier.dsAppear(3))
                }
                else -> {
                    Box(Modifier.size(104.dp).dsTile(Swatch.Gold), Alignment.Center) { DSIcon(DSGlyph.Gem, size = 56.dp, weight = 0.08f, color = Swatch.Gold.onFill) }
                    DSText(stringResource(R.string.clean_without_limits), DS.Type.display, align = TextAlign.Center)
                    PlainBenefits(Modifier.dsAppear(3))
                }
            }
        }
        Column(Modifier.navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.xs, bottom = DS.Space.xs), Arrangement.spacedBy(DS.Space.s)) {
            if (offer != null && plan != null) {
                Row(Modifier.height(IntrinsicSize.Min), Arrangement.spacedBy(DS.Space.s)) {
                    for (option in offer.paywallPlans) PlanTile(option, offer.saving(option), option.id == plan.id, Modifier.weight(1f).fillMaxHeight()) { actions.onSelect(option) }
                }
                NoteText(state.note)
                PurchaseButton(if (state.hasFindings) stringResource(R.string.free_up, dsFormat.bytes(state.reclaimable)) else stringResource(R.string.remove_limits), plan, state, actions)
                // Only for a free trial, which the plans and the button don't spell out.
                if (plan.intro != null) PlanTerms(plan)
            } else {
                Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s)) { repeat(2) { Box(Modifier.weight(1f).height(132.dp).background(DS.Palette.surfaceMuted, DS.Shape.l)) } }
                OfferPlaceholder(state, actions)
            }
            LegalLinks(actions, enabled = !state.isWorking)
        }
    }
}

/** “Only 12 GB left”, or how much is used: always a little alarming here. */
@Composable
private fun StorageChip(storage: DeviceStorage, modifier: Modifier = Modifier) {
    val format = dsFormat
    val share = storage.used.toFloat() / storage.total.coerceAtLeast(1)
    val text = if (storage.isLow) stringResource(R.string.left_2, format.bytes(storage.free)) else stringResource(R.string.used, format.bytes(storage.used), "${(share * 100).roundToInt()}%")
    Row(
        modifier.background(Swatch.Delete.soft, CircleShape).border(1.dp, Swatch.Delete.ink, CircleShape).padding(horizontal = DS.Space.s, vertical = DS.Space.xs),
        Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically,
    ) {
        DSMiniRing(share.coerceAtMost(0.995f), Modifier.size(16.dp), Swatch.Delete, 3.dp)
        DSText(text, DS.Type.caption.copy(fontFeatureSettings = "tnum"), color = DS.Palette.textPrimary, maxLines = 1)
    }
}

/** What the clutter is made of: one stacked bar, then a row per kind with its share. */
@Composable
private fun ClutterBreakdown(categories: List<ClutterCategory>, modifier: Modifier) {
    val total = categories.sumOf { it.bytes }.coerceAtLeast(1)
    val grown = remember { Animatable(0f) }
    LaunchedEffect(Unit) { grown.animateTo(1f, tween(900, 350, EaseOutCubic)) }
    Column(modifier.fillMaxWidth().dsSurface().padding(DS.Space.m), Arrangement.spacedBy(DS.Space.m)) {
        val colors = categories.map { it.kind.swatch.fill }
        Box(Modifier.fillMaxWidth().height(14.dp).clip(CircleShape).background(DS.Palette.surfaceMuted).drawBehind {
            var x = 0f
            clipRect(right = size.width * grown.value) {
                categories.forEachIndexed { index, category ->
                    val width = size.width * category.bytes / total
                    drawRect(colors[index], Offset(x, 0f), Size(width + 1, size.height))
                    x += width
                }
            }
        })
        for (category in categories) CategoryRow(category, category.title, category.detail, category.bytes, null)
    }
}

/** A kind of clutter with its figure; the user's own find in place of the icon when there's one. */
@Composable
internal fun CategoryRow(category: ClutterCategory, title: String, detail: String, bytes: Long, sample: Picture?) {
    val swatch = category.kind.swatch
    Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
        if (sample == null) DSGlyphBadge(category.kind.glyph, swatch = swatch, size = 40.dp) else {
            Box {
                PhotoTile(sample, Modifier.size(44.dp), radius = DS.Radius.s)
                Box(
                    Modifier.align(Alignment.BottomEnd).offset(6.dp, 5.dp).background(DS.Palette.surface, CircleShape).padding(2.dp).size(20.dp).background(swatch.fill, CircleShape), Alignment.Center,
                ) { DSIcon(category.kind.glyph, size = 11.dp, weight = 0.13f, color = swatch.onFill) }
            }
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            DSFittingText(title, DS.Type.headline, minScale = 0.75f)
            DSFittingText(detail, DS.Type.caption, color = DS.Palette.textSecondary, minScale = 0.75f)
        }
        DSText(dsFormat.bytes(bytes), DS.Type.headline.copy(fontFeatureSettings = "tnum"), maxLines = 1)
    }
}

/** Now against after the cleanup, to scale. */
@Composable
private fun GainComparison(gain: PaywallInsights.Gain, modifier: Modifier) {
    val format = dsFormat
    val grown = remember { Animatable(0f) }
    LaunchedEffect(Unit) { grown.animateTo(1f, tween(900, 700, EaseOutCubic)) }
    Column(modifier.fillMaxWidth().dsSurface().padding(DS.Space.m), Arrangement.spacedBy(DS.Space.s)) {
        DSText(stringResource(if (gain.isFreeSpace) R.string.free_on_phone else R.string.library_size), DS.Type.overline, color = DS.Palette.textSecondary)
        for (isAfter in listOf(false, true)) {
            val bytes = if (isAfter) gain.after else gain.before
            val fill = if (isAfter) Swatch.Keep.fill else Swatch.Delete.fill
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
                DSText(stringResource(if (isAfter) R.string.after else R.string.now_2), DS.Type.caption, Modifier.widthIn(min = 52.dp), DS.Palette.textSecondary, maxLines = 1)
                Box(Modifier.weight(1f).height(12.dp).drawBehind {
                    val width = maxOf(size.height, size.width * bytes / maxOf(1, gain.before, gain.after) * grown.value)
                    drawRoundRect(fill, size = Size(width, size.height), cornerRadius = CornerRadius(size.height / 2))
                })
                DSText(format.bytes(bytes), DS.Type.headline.copy(fontFeatureSettings = "tnum"), Modifier.widthIn(min = 70.dp), align = TextAlign.End, maxLines = 1)
            }
        }
    }
}

/** Nothing found yet: lead with how full the phone is. */
@Composable
private fun StorageHero(storage: DeviceStorage) {
    val share = storage.used.toFloat() / storage.total.coerceAtLeast(1)
    DSProgressRing(share, Modifier.size(176.dp).dsAppear(1), if (share > 0.7f) Swatch.Delete else Swatch.Ocean, 16.dp) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            DSText("${(share * 100).roundToInt()}%", DS.Type.rounded(44, FontWeight.ExtraBold, digits = true))
            DSText(stringResource(R.string.used_2), DS.Type.callout, color = DS.Palette.textSecondary)
        }
    }
    Column(Modifier.dsAppear(2), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
        DSText(stringResource(if (share > 0.7f) R.string.your_phone_is_almost_full else R.string.clean_without_limits), DS.Type.display, align = TextAlign.Center)
        DSText(
            stringResource(R.string.only_left_premium_finds_and_clears, dsFormat.bytes(storage.free)), DS.Type.callout, color = DS.Palette.textSecondary,
            align = TextAlign.Center,
        )
    }
}

@Composable
private fun PlainBenefits(modifier: Modifier) {
    Column(modifier.fillMaxWidth().dsSurface().padding(DS.Space.m), Arrangement.spacedBy(DS.Space.s)) {
        for ((glyph, text) in listOf(DSGlyph.Infinity to R.string.no_daily_limits, DSGlyph.Copies to R.string.all_duplicates_and_similar_photos, DSGlyph.Video to R.string.videos_and_photos_from_any_month)) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
                DSGlyphBadge(glyph, size = 32.dp)
                DSText(stringResource(text), DS.Type.headline)
            }
        }
    }
}

/**
 * Over Home on every launch after the first: a greeting, the user's best photos and what the cleanup
 * would give back, each find with its own picture. A shorter screen gets smaller photos, then fewer rows.
 */
@Composable
internal fun WelcomeBackPage(state: PaywallUiState, freeDaily: Int, footer: @Composable () -> Unit) {
    val insights = state.insights
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        BoxWithConstraints(Modifier.weight(1f)) {
            val isTight = maxHeight < 400.dp
            val photoWidth = when { maxHeight >= 500.dp -> 112.dp; maxHeight >= 460.dp -> 96.dp; maxHeight >= 400.dp -> 80.dp; else -> 60.dp }
            val rows = if (maxHeight >= 430.dp) 3 else 2
            Column(
                // Clear of the cross in the corner.
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).heightIn(min = maxHeight).padding(horizontal = DS.Space.screen)
                    .padding(top = if (isTight) DS.Space.m else DS.Space.xxl, bottom = DS.Space.s),
                Arrangement.spacedBy(if (isTight) DS.Space.s else DS.Space.l, Alignment.CenterVertically), Alignment.CenterHorizontally,
            ) {
                if (state.best?.isEmpty() != true) BestFan(state.best, photoWidth)
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
                    DSFittingText(stringResource(R.string.welcome_back), DS.Type.display, align = TextAlign.Center)
                    val amount = dsFormat.bytes(state.reclaimable)
                    val text = when {
                        insights == null -> stringResource(R.string.looking_through_your_library)
                        insights.hasFindings -> stringResource(R.string.you_can_free_up_2, amount)
                        else -> stringResource(R.string.clean_without_limits)
                    }
                    DSText(
                        buildAnnotatedString {
                            append(text)
                            val start = text.indexOf(amount)
                            if (insights != null && start >= 0) addStyle(SpanStyle(color = DS.Palette.accentInk), start, start + amount.length)
                        },
                        DS.Type.title, color = DS.Palette.textSecondary, align = TextAlign.Center,
                    )
                }
                if (insights != null && !insights.hasFindings) Benefits(insights, freeDaily) else Finds(insights, rows)
            }
        }
        footer()
    }
}

@Composable
private fun Finds(insights: PaywallInsights?, limit: Int) {
    Column(Modifier.fillMaxWidth().dsSurface().padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s)) {
        if (insights == null) {
            repeat(limit) { Box(Modifier.fillMaxWidth().height(44.dp).background(DS.Palette.surfaceMuted, DS.Shape.s)) }
            return@Column
        }
        val categories = insights.categories
        // What doesn't get a row of its own shares the last one, so they add up.
        val own = if (categories.size > limit) limit - 1 else categories.size
        for (category in categories.take(own)) CategoryRow(category, category.title, category.detail, category.bytes, insights.samples(category.kind).firstOrNull()?.picture)
        val rest = categories.drop(own)
        if (rest.isNotEmpty()) {
            CategoryRow(rest.first(), stringResource(R.string.and_more), rest.take(2).joinToString(", ") { it.title }, rest.sumOf { it.bytes }, insights.samples(rest.first().kind).firstOrNull()?.picture)
        }
    }
}

/** Instead of the plans while the app can't see the whole library. */
@Composable
internal fun AccessGate(mediaAccess: MediaAccess, links: AppLinks, access: PhotoAccess) {
    val haptics = LocalHaptics.current
    val ask = rememberAccessRequest(mediaAccess)
    // The system prompt only shows once; after that the way to full access is Settings.
    val opensSettings = access != PhotoAccess.NotDetermined
    val button = stringResource(if (opensSettings) R.string.open_settings else R.string.allow_access)
    Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen).padding(top = 60.dp, bottom = DS.Space.l), Arrangement.spacedBy(DS.Space.xl),
            Alignment.CenterHorizontally,
        ) {
            LockedGallery(access, Modifier.dsAppear(0))
            Column(Modifier.dsAppear(1), Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally) {
                DSText(stringResource(R.string.full_access_to_your_library_is), DS.Type.title, align = TextAlign.Center)
                DSText(
                    stringResource(
                        when (access) {
                            PhotoAccess.Limited -> R.string.premium_looks_for_duplicates_large_videos_and
                            PhotoAccess.Denied -> R.string.photo_access_is_off_so_premium
                            else -> R.string.premium_looks_for_duplicates_large_videos
                        },
                    ),
                    DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center,
                )
            }
            if (opensSettings) AccessSettingsGuide(button, Modifier.dsAppear(2))
        }
        Column(Modifier.padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.s).dsAppear(3), Arrangement.spacedBy(DS.Space.s), Alignment.CenterHorizontally) {
            DSPrimaryButton(button, { haptics.play(DSHaptics.Pattern.Tap); if (opensSettings) links.openAppSettings() else ask() })
            DSIconText(DSGlyph.Shield, stringResource(R.string.your_photos_never_leave_your_phone), DS.Type.caption, color = DS.Palette.textSecondary, gap = 6.dp)
        }
    }
}

/** A 3×3 gallery: the photos the app can see are open, the rest sit behind a lock. */
@Composable
private fun LockedGallery(access: PhotoAccess, modifier: Modifier) {
    val open = if (access == PhotoAccess.Limited) 3 else 0
    Box(modifier.padding(bottom = DS.Space.m).clearAndSetSemantics { }, Alignment.BottomCenter) {
        Column(Modifier.dsSurface(DS.Radius.xl).padding(DS.Space.s).padding(bottom = DS.Space.xs), Arrangement.spacedBy(6.dp)) {
            repeat(3) { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    repeat(3) { column ->
                        val isOpen = row * 3 + column < open
                        Box(Modifier.size(64.dp).background(if (isOpen) DS.Palette.accentSoft else DS.Palette.surfaceMuted, DS.Shape.m), Alignment.Center) {
                            DSIcon(if (isOpen) DSGlyph.Photo else DSGlyph.Lock, size = 20.dp, weight = 0.11f, color = if (isOpen) DS.Palette.accentInk else DS.Palette.textTertiary)
                        }
                    }
                }
            }
        }
        Row(
            Modifier.offset(y = DS.Space.m).background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape).padding(start = 6.dp, end = DS.Space.s, top = 6.dp, bottom = 6.dp),
            Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically,
        ) {
            Box(Modifier.size(24.dp).background(Swatch.Amber.fill, CircleShape), Alignment.Center) { DSIcon(DSGlyph.Lock, size = 13.dp, weight = 0.13f, color = Color.White) }
            DSText(
                stringResource(when (access) { PhotoAccess.Limited -> R.string.only_some_photos_are_shared; PhotoAccess.Denied -> R.string.access_is_off; else -> R.string.no_library_access_yet }), DS.Type.caption,
                weight = FontWeight.SemiBold,
            )
        }
    }
}
