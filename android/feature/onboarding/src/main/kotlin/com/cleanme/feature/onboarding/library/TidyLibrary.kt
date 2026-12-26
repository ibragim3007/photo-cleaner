package com.cleanme.feature.onboarding.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.library.LibraryBreakdown
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSGlyphBadge
import com.cleanme.core.model.AppLimits
import com.cleanme.core.model.PhotoAccess
import com.cleanme.core.resources.R
import com.cleanme.core.ui.showcase.CheerIllustration
import com.cleanme.core.ui.showcase.FanCard
import com.cleanme.core.ui.showcase.PhotoFan
import com.cleanme.feature.onboarding.OnboardingViewModel
import com.cleanme.feature.onboarding.PageFooter
import com.cleanme.feature.onboarding.PageTitle

private class Idea(val glyph: DSGlyph, val swatch: Swatch, val title: Int, val detail: Int)

/**
 * The report when there's next to nothing to clear: praise over the user's own best photos, then what
 * the app is good for besides cleaning. A handful of photos shared through limited access isn't judged.
 */
@Composable
internal fun TidyLibrary(model: OnboardingViewModel, report: OnboardingViewModel.Report, onContinue: () -> Unit) {
    val access by model.access.access.collectAsStateWithLifecycle()
    val best by model.best.collectAsStateWithLifecycle()
    val breakdown = report.breakdown
    val isEmpty = breakdown.count == 0
    val isLimited = access == PhotoAccess.Limited
    Column(Modifier.fillMaxSize()) {
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = DS.Space.screen, vertical = DS.Space.l), Arrangement.spacedBy(DS.Space.xl, Alignment.CenterVertically),
            Alignment.CenterHorizontally,
        ) {
            Box(Modifier.dsAppear(0), Alignment.Center) {
                val photos = best?.take(5)?.let { if (it.size % 2 == 0) it.dropLast(1) else it }
                when {
                    isEmpty -> DSGlyphBadge(DSGlyph.Images, size = DS.Size.iconBadgeLarge)
                    // Only videos or screenshots: nothing to spread out.
                    photos?.isEmpty() == true -> CheerIllustration()
                    // Their place is held while they're being picked.
                    else -> PhotoFan(photos?.map { FanCard(it) } ?: List(5) { FanCard(null) }, 114.dp, Modifier.fillMaxWidth().height(174.dp), spread = 0.56f, tilt = 7f, rim = DS.Palette.background)
                }
            }
            PageTitle(
                stringResource(
                    when {
                        isEmpty && isLimited -> R.string.no_photos_selected_yet
                        isEmpty -> R.string.a_clean_slate
                        isLimited -> R.string.these_photos_are_in_great_shape
                        else -> R.string.your_library_is_in_great_shape
                    },
                ),
                when {
                    isEmpty && isLimited -> stringResource(R.string.you_can_give_access_to_more)
                    isEmpty -> stringResource(R.string.no_photos_yet_heres_what_will)
                    isLimited -> stringResource(R.string.cleanme_sees_only_the_files_you, breakdown.count)
                    else -> pluralStringResource(R.plurals.files_and_hardly_any_clutter_keep, breakdown.count, breakdown.count)
                },
                Modifier.dsAppear(1),
            )
            // Too few photos for the smallest cup: sharing works with any number.
            val fitsCup = isEmpty || breakdown.photoCount - breakdown[LibraryBreakdown.Kind.Screenshots].count >= AppLimits.SMALLEST_CUP
            Ideas(
                listOf(
                    if (fitsCup) Idea(DSGlyph.Trophy, Swatch.Sunset, R.string.photo_tournament, R.string.compare_photos_in_pairs_and_find)
                    else Idea(DSGlyph.Share, Swatch.Ocean, R.string.best_shots_for_friends, R.string.share_your_favorites_right_as_you),
                    Idea(DSGlyph.Star, Swatch.Gold, R.string.albums, R.string.sort_your_favorite_photos_with_a),
                    Idea(DSGlyph.Lock, Swatch.Grape, R.string.vault, R.string.keep_private_photos_behind_a_passcode),
                ),
                Modifier.dsAppear(2),
            )
        }
        PageFooter(continueTitle(breakdown.photoCount), onContinue, Modifier.dsAppear(3))
    }
}

@Composable
private fun Ideas(ideas: List<Idea>, modifier: Modifier) {
    Column(modifier.fillMaxWidth().dsSurface().padding(DS.Space.l), Arrangement.spacedBy(DS.Space.m)) {
        DSText(stringResource(R.string.more_than_cleaning), DS.Type.overline, color = DS.Palette.textSecondary)
        for (idea in ideas) {
            Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
                DSGlyphBadge(idea.glyph, swatch = idea.swatch, size = 40.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    DSText(stringResource(idea.title), DS.Type.headline)
                    DSText(stringResource(idea.detail), DS.Type.caption, color = DS.Palette.textSecondary)
                }
            }
        }
    }
}
