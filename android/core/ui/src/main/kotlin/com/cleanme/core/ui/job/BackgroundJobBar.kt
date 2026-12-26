package com.cleanme.core.ui.job

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.component.DSConfirmDialog
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSMiniRing
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.jobs.BackgroundJob
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.jobs.JobStatus
import com.cleanme.core.model.AppMode
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.mode.swatch
import com.cleanme.core.ui.mode.title
import com.cleanme.core.ui.scan.detail

/**
 * App-wide snackbar for a job whose screen was left: progress, what's going on, “×” to stop it.
 * A tap goes back to the job.
 */
@Composable
fun BackgroundJobHost(jobs: BackgroundJobs, modifier: Modifier = Modifier) {
    val shown by jobs.offScreen.collectAsStateWithLifecycle(null)
    val navigator = LocalAppNavigator.current
    AnimatedContent(
        shown, modifier.fillMaxWidth(), contentKey = { it?.first },
        transitionSpec = { (slideInVertically { it } + fadeIn()) togetherWith (slideOutVertically { it } + fadeOut()) }, label = "job",
    ) { current ->
        if (current != null) {
            val (job, status) = current
            JobBar(job.mode, status, { navigator.openMode(job.mode) }, { jobs.release(job) }, { jobs.cancel(job) })
        }
    }
}

@Composable
private fun JobBar(mode: AppMode, status: JobStatus, onOpen: () -> Unit, onDismiss: () -> Unit, onCancel: () -> Unit) {
    val haptics = LocalHaptics.current
    var confirms by remember { mutableStateOf(false) }
    Row(
        Modifier
            .padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.xs)
            .dsPressable { haptics.play(DSHaptics.Pattern.Tap); onOpen() }
            .fillMaxWidth()
            .background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.stroke, CircleShape)
            .padding(start = 10.dp, end = 4.dp, top = 6.dp, bottom = 6.dp),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(36.dp), Alignment.Center) {
            DSMiniRing(status.progress ?: 1f, Modifier.size(36.dp), mode.swatch)
            status.progress?.let { DSText("${(it * 100).toInt()}", DS.Type.rounded(11, digits = true)) }
        }
        Column(Modifier.weight(1f)) {
            DSFittingText(status.title, DS.Type.rounded(15, FontWeight.SemiBold), minScale = 0.8f)
            DSFittingText(status.detail, DS.Type.caption, color = DS.Palette.textSecondary, minScale = 0.8f)
        }
        if (status.isFinished) DSText(stringResource(R.string.open), DS.Type.rounded(15, FontWeight.SemiBold), color = mode.swatch.ink)
        if (status.isFinished || status.canCancel) {
            DSIconButton(
                DSGlyph.Cross, stringResource(if (status.isFinished) R.string.dismiss else R.string.stop),
                { haptics.play(DSHaptics.Pattern.Tap); if (status.isFinished) onDismiss() else confirms = true },
                size = 30.dp, ground = DS.Palette.surfaceMuted, ink = DS.Palette.textSecondary,
            )
        }
    }
    if (confirms) StopJobDialog(mode, onCancel) { confirms = false }
}

/** “Stop compressing?”, with what happens to the work already done. */
@Composable
fun StopJobDialog(mode: AppMode, onStop: () -> Unit, onDismiss: () -> Unit) {
    DSConfirmDialog(
        title = stringResource(
            when (mode) {
                AppMode.CompressPhotos, AppMode.CompressVideos -> R.string.stop_compressing
                AppMode.LivePhotos -> R.string.stop_removing_live
                else -> R.string.stop_searching
            },
        ),
        message = stringResource(
            when (mode) {
                AppMode.CompressPhotos -> R.string.your_library_wont_change_and_the
                AppMode.LivePhotos -> R.string.your_library_wont_change_and_the_copies
                AppMode.CompressVideos -> R.string.videos_already_compressed_will_stay_the
                else -> R.string.next_time_the_search_will_start
            },
        ),
        confirm = stringResource(R.string.stop), onConfirm = onStop, onDismiss = onDismiss, dismiss = stringResource(R.string.text_continue),
    )
}

/** Tells the job center this screen shows [job], so the snackbar steps aside. */
@Composable
fun ShowsBackgroundJob(jobs: BackgroundJobs, job: BackgroundJob) {
    DisposableEffect(jobs, job) {
        jobs.appeared(job)
        onDispose { jobs.disappeared(job) }
    }
}

/** On a compression's progress screen: swipe meanwhile, the run goes on behind the snackbar. */
@Composable
fun SwipeWhileWaitingCard(mode: AppMode, modifier: Modifier = Modifier, isCompressing: Boolean = true) {
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val title = stringResource(mode.title)
    Row(
        modifier.dsPressable { haptics.play(DSHaptics.Pattern.Tap); navigator.switchMode(mode) }
            .fillMaxWidth().dsSurface(DS.Radius.l).padding(start = DS.Space.xs, end = DS.Space.s, top = DS.Space.xs, bottom = DS.Space.xs),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(48.dp).dsTile(mode.swatch, DS.Radius.m), Alignment.Center) { ModeIllustration(mode, 38.dp) }
        Column(Modifier.weight(1f)) {
            DSFittingText(stringResource(R.string.swipe_while_you_wait), DS.Type.headline)
            DSFittingText(
                stringResource(if (isCompressing) R.string.compression_keeps_going else R.string.removing_live_keeps_going, title),
                DS.Type.caption, color = DS.Palette.textSecondary,
            )
        }
        Box(Modifier.size(36.dp).background(mode.swatch.fill, CircleShape), Alignment.Center) {
            DSIcon(DSGlyph.ArrowRight, size = 16.dp, weight = 0.13f, color = mode.swatch.onFill)
        }
    }
}
