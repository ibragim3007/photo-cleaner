package com.cleanme.feature.onboarding.library

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.togetherWith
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.data.cleanup.CleanupStanding
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.LocalReduceMotion
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSProgressRing
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsAppear
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.resources.R
import com.cleanme.feature.onboarding.OnboardingViewModel
import com.cleanme.feature.onboarding.PageTitle
import com.cleanme.feature.onboarding.SolidBadge
import com.cleanme.feature.onboarding.pop
import kotlinx.coroutines.delay

/** The look-through never feels rushed, even when the numbers are ready at once. */
private const val MINIMUM_SECONDS = 4.6f

private enum class Phase { Loading, Savings, Report, Tidy }

/** What the ring passes, and where each part ends on it. */
private enum class Stage(val title: Int, val end: Float) {
    Library(R.string.counting_photos_and_videos, 0.3f), Videos(R.string.checking_videos, 0.5f), Series(R.string.finding_bursts_and_duplicates, 0.7f), Motion(R.string.checking_motion_photos, 0.86f), Screenshots(R.string.checking_screenshots, 1f);

    val start: Float get() = if (ordinal == 0) 0f else entries[ordinal - 1].end
}

/**
 * Right after photo access: a short look through the library, then the big number, and then what the
 * library is made of. With next to nothing to free, praise instead.
 */
@Composable
internal fun LibraryPage(model: OnboardingViewModel, onContinue: () -> Unit) {
    val haptics = LocalHaptics.current
    val reduceMotion = LocalReduceMotion.current
    val report by model.report.collectAsStateWithLifecycle()
    var phase by rememberSaveable { mutableStateOf(Phase.Loading) }
    val shown = remember { mutableFloatStateOf(0f) }
    LaunchedEffect(Unit) {
        model.measure()
        if (phase != Phase.Loading) return@LaunchedEffect
        val pace = LoadingPace.random(MINIMUM_SECONDS)
        val start = withFrameNanos { it }
        while (shown.floatValue < 1) withFrameNanos { now ->
            val next = if (reduceMotion) 1f else pace.progress((now - start) / 1e9f)
            // Follows the real work, but never faster than a calm pace.
            shown.floatValue = maxOf(shown.floatValue, minOf(next, if (model.report.value == null) Stage.Library.end * 0.97f else 1f))
        }
        delay(500)
        val done = model.report.value ?: return@LaunchedEffect
        phase = if (done.breakdown.count > 0 && done.estimate.bytes >= CleanupStanding.WORTH_MENTIONING) Phase.Savings else Phase.Tidy
        if (phase == Phase.Tidy) haptics.play(DSHaptics.Pattern.Save)
    }
    AnimatedContent(phase, label = "library", transitionSpec = { fadeIn(tween(450, 100)) togetherWith fadeOut(tween(250)) }) { current ->
        val done = report
        if (current == Phase.Loading || done == null) Loading(shown, done) else when (current) {
            Phase.Savings -> SavingsReveal(done.estimate.bytes, done.breakdown.share(done.estimate.bytes)) { haptics.play(DSHaptics.Pattern.Tap); phase = Phase.Report }
            Phase.Tidy -> TidyLibrary(model, done, onContinue)
            else -> LibraryReport(done, onContinue)
        }
    }
}

@Composable
private fun Loading(shown: State<Float>, report: OnboardingViewModel.Report?) {
    val haptics = LocalHaptics.current
    val percent by remember { derivedStateOf { (shown.value * 100).toInt() } }
    val doneCount by remember { derivedStateOf { Stage.entries.count { shown.value >= it.end } } }
    LaunchedEffect(doneCount) { if (doneCount in 1 until Stage.entries.size) haptics.play(DSHaptics.Pattern.Tap) }
    Column(Modifier.fillMaxSize()) {
        PageTitle(stringResource(R.string.looking_through_your_library), stringResource(R.string.photos_never_leave_your_phone), Modifier.dsAppear(1))
        Box(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) {
            DSProgressRing(percent / 100f, Modifier.size(196.dp).pop(100, 0.85f), lineWidth = 12.dp) {
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    DSText("$percent", DS.Type.rounded(54, digits = true), maxLines = 1)
                    DSText("%", DS.Type.rounded(24), Modifier.padding(bottom = 9.dp), DS.Palette.textSecondary)
                }
            }
        }
        Column(Modifier.navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.xl).dsAppear(2).fillMaxWidth().dsSurface().padding(vertical = DS.Space.xxs)) {
            Stage.entries.forEachIndexed { index, stage ->
                if (index > 0) Box(Modifier.fillMaxWidth().padding(start = 46.dp).height(1.dp).background(DS.Palette.hairline))
                val isDone = index < doneCount
                val isActive = index == doneCount
                Row(Modifier.padding(DS.Space.s), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
                    StageMark(isDone, isActive)
                    DSText(stringResource(stage.title), DS.Type.callout, Modifier.weight(1f), if (isDone || isActive) DS.Palette.textPrimary else DS.Palette.textTertiary, maxLines = 1)
                    val detail = if (isDone && report != null) detail(stage, report) else null
                    AnimatedVisibility(detail != null, enter = fadeIn() + slideInHorizontally { it / 4 }, exit = fadeOut()) {
                        DSText(detail.orEmpty(), DS.Type.caption.copy(fontFeatureSettings = "tnum"), color = DS.Palette.textSecondary, maxLines = 1)
                    }
                }
            }
        }
    }
}

@Composable
private fun detail(stage: Stage, report: OnboardingViewModel.Report): String {
    val estimate = report.estimate
    val (count, words) = when (stage) {
        Stage.Library -> return pluralStringResource(R.plurals.files, report.breakdown.count, report.breakdown.count)
        Stage.Videos -> estimate.heavyVideos.count + estimate.compressibleVideos.count to R.plurals.clips
        Stage.Motion -> estimate.motionPhotos.count to R.plurals.photos
        Stage.Series -> estimate.series.count to R.plurals.frames
        Stage.Screenshots -> estimate.screenshots.count to R.plurals.shots
    }
    return if (count == 0) stringResource(R.string.none) else pluralStringResource(words, count, count)
}

/** An empty ring, a spinning arc, then a check. */
@Composable
private fun StageMark(isDone: Boolean, isActive: Boolean) {
    Box(Modifier.size(22.dp).border(1.5.dp, if (isActive) DS.Palette.hairline else DS.Palette.stroke, CircleShape), Alignment.Center) {
        if (isActive) DSSpinner(size = 22.dp)
        AnimatedVisibility(isDone, enter = scaleIn(DS.Motion.springOf(0.35f, 0.6f), 0.3f) + fadeIn()) { SolidBadge(DSGlyph.Check, Swatch.Ocean, 22.dp) }
    }
}
