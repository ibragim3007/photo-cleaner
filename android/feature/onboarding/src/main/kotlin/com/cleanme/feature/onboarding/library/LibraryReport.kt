package com.cleanme.feature.onboarding.library

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.cleanme.core.data.library.LibraryBreakdown
import com.cleanme.core.data.library.LibraryEstimate
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSDonut
import com.cleanme.core.designsystem.component.DSDot
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSSlice
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.model.AppLimits
import com.cleanme.core.resources.R
import com.cleanme.feature.onboarding.OnboardingViewModel
import com.cleanme.feature.onboarding.PageFooter
import com.cleanme.feature.onboarding.PageTitle

private val LibraryBreakdown.Kind.title: Int
    get() = when (this) {
        LibraryBreakdown.Kind.Videos -> R.string.videos_4
        LibraryBreakdown.Kind.Photos -> R.string.photos_4
        LibraryBreakdown.Kind.Motion -> R.string.motion_photos_2
        LibraryBreakdown.Kind.Screenshots -> R.string.screenshots_3
    }

private val LibraryBreakdown.Kind.swatch: Swatch
    get() = when (this) {
        LibraryBreakdown.Kind.Videos -> Swatch.Sunset
        LibraryBreakdown.Kind.Photos -> Swatch.Ocean
        LibraryBreakdown.Kind.Motion -> Swatch.Lagoon
        LibraryBreakdown.Kind.Screenshots -> Swatch.Amber
    }

/** Cards in the try-out; never promises more than there are. */
@Composable
internal fun continueTitle(photoCount: Int): String = when {
    photoCount == 0 -> stringResource(R.string.text_continue)
    photoCount < AppLimits.TOUR_CARDS -> stringResource(R.string.try_swiping)
    else -> pluralStringResource(R.plurals.try_swipes, AppLimits.TOUR_CARDS, AppLimits.TOUR_CARDS)
}

/** The library at a glance, then what can go. */
@Composable
internal fun LibraryReport(report: OnboardingViewModel.Report, onContinue: () -> Unit) {
    val breakdown = report.breakdown
    val format = dsFormat
    var selection by remember { mutableStateOf<String?>(null) }
    Column(Modifier.fillMaxSize()) {
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.m), Arrangement.spacedBy(DS.Space.l), Alignment.CenterHorizontally,
        ) {
            PageTitle(
                stringResource(R.string.your_library), "${format.bytes(breakdown.bytes)} · ${pluralStringResource(R.plurals.files, breakdown.count, breakdown.count)}", Modifier.dsAppear(0),
            )
            val slices = breakdown.kinds.map { DSSlice(it.name, breakdown[it].bytes.toDouble(), it.swatch.fill, breakdown.share(breakdown[it].bytes)) }
            DSDonut(slices, selection, { selection = it }, Modifier.size(196.dp))
            Column(Modifier.dsAppear(2), horizontalAlignment = Alignment.CenterHorizontally) {
                // Centered chips, two to a row.
                for (row in breakdown.kinds.chunked(2)) Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
                    for (kind in row) LegendItem(kind, breakdown[kind].bytes, selection == kind.name) { selection = if (selection == kind.name) null else kind.name }
                }
            }
            CleanupCard(report, Modifier.dsAppear(3))
        }
        PageFooter(continueTitle(breakdown.photoCount), onContinue, Modifier.padding(top = DS.Space.xs).dsAppear(4))
    }
}

@Composable
private fun LegendItem(kind: LibraryBreakdown.Kind, bytes: Long, isSelected: Boolean, onClick: () -> Unit) {
    val haptics = LocalHaptics.current
    Row(
        Modifier.semantics { selected = isSelected }.dsPressable { haptics.play(DSHaptics.Pattern.Tap); onClick() }.background(if (isSelected) DS.Palette.surfaceMuted else Color.Transparent, CircleShape)
            .padding(horizontal = DS.Space.s, vertical = DS.Space.xs),
        Arrangement.spacedBy(DS.Space.xs), Alignment.CenterVertically,
    ) {
        DSDot(kind.swatch.fill, size = if (isSelected) 12.dp else 9.dp)
        DSText(stringResource(kind.title), DS.Type.callout, color = DS.Palette.textSecondary, maxLines = 1)
        DSText(dsFormat.bytes(bytes), DS.Type.callout.copy(fontFeatureSettings = "tnum"), maxLines = 1, weight = FontWeight.SemiBold)
    }
}

/** How much space could come back, what it means in photos, and where it hides. */
@Composable
private fun CleanupCard(report: OnboardingViewModel.Report, modifier: Modifier) {
    val format = dsFormat
    val estimate = report.estimate
    Column(modifier.fillMaxWidth().dsSurface().padding(DS.Space.l), Arrangement.spacedBy(DS.Space.m)) {
        Column(verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                DSText(stringResource(R.string.you_can_free_up), DS.Type.overline, Modifier.weight(1f, fill = false), DS.Palette.textSecondary)
                DSText(
                    stringResource(R.string.of_your_library, report.breakdown.share(estimate.bytes)), DS.Type.caption,
                    Modifier.background(DS.Palette.accentSoft, CircleShape).padding(horizontal = DS.Space.xs, vertical = 3.dp), DS.Palette.accentInk, maxLines = 1,
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                DSText("≈", DS.Type.rounded(30, FontWeight.SemiBold), Modifier.alignByBaseline(), DS.Palette.textTertiary)
                DSText(format.bytes(estimate.bytes), DS.Type.rounded(46, FontWeight.ExtraBold, digits = true), Modifier.alignByBaseline(), DS.Palette.accentInk, maxLines = 1)
            }
            val photos = LibraryEstimate.photosWorth(estimate.bytes)
            val amount = pluralStringResource(R.plurals.new_photos, photos, photos)
            val line = stringResource(R.string.enough_room_for, amount)
            val ink = DS.Palette.textPrimary
            DSText(
                buildAnnotatedString {
                    append(line)
                    val start = line.indexOf(amount)
                    if (start >= 0) addStyle(SpanStyle(ink, fontWeight = FontWeight.SemiBold), start, start + amount.length)
                },
                DS.Type.callout, color = DS.Palette.textSecondary,
            )
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(DS.Palette.hairline))
        for (row in rows(estimate).filter { it.group.bytes > 0 }.sortedByDescending { it.group.bytes }) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
                DSGlyphBadge(row.glyph, swatch = row.swatch, size = 32.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                    DSFittingText(stringResource(row.title), DS.Type.callout.copy(fontWeight = FontWeight.Medium), minScale = 0.8f)
                    DSFittingText(pluralStringResource(row.detail, row.group.count, row.group.count), DS.Type.caption, color = DS.Palette.textTertiary, minScale = 0.8f)
                }
                DSText(format.bytes(row.group.bytes), DS.Type.callout.copy(fontFeatureSettings = "tnum"), maxLines = 1, weight = FontWeight.SemiBold)
            }
        }
    }
}

private class FindingRow(val glyph: DSGlyph, val swatch: Swatch, val title: Int, val detail: Int, val group: LibraryEstimate.Group)

private fun rows(estimate: LibraryEstimate) = listOf(
    FindingRow(DSGlyph.PlayFill, Swatch.Sunset, R.string.large_videos, R.plurals.clips_over_100_mb, estimate.heavyVideos),
    FindingRow(DSGlyph.Squeeze, Swatch.Lagoon, R.string.video_compression_2, R.plurals.clips_will_get_half_as_heavy, estimate.compressibleVideos),
    FindingRow(DSGlyph.Live, Swatch.Sky, R.string.motion_photos_2, R.plurals.photos_without_motion, estimate.motionPhotos),
    FindingRow(DSGlyph.Copies, Swatch.Grape, R.string.bursts_and_duplicates, R.plurals.extra_shots, estimate.series),
    FindingRow(DSGlyph.Phone, Swatch.Amber, R.string.screenshots_3, R.plurals.screen_captures, estimate.screenshots),
)
