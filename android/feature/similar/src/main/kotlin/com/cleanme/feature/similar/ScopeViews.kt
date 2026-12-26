package com.cleanme.feature.similar

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.analysis.SimilarScope
import com.cleanme.core.analysis.SimilarScopeOption
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSSelectionCheck
import com.cleanme.core.designsystem.component.DSTag
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.AppMode
import com.cleanme.core.resources.R
import com.cleanme.core.ui.mode.ModeGround
import com.cleanme.core.ui.mode.ModeIllustration
import java.util.Locale

/** “Last 3 Months”, “Since 2024”, “Whole Library”. */
@Composable
internal fun SimilarScope.title(): String = when (this) {
    SimilarScope.All -> stringResource(R.string.whole_library)
    is SimilarScope.Recent -> if (months == 12) stringResource(R.string.last_year) else pluralStringResource(R.plurals.last_months, months, months)
    is SimilarScope.Since -> stringResource(R.string.since_3, "$year")
}

/** Ends the sentence “No duplicates left …”. */
@Composable
internal fun SimilarScope.phrase(): String = when (this) {
    SimilarScope.All -> ""
    is SimilarScope.Recent -> if (months == 12) stringResource(R.string.from_the_last_year) else pluralStringResource(R.plurals.from_the_last_months, months, months)
    is SimilarScope.Since -> stringResource(R.string.since_2, "$year")
}

@Composable
private fun SimilarScopeOption.duration(): String = if (minutes == 0) stringResource(R.string.under_a_minute) else stringResource(R.string.min_2, minutes)

/** “Year 2024”, “January – August 2026”. */
@Composable
private fun SimilarScopeOption.addedTitle(): String {
    val (year, through) = added ?: return scope.title()
    val format = dsFormat
    return when (through) {
        12 -> stringResource(R.string.year_2, "$year")
        1 -> "${format.monthName(1)} $year"
        else -> "${format.monthName(1)} – ${format.monthName(through).lowercase(format.locale)} $year"
    }
}

/**
 * “Where should we start?”: a big library picks a period before the first scan, and can change it
 * later from the menu.
 */
@Composable
internal fun ScopeChooser(
    isFirst: Boolean,
    options: List<SimilarScopeOption>,
    libraryCount: Int,
    current: SimilarScope,
    recommended: SimilarScope,
    onStart: (SimilarScope) -> Unit,
) {
    val haptics = LocalHaptics.current
    var picked by remember { mutableStateOf<SimilarScope?>(null) }
    val selected = picked ?: if (isFirst) recommended else current
    Column(if (isFirst) Modifier.fillMaxSize() else Modifier) {
        Column(
            Modifier.weight(1f, fill = isFirst).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen, vertical = DS.Space.l),
            Arrangement.spacedBy(DS.Space.xs), Alignment.CenterHorizontally,
        ) {
            if (isFirst) ModeIllustration(AppMode.SimilarPhotos, 104.dp, ground = ModeGround.Surface)
            DSText(stringResource(if (isFirst) R.string.where_should_we_start else R.string.where_to_look), DS.Type.title, align = TextAlign.Center)
            DSText(
                if (isFirst) {
                    pluralStringResource(
                        R.plurals.your_library_has_photos_start_with,
                        libraryCount, libraryCount,
                    )
                } else stringResource(R.string.photos_already_checked_arent_analyzed_again),
                DS.Type.callout, Modifier.padding(bottom = DS.Space.s), DS.Palette.textSecondary, TextAlign.Center,
            )
            options.forEachIndexed { index, option ->
                val tag = when {
                    isFirst && option.scope == recommended -> stringResource(R.string.recommended_2)
                    !isFirst && option.scope == current -> stringResource(R.string.current)
                    else -> null
                }
                ScopeRow(option, option.scope == selected, tag, Modifier.dsAppear(index + 1)) { haptics.play(DSHaptics.Pattern.Tap); picked = option.scope }
            }
            Row(Modifier.padding(horizontal = DS.Space.xxs, vertical = DS.Space.xs), Arrangement.spacedBy(DS.Space.xs)) {
                DSIcon(DSGlyph.Shield, size = 16.dp, weight = 0.1f, color = DS.Palette.textTertiary)
                DSText(
                    stringResource(R.string.duplicates_of_new_photos_are_searched),
                    DS.Type.caption, color = DS.Palette.textTertiary,
                )
            }
        }
        val isUnchanged = !isFirst && selected == current
        val duration = options.firstOrNull { it.scope == selected }?.duration()
        Column(Modifier.then(if (isFirst) Modifier.navigationBarsPadding() else Modifier).padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.s)) {
            DSPrimaryButton(
                if (isUnchanged) stringResource(R.string.done) else listOfNotNull(stringResource(R.string.start_search), duration).joinToString(" · "),
                { haptics.play(DSHaptics.Pattern.Tap); onStart(selected) }, icon = if (isUnchanged) DSGlyph.Check else DSGlyph.Search,
            )
        }
    }
}

@Composable
private fun ScopeRow(option: SimilarScopeOption, isSelected: Boolean, tag: String?, modifier: Modifier, onClick: () -> Unit) {
    val photos = pluralStringResource(R.plurals.photos, option.photos, option.photos)
    Row(
        modifier.semantics { selected = isSelected }.dsPressable(onClick = onClick).fillMaxWidth().dsSurface()
            .border(DS.Line.emphasis, if (isSelected) DS.Palette.accent else Color.Transparent, DS.Shape.l).padding(DS.Space.s),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        ScopeBadge(option.scope)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalAlignment = Alignment.CenterVertically) {
                DSText(option.scope.title(), DS.Type.headline, Modifier.weight(1f, fill = false), maxLines = 1)
                if (tag != null) DSTag(tag, tint = DS.Palette.accentInk, ground = DS.Palette.accentSoft)
            }
            DSText(
                when {
                    option.photos == 0 -> stringResource(R.string.no_photos)
                    option.newPhotos == 0 -> stringResource(R.string.already_checked, photos)
                    else -> "$photos · ${option.duration()}"
                },
                DS.Type.caption, color = DS.Palette.textSecondary,
            )
            // More than five minutes of work on photos the phone hasn't seen.
            if (option.minutes > 5) DSIconText(DSGlyph.Warning, stringResource(R.string.slow_your_phone_may_heat_up), DS.Type.rounded(12, FontWeight.SemiBold), color = Swatch.Amber.ink, iconSize = 13.dp)
        }
        DSSelectionCheck(isSelected)
    }
}

/** A tiny tear-off calendar page: a solid strip with two binding rings, the period in big digits below. */
@Composable
private fun ScopeBadge(scope: SimilarScope) {
    val (big, small) = when (scope) {
        is SimilarScope.Recent -> "${scope.months}" to stringResource(R.string.mo)
        is SimilarScope.Since -> "’%02d".format(Locale.ROOT, scope.year % 100) to stringResource(R.string.since)
        SimilarScope.All -> "∞" to stringResource(R.string.all)
    }
    Box(Modifier.size(48.dp).clip(DS.Shape.m).background(DS.Palette.accentSoft)) {
        Row(Modifier.fillMaxWidth().height(12.dp).background(DS.Palette.accent), Arrangement.spacedBy(14.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
            repeat(2) { Box(Modifier.size(3.5.dp, 8.dp).background(Color.White, CircleShape)) }
        }
        Column(Modifier.fillMaxSize().padding(top = 12.dp), Arrangement.Center, Alignment.CenterHorizontally) {
            DSText(big, DS.Type.rounded(17, FontWeight.ExtraBold), color = DS.Palette.accentInk, maxLines = 1)
            DSText(small, DS.Type.rounded(8), color = DS.Palette.accentInk, maxLines = 1)
        }
    }
}

/** “Check more”: the next stretch back in time, at the end of the list. */
@Composable
internal fun MoreCard(option: SimilarScopeOption, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Row(
        modifier.dsPressable(onClick = onClick).fillMaxWidth().dsSurface().padding(horizontal = DS.Space.m, vertical = DS.Space.s),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        ScopeBadge(option.scope)
        Column(Modifier.weight(1f), Arrangement.spacedBy(DS.Space.xxs)) {
            DSText(stringResource(R.string.check_more), DS.Type.overline, color = DS.Palette.textSecondary)
            DSFittingText(option.addedTitle(), DS.Type.headline, minScale = 0.85f)
            DSFittingText(
                if (option.newPhotos > 0) "${pluralStringResource(R.plurals.photos, option.newPhotos, option.newPhotos)} · ${option.duration()}" else stringResource(R.string.already_checked_quick),
                DS.Type.callout, color = DS.Palette.textSecondary, minScale = 0.85f,
            )
        }
        Box(Modifier.size(34.dp).background(DS.Palette.accent, CircleShape), Alignment.Center) { DSIcon(DSGlyph.ArrowRight, size = 15.dp, weight = 0.15f, color = Color.White) }
    }
}
