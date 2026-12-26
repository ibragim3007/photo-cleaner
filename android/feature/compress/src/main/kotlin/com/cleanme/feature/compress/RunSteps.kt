package com.cleanme.feature.compress

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSBottomBar
import com.cleanme.core.designsystem.component.DSCover
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSJobNotice
import com.cleanme.core.designsystem.component.DSMiniRing
import com.cleanme.core.designsystem.component.DSPlainButton
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSProgressBar
import com.cleanme.core.designsystem.component.DSSecondaryButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.dsSurface
import com.cleanme.core.designsystem.dsTile
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.premium.message
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalAppNavigator
import com.cleanme.core.ui.compare.CompareDivider
import com.cleanme.core.ui.compare.CompareTag
import com.cleanme.core.ui.job.SwipeWhileWaitingCard
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.media.MediaThumb
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.mode.swatch

/** Read top to bottom: what's running and how far, the queue as a list, then “swipe while you wait”. */
@Composable
internal fun ProgressStep(model: CompressViewModel, run: RunState) {
    val format = dsFormat
    val isVideo = model.run.mode == AppMode.CompressVideos
    val isReplacing = run.phase == RunState.Phase.Replacing
    val navigator = LocalAppNavigator.current
    val haptics = LocalHaptics.current
    val waiting = run.waitingBehind
    val list = rememberLazyListState()
    val current = run.jobs.indexOfFirst { it.isActive }
    LaunchedEffect(current) { if (current > 1) list.animateScrollToItem(current - 1) }
    /** Back in the app mid-run: point at the notice once. */
    var returns by remember { mutableIntStateOf(0) }
    var hasLeft by remember { mutableStateOf(false) }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { hasLeft = true }
    LifecycleEventEffect(Lifecycle.Event.ON_START) { if (hasLeft) returns++; hasLeft = false }
    Column(Modifier.fillMaxSize()) {
        DSTopBar("", navigator::back) {
            DSPlainButton(stringResource(R.string.cancel), { haptics.play(DSHaptics.Pattern.Tap); model.run.cancel() }, Modifier.width(IntrinsicSize.Max), enabled = !run.isCancelling && !isReplacing)
        }
        Column(Modifier.padding(horizontal = DS.Space.screen), Arrangement.spacedBy(DS.Space.xs)) {
            val title = stringResource(
                when {
                    run.isCancelling -> R.string.stopping
                    isReplacing -> R.string.putting_them_back
                    waiting != null -> R.string.queued
                    run.removesMotion -> R.string.removing_live
                    isVideo -> R.string.compressing_videos
                    else -> R.string.compressing_photos
                },
            )
            DSText(
                if (isReplacing) title else "$title · ${stringResource(R.string.of_2, run.position, run.jobs.size)}", DS.Type.callout, color = DS.Palette.textSecondary, maxLines = 1,
            )
            DSText("${(run.progress * 100).toInt()}%", DS.Type.rounded(56, digits = true))
            DSProgressBar(run.progress, Modifier.fillMaxWidth(), 6.dp)
            DSText(
                when {
                    isReplacing -> stringResource(
                        if (run.removesMotion) R.string.confirm_the_replacement_the_originals_go_to
                        else R.string.confirm_the_replacement_the_originals_go,
                    )
                    // Two heavy jobs at once would overheat the phone: this one starts after the other.
                    waiting != null -> stringResource(R.string.starts_after_so_your_phone_doesnt, waiting)
                    run.savedBytes > 0 -> stringResource(if (isVideo) R.string.the_copies_are_lighter_so_far else R.string.saving, format.bytes(run.savedBytes))
                    else -> stringResource(if (isVideo) R.string.copies_are_saved_next_to_the else R.string.your_library_wont_change_until_you)
                },
                DS.Type.caption, color = DS.Palette.textSecondary,
            )
        }
        LazyColumn(
            Modifier.weight(1f).padding(top = DS.Space.m), list, PaddingValues(horizontal = DS.Space.screen, vertical = DS.Space.xxs), verticalArrangement = Arrangement.spacedBy(DS.Space.s),
        ) {
            // The queue waits in gray; the running one and the finished stay full.
            items(run.jobs, key = { it.id }) { job -> JobRow(job, Modifier.alpha(if (job.state == CompressJob.State.Waiting) 0.5f else 1f)) }
        }
        if (!isReplacing && !run.isCancelling) {
            Column(Modifier.navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(top = DS.Space.s, bottom = DS.Space.xs), Arrangement.spacedBy(DS.Space.s)) {
                // No need to watch the list. Not photos while photos are compressed: those must stay put.
                if (!isVideo) SwipeWhileWaitingCard(AppMode.SwipeVideos, isCompressing = !run.removesMotion) else if (model.canSwipePhotos) SwipeWhileWaitingCard(AppMode.SwipePhotos)
                DSJobNotice(stringResource(R.string.works_in_the_background), stringResource(R.string.you_can_leave_the_app_well), nudge = returns)
            }
        }
    }
}

/** How much was saved, each item's result, and what's left to decide. */
@Composable
internal fun ResultStep(model: CompressViewModel, run: RunState, onDone: () -> Unit) {
    val format = dsFormat
    val haptics = LocalHaptics.current
    val mode = if (run.removesMotion) AppMode.LivePhotos else model.run.mode
    val isVideo = mode == AppMode.CompressVideos
    val saved = if (run.outcome == RunState.Outcome.Done) run.done.sumOf { it.savedBytes } else 0
    var comparing by remember { mutableStateOf<Long?>(null) }
    LaunchedEffect(Unit) { haptics.play(if (saved > 0) DSHaptics.Pattern.Save else DSHaptics.Pattern.Tap) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        LazyColumn(
            Modifier.weight(1f), contentPadding = PaddingValues(DS.Space.screen, DS.Space.l, DS.Space.screen, DS.Space.xl), verticalArrangement = Arrangement.spacedBy(DS.Space.xl),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            item { Box(Modifier.dsTile(mode.swatch).padding(DS.Space.l)) { ModeIllustration(mode, 132.dp) } }
            item {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                    val size = format.bytes(saved)
                    DSFittingText(
                        when {
                            saved > 0 -> if (!isVideo) "−$size" else stringResource(if (run.originalsDeleted) R.string.freed else R.string.you_can_free_up_2, size)
                            run.outcome == RunState.Outcome.Declined -> stringResource(R.string.photos_not_replaced)
                            run.outcome == RunState.Outcome.Cancelled -> stringResource(R.string.cancelled_2)
                            run.outcome == RunState.Outcome.Failed || run.failed > 0 -> stringResource(R.string.didnt_work)
                            else -> stringResource(R.string.already_optimal_2)
                        },
                        DS.Type.display, color = if (saved > 0) DS.Palette.accentInk else DS.Palette.textPrimary, align = TextAlign.Center, maxLines = 2,
                    )
                    DSText(summary(run, isVideo), DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center)
                    // Nothing is freed until the originals go: said right under the figure.
                    if (isVideo && run.done.isNotEmpty()) {
                        DSText(
                            stringResource(
                                if (run.originalsDeleted) R.string.the_originals_are_in_trash_you
                                else R.string.the_compressed_copies_are_already_in,
                            ),
                            DS.Type.callout, color = DS.Palette.textSecondary, align = TextAlign.Center,
                        )
                    }
                }
            }
            run.comparable.firstOrNull()?.takeIf { isVideo }?.let { first ->
                item { CompareTeaser(first.item, run.comparable.size) { haptics.play(DSHaptics.Pattern.Tap); comparing = first.id } }
            }
            if (run.jobs.isNotEmpty() && run.outcome != RunState.Outcome.Cancelled) {
                item {
                    Column(Modifier.fillMaxWidth().dsSurface().padding(DS.Space.m), Arrangement.spacedBy(DS.Space.s)) {
                        for (job in run.jobs) {
                            val canCompare = isVideo && run.comparable.any { it.id == job.id }
                            JobRow(job, if (canCompare) Modifier.dsPressable { haptics.play(DSHaptics.Pattern.Tap); comparing = job.id } else Modifier, canCompare)
                        }
                    }
                }
            }
            val note = when {
                isVideo -> null
                run.outcome == RunState.Outcome.Declined ->
                    if (run.removesMotion) R.string.the_originals_are_untouched_if_you_dont
                    else R.string.the_originals_are_untouched_if_you
                saved > 0 -> R.string.photos_are_in_the_same_place
                else -> null
            }
            if (note != null) {
                item {
                    Row(Modifier.fillMaxWidth().padding(horizontal = DS.Space.xs), Arrangement.spacedBy(DS.Space.s)) {
                        DSIcon(DSGlyph.Shield, size = 20.dp, color = Swatch.Keep.ink)
                        DSText(stringResource(note), DS.Type.caption, color = DS.Palette.textSecondary)
                    }
                }
            }
        }
        DSBottomBar(spacing = DS.Space.s) {
            val done = { haptics.play(DSHaptics.Pattern.Tap); onDone() }
            when {
                isVideo && run.done.isNotEmpty() && !run.originalsDeleted -> {
                    DSPrimaryButton(
                        stringResource(R.string.delete_originals), { model.deleteOriginals { haptics.play(DSHaptics.Pattern.Delete) } }, swatch = Swatch.Delete,
                        enabled = !run.isDeletingOriginals, isLoading = run.isDeletingOriginals,
                    )
                    DSSecondaryButton(stringResource(R.string.keep_originals), done)
                }
                run.outcome == RunState.Outcome.Declined -> {
                    DSPrimaryButton(pluralStringResource(R.plurals.replace_photos, run.ready.size, run.ready.size), { model.retry() }, icon = DSGlyph.Swap)
                    DSSecondaryButton(stringResource(R.string.dont_replace), done)
                }
                !isVideo && saved > 0 -> {
                    DSPrimaryButton(stringResource(R.string.done), done)
                    DSSecondaryButton(stringResource(R.string.view_in_photos), { model.openGallery() })
                }
                else -> DSSecondaryButton(stringResource(R.string.done), done)
            }
        }
    }
    comparing?.let { start -> DSCover({ comparing = null }) { VideoCompare(run.comparable, start) { comparing = null } } }
}

@Composable
private fun summary(run: RunState, isVideo: Boolean): String {
    if (run.outcome == RunState.Outcome.Declined) {
        return stringResource(
            if (run.removesMotion) R.string.your_library_hasnt_changed_the_copies
            else R.string.your_library_hasnt_changed_the_compressed,
        )
    }
    if (run.outcome == RunState.Outcome.Cancelled) return stringResource(if (isVideo) R.string.nothing_changed_all_videos_are_still else R.string.nothing_changed_all_photos_are_still)
    val done = run.done.size
    val parts = buildList {
        if (done > 0) add(if (isVideo) pluralStringResource(R.plurals.videos_compressed, done, done) else pluralStringResource(R.plurals.photos_replaced, done, done))
        if (run.skipped > 0) add(stringResource(R.string.already_optimal, run.skipped))
        if (run.failed > 0) add(stringResource(R.string.failed, run.failed))
        if (run.cancelled > 0) add(stringResource(R.string.cancelled, run.cancelled))
    }
    return if (parts.isEmpty()) stringResource(if (isVideo) R.string.your_videos_are_already_compressed_efficiently else R.string.your_photos_are_already_compressed_efficiently)
    else parts.joinToString(" · ").replaceFirstChar { it.uppercase() }
}

/** One item of a run: thumbnail, details, and before → after or a small ring while it works. */
@Composable
private fun JobRow(job: CompressJob, modifier: Modifier = Modifier, opensComparison: Boolean = false) {
    val format = dsFormat
    val item = job.item
    val size = format.bytes(item.bytes)
    Row(modifier.fillMaxWidth(), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
        MediaThumb(item, Modifier.size(48.dp), 48.dp, showsBadges = false)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            val source = if (item.isVideo) DSFormat.resolution(minOf(item.width, item.height)) else format.megapixels(item.megapixels)
            val kind = if (item.isVideo) DSFormat.duration(item.durationMs) else stringResource(if (item.isScreenshot) R.string.screenshot else R.string.photo_2)
            val output = job.output?.takeIf { it != source && job.newBytes != null }
            DSText("$kind · $source" + if (output != null) " → $output" else "", DS.Type.callout.copy(fontFeatureSettings = "tnum"), maxLines = 1, weight = FontWeight.SemiBold)
            DSText(
                when (val state = job.state) {
                    is CompressJob.State.Ready -> "$size → ${format.bytes(state.bytes)}"
                    is CompressJob.State.Done -> "$size → ${format.bytes(state.bytes)}"
                    CompressJob.State.Skipped -> stringResource(R.string.already_optimally_compressed)
                    is CompressJob.State.Failed -> stringResource(state.error.message)
                    CompressJob.State.Cancelled -> stringResource(R.string.cancelled_2)
                    CompressJob.State.Waiting -> "$size · ${stringResource(R.string.queued)}"
                    is CompressJob.State.Working -> if (state.progress > 0 && item.isVideo) stringResource(R.string.compressing_2, (state.progress * 100).toInt()) else stringResource(R.string.compressing_3)
                },
                DS.Type.caption, color = DS.Palette.textSecondary, maxLines = 1,
            )
        }
        when (job.state) {
            is CompressJob.State.Working -> DSMiniRing(maxOf(0.04f, job.progress), Modifier.size(22.dp), lineWidth = 3.dp)
            is CompressJob.State.Ready, is CompressJob.State.Done -> DSText(
                DSFormat.reduction(job.savedBytes.toDouble() / item.bytes.coerceAtLeast(1)), DS.Type.rounded(13, digits = true),
                Modifier.background(Swatch.Keep.soft, CircleShape).padding(horizontal = DS.Space.xs, vertical = DS.Space.xxs), Swatch.Keep.ink, maxLines = 1,
            )
            CompressJob.State.Skipped -> DSIcon(DSGlyph.Feather, size = 20.dp, color = DS.Palette.textTertiary)
            is CompressJob.State.Failed -> DSIcon(DSGlyph.Warning, size = 20.dp, color = Swatch.Delete.ink)
            else -> Unit
        }
        if (opensComparison) DSIcon(DSGlyph.ChevronRight, size = 13.dp, weight = 0.15f, color = DS.Palette.textTertiary)
    }
}

/** Invitation to check the quality: the video split down the middle, as the comparison will show it. */
@Composable
private fun CompareTeaser(video: MediaItem, count: Int, onClick: () -> Unit) {
    Column(Modifier.dsPressable(onClick = onClick).fillMaxWidth().dsSurface().clip(DS.Shape.l)) {
        Box(Modifier.fillMaxWidth().height(150.dp)) {
            MediaImage(video, 320.dp, Modifier.fillMaxSize())
            CompareDivider(0.5f)
            CompareTag(stringResource(R.string.before), "", isAccent = false, Modifier.align(Alignment.TopStart))
            CompareTag(stringResource(R.string.after), "", isAccent = true, Modifier.align(Alignment.TopEnd))
        }
        Row(Modifier.padding(DS.Space.m), Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                DSText(stringResource(R.string.compare_the_quality), DS.Type.headline)
                DSText(
                    if (count > 1) stringResource(R.string.original_and_compressed_copy_side_by, count)
                    else stringResource(R.string.original_and_compressed_copy_side_by_side),
                    DS.Type.caption, color = DS.Palette.textSecondary,
                )
            }
            Box(Modifier.size(36.dp).background(DS.Palette.accent, CircleShape), Alignment.Center) { DSIcon(DSGlyph.PlayFill, size = 15.dp, color = Color.White) }
        }
    }
}
