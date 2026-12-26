package com.cleanme.feature.paywall

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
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
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.media.MediaAccess
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PhotoAccess
import com.cleanme.core.model.Picture
import com.cleanme.core.resources.R
import com.cleanme.core.ui.media.rememberAccessRequest
import com.cleanme.core.ui.mode.glyph
import com.cleanme.core.ui.showcase.AccessSettingsGuide
import com.cleanme.core.ui.showcase.PhotoTile
import kotlinx.coroutines.flow.drop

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

/**
 * Over Home, on every launch after the first and from its Premium button: a greeting, the user's best photos and what the cleanup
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
                    DSText(stringResource(if (state.source == PaywallSource.Launch) R.string.welcome_back else R.string.cleanme_premium), DS.Type.headline, color = DS.Palette.textSecondary, align = TextAlign.Center)
                    val amount = dsFormat.bytes(state.reclaimable)
                    val text = when {
                        insights == null -> stringResource(R.string.looking_through_your_library)
                        insights.hasFindings -> stringResource(if (state.best?.isEmpty() == true) R.string.you_can_free_up_2 else R.string.free_up_for_more_moments_like, amount)
                        else -> stringResource(R.string.clean_without_limits)
                    }
                    DSText(
                        accented(text, amount), DS.Type.display, align = TextAlign.Center,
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
