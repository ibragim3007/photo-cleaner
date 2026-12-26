package com.cleanme.feature.swipe

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.data.swipe.SwipePeriodStats
import com.cleanme.core.data.swipe.SwipeQuota
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSMiniRing
import com.cleanme.core.designsystem.component.DSSelectionCheck
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalIsPremium
import com.cleanme.core.ui.gift.SwipeStreakChip
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.premium.PremiumLockBadge
import java.time.LocalDate

/** The deck's title: the period, opening the panel. */
@Composable
internal fun PeriodButton(period: SwipePeriod, isOpen: Boolean, onClick: () -> Unit) {
    val turn by animateFloatAsState(if (isOpen) -180f else 0f, DS.Motion.press(), label = "chevron")
    Row(Modifier.heightIn(min = 44.dp).dsPressable(pressedScale = 0.94f, onClick = onClick), Arrangement.spacedBy(5.dp), Alignment.CenterVertically) {
        DSText(period.shortTitle(LocalResources.current), DS.Type.headline, maxLines = 1)
        DSIcon(DSGlyph.ChevronDown, Modifier.graphicsLayer { rotationZ = turn }, 13.dp, 0.16f, DS.Palette.textSecondary)
    }
}

/** Quick periods on top, then every month by year, and today's portion at the bottom. */
@Composable
internal fun PeriodPanel(state: SwipeUiState, onSelect: (SwipePeriod) -> Unit) {
    val isPremium = LocalIsPremium.current
    val catalog = state.catalog
    val limit = LocalConfiguration.current.screenHeightDp.dp * 0.62f
    Column(Modifier.fillMaxWidth().clip(DS.Shape.xl).background(DS.Palette.surface).border(1.dp, DS.Palette.stroke, DS.Shape.xl)) {
        LazyColumn(Modifier.heightIn(max = limit), contentPadding = PaddingValues(DS.Space.s), verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
            // Two by two: the free ones on top, the dated ones under them.
            items(SwipePeriod.Quick.chunked(2)) { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                    for (period in row) {
                        QuickTile(period, catalog?.stats(period), state.period == period, period.requiresPremium && !isPremium, Modifier.weight(1f)) { onSelect(period) }
                    }
                }
            }
            if (catalog == null) {
                item { Box(Modifier.fillMaxWidth().padding(DS.Space.xl), Alignment.Center) { DSSpinner() } }
            }
            catalog?.years?.forEach { (year, months) ->
                item(key = year) {
                    val total = months.sumOf { it.second.total }
                    Row(Modifier.fillMaxWidth().padding(start = DS.Space.xs, end = DS.Space.xs, top = DS.Space.s), verticalAlignment = Alignment.Bottom) {
                        DSText("$year", DS.Type.rounded(22, FontWeight.ExtraBold), Modifier.weight(1f))
                        DSText(pluralStringResource(R.plurals.photos, total, total), DS.Type.caption, color = DS.Palette.textTertiary)
                    }
                }
                items(months, key = { "${it.first.year}-${it.first.month}" }) { (month, stats) ->
                    MonthRow(month, stats, state.period == month, !isPremium) { onSelect(month) }
                }
            }
        }
        // Premium has no portion to show.
        if (!state.quota.isUnlimited) TodayFooter(state.quota)
    }
}

@Composable
private fun QuickTile(period: SwipePeriod, stats: SwipePeriodStats?, isSelected: Boolean, isLocked: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val ink = if (isSelected) DS.Palette.onAccent else DS.Palette.textPrimary
    Column(
        modifier.semantics { selected = isSelected }.dsPressable(pressedScale = 0.95f, onClick = onClick)
            .background(if (isSelected) DS.Palette.accent else DS.Palette.surfaceMuted, DS.Shape.l).heightIn(min = 96.dp).padding(DS.Space.s),
    ) {
        Row(Modifier.fillMaxWidth()) {
            DSIcon(
                when (period) {
                    SwipePeriod.Screenshots -> DSGlyph.Phone
                    SwipePeriod.LastWeek, SwipePeriod.LastMonth -> DSGlyph.Calendar
                    else -> DSGlyph.Images
                },
                size = 26.dp, color = if (isSelected) DS.Palette.onAccent else DS.Palette.accentInk,
            )
            Spacer(Modifier.weight(1f))
            if (isLocked) PremiumLockBadge(size = 22.dp) else if (isSelected) DSIcon(DSGlyph.Check, size = 16.dp, weight = 0.15f, color = DS.Palette.onAccent)
        }
        Spacer(Modifier.weight(1f, fill = false).heightIn(min = DS.Space.s))
        DSFittingText(period.shortTitle(LocalResources.current), DS.Type.rounded(16), color = ink)
        DSFittingText(
            when {
                stats == null -> " "
                stats.total == 0 -> stringResource(if (period == SwipePeriod.Screenshots) R.string.no_screenshots else R.string.no_photos)
                stats.isDone -> stringResource(R.string.sorted)
                else -> stringResource(R.string.left_2, stats.remaining)
            },
            DS.Type.rounded(12, FontWeight.SemiBold, digits = true), color = if (isSelected) DS.Palette.onAccent else DS.Palette.textSecondary,
        )
    }
}

@Composable
private fun MonthRow(month: SwipePeriod.Month, stats: SwipePeriodStats, isSelected: Boolean, isLocked: Boolean, onClick: () -> Unit) {
    val total = pluralStringResource(R.plurals.photos, stats.total, stats.total)
    val today = LocalDate.now()
    Row(
        Modifier.semantics { selected = isSelected }.dsPressable(onClick = onClick).fillMaxWidth()
            .background(if (isSelected) DS.Palette.accentSoft else androidx.compose.ui.graphics.Color.Transparent, DS.Shape.l).padding(DS.Space.xs),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(50.dp).clip(DS.Shape.m).background(DS.Palette.surfaceMuted)) { stats.cover?.let { MediaImage(it, 50.dp, Modifier.size(50.dp)) } }
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalAlignment = Alignment.CenterVertically) {
                DSText(dsFormat.monthName(month.month), DS.Type.headline)
                if (today.year == month.year && today.monthValue == month.month) {
                    DSText(
                        stringResource(R.string.now), DS.Type.rounded(10), Modifier.background(DS.Palette.accent, CircleShape).padding(horizontal = 6.dp, vertical = 2.dp),
                        DS.Palette.onAccent,
                    )
                }
            }
            DSText(
                when {
                    stats.isDone -> stringResource(R.string.all_sorted, total)
                    stats.remaining == stats.total -> total
                    else -> stringResource(R.string.left, total, stats.remaining)
                },
                DS.Type.caption, color = DS.Palette.textSecondary,
            )
        }
        when {
            isLocked -> PremiumLockBadge()
            isSelected -> DSSelectionCheck(true, size = 24.dp)
            else -> DSMiniRing(stats.reviewedShare, Modifier.size(24.dp), lineWidth = 3.dp)
        }
    }
}

@Composable
private fun TodayFooter(quota: SwipeQuota) {
    Row(
        Modifier.fillMaxWidth().background(DS.Palette.surfaceMuted).padding(horizontal = DS.Space.m, vertical = DS.Space.s),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        DSMiniRing(quota.progress, Modifier.size(32.dp), lineWidth = 4.dp)
        Column(Modifier.weight(1f)) {
            DSText(stringResource(R.string.today_of_2, quota.used, quota.limit), DS.Type.rounded(15, digits = true))
            val gift = quota.pendingGift
            DSText(
                when {
                    gift != null -> pluralStringResource(R.plurals.a_gift_is_waiting_more_swipes, gift.daily, gift.daily)
                    quota.reserve > 0 -> stringResource(R.string.left_of_them_bonus, quota.remaining, quota.reserve)
                    else -> stringResource(R.string.left_for_today, quota.remaining)
                },
                DS.Type.caption, color = DS.Palette.textSecondary,
            )
        }
        if (quota.streak > 0) SwipeStreakChip(quota.streak, isCompact = true)
    }
}
