package com.cleanme.feature.settings.statistics

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.cleanme.core.data.activity.AchievementProgress
import com.cleanme.core.data.activity.AchievementSection
import com.cleanme.core.data.cleanup.CleanupStats
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.dsRowClick
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.resources.R

/** The statistics at a glance, for the top of the settings: the figures and the way to the next achievement. */
@Composable
internal fun StatisticsSummaryCard(stats: CleanupStats, progress: AchievementProgress, /** A hidden vault's achievements aren't counted or suggested. */ isVaultHidden: Boolean, onClick: () -> Unit) {
    val format = dsFormat
    val achievements = AchievementSection.shown(isVaultHidden).flatMap { it.achievements }
    val unlocked = achievements.count(progress::isUnlocked)
    Column(Modifier.fillMaxWidth().dsRowClick(onClick = onClick).padding(DS.Space.m), Arrangement.spacedBy(DS.Space.m)) {
        Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
            DSGlyphBadge(DSGlyph.Chart, swatch = Swatch.Keep)
            DSText(stringResource(R.string.statistics), DS.Type.body, Modifier.weight(1f))
            DSIcon(DSGlyph.ChevronRight, size = 14.dp, weight = 0.14f, color = DS.Palette.textTertiary)
        }
        // At the very start there's only the goal: a row of zeros is no reward.
        if (stats.freed > 0 || unlocked > 0) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s)) {
                if (stats.freed > 0) Figure(format.bytes(stats.freed), stringResource(R.string.space_freed))
                if (stats.deletedFiles > 0) Figure(format.number(stats.deletedFiles), stringResource(R.string.files_deleted))
                Figure(stringResource(R.string.of_2, unlocked, achievements.size), stringResource(R.string.achievements))
            }
        }
        Box(Modifier.fillMaxWidth().background(DS.Palette.surfaceMuted, DS.Shape.m).padding(DS.Space.s)) {
            val next = progress.nearest(achievements)
            if (next != null) AchievementGoal(next, progress) else DSText(stringResource(R.string.all_achievements_earned_youre_a_legend), DS.Type.headline)
        }
    }
}

@Composable
private fun RowScope.Figure(value: String, title: String) {
    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
        DSFittingText(value, DS.Type.cardTitle.copy(fontFeatureSettings = "tnum"), minScale = 0.7f)
        DSFittingText(title, DS.Type.caption, color = DS.Palette.textSecondary, minScale = 0.7f)
    }
}
