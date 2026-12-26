package com.cleanme.core.ui.scan

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.analysis.ScanProgress
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSMenuItem
import com.cleanme.core.designsystem.component.DSPrimaryButton
import com.cleanme.core.designsystem.component.DSProgressRing
import com.cleanme.core.designsystem.component.DSSelectionCheck
import com.cleanme.core.designsystem.component.DSSheet
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.dsRowClick
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.mode.ModeGround
import com.cleanme.core.ui.mode.ModeIllustration
import com.cleanme.core.ui.mode.glyph
import com.cleanme.core.ui.mode.swatch
import com.cleanme.core.ui.premium.proIcon

/** The progress screen of a library scan: a ring, the phase the scanner is in, and how far it is. */
@Composable
fun ScanProgressView(
    mode: AppMode,
    progress: ScanProgress,
    modifier: Modifier = Modifier,
    /** Still in line behind another job: what it waits for, in the genitive. */
    waitingBehind: String? = null,
    /** The library was checked before; only what's new since is looked at. */
    isRecheck: Boolean = false,
) {
    val format = dsFormat
    Column(
        modifier.fillMaxSize().padding(horizontal = DS.Space.xl).semantics(mergeDescendants = true) { },
        Arrangement.spacedBy(DS.Space.l, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        DSProgressRing(progress.overall, Modifier.size(128.dp), mode.swatch, 10.dp) { ModeIllustration(mode, 72.dp, ground = ModeGround.Surface) }
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(DS.Space.xxs)) {
            DSText(
                stringResource(if (waitingBehind != null) R.string.queued else if (isRecheck) R.string.checking_new_photos else progress.phase.title), DS.Type.title,
                align = TextAlign.Center,
            )
            DSText(
                when {
                    waitingBehind != null -> stringResource(R.string.starts_after, waitingBehind)
                    progress.total > 0 -> stringResource(R.string.of_2, progress.done, progress.total)
                    else -> "${format.number((progress.overall * 100).toInt())}%"
                },
                DS.Type.callout.copy(fontFeatureSettings = "tnum"), color = DS.Palette.textSecondary, align = TextAlign.Center,
            )
        }
        DSIconText(
            if (progress.isCooling) DSGlyph.Warning else DSGlyph.Shield,
            stringResource(if (progress.isCooling) R.string.your_phone_is_warm_so_were else R.string.photos_never_leave_your_phone),
            DS.Type.caption, Modifier.background(DS.Palette.surfaceMuted, CircleShape).padding(horizontal = DS.Space.s, vertical = 6.dp),
            if (progress.isCooling) Swatch.Amber.ink else DS.Palette.textSecondary, gap = 6.dp,
        )
    }
}

private val ScanProgress.Phase.title: Int
    get() = when (this) {
        ScanProgress.Phase.Reading -> R.string.reading_your_library
        ScanProgress.Phase.Fingerprinting -> R.string.studying_your_photos
        ScanProgress.Phase.Comparing -> R.string.comparing_shots
        ScanProgress.Phase.Ranking -> R.string.picking_the_best_ones
        ScanProgress.Phase.Analyzing -> R.string.looking_for_bad_shots
        ScanProgress.Phase.Checking -> R.string.double_checking_blurry_shots
    }

/** The same in one line, for the snackbar and the notification. */
fun ScanProgress.detail(strings: Strings): String = when {
    isCooling -> strings.get(R.string.your_phone_is_cooling_down_so)
    phase == ScanProgress.Phase.Fingerprinting -> if (total > 0) strings.get(R.string.analyzing_photos_of, done, total) else strings.get(R.string.analyzing_photos)
    phase == ScanProgress.Phase.Analyzing -> if (total > 0) strings.get(R.string.checking_of, done, total) else strings.get(R.string.checking_photos)
    phase == ScanProgress.Phase.Checking -> strings.get(R.string.double_checking_results)
    else -> strings.get(phase.title)
}

/** The capsule over the grid's bottom edge: what's ticked, and one red button. */
@Composable
fun SelectionDeleteBar(count: Int, detail: String, isDeleting: Boolean, onDelete: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true) {
    Row(
        modifier.navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.xs).fillMaxWidth()
            .background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape)
            .padding(start = DS.Space.l, end = 6.dp, top = 6.dp, bottom = 6.dp),
        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            DSText(pluralStringResource(R.plurals.photos, count, count), DS.Type.headline.copy(fontFeatureSettings = "tnum"), maxLines = 1)
            DSFittingText(detail, DS.Type.caption, color = DS.Palette.textSecondary, minScale = 0.8f)
        }
        DSPrimaryButton(
            stringResource(R.string.delete_2), onDelete, Modifier.width(IntrinsicSize.Max), Swatch.Delete, proIcon(DSGlyph.Trash), enabled = enabled && !isDeleting,
            isLoading = isDeleting,
        )
    }
}

/**
 * A photo that is ticked for deletion or not. No colored borders: the check and the dimming carry the
 * state, and the size shows only on ticked photos, where it's what you'll get back.
 */
@Composable
fun SelectablePhotoCard(
    item: MediaItem,
    isSelected: Boolean,
    onToggle: () -> Unit,
    onLongPress: () -> Unit,
    modifier: Modifier = Modifier,
    /** The one the app suggests keeping. */
    isBest: Boolean = false,
    label: String = stringResource(R.string.photo_2),
) {
    val haptics = LocalHaptics.current
    val shown by animateFloatAsState(if (isSelected) 1f else 0f, DS.Motion.springOf(0.3f, 0.68f), label = "ticked")
    val state = stringResource(if (isSelected) R.string.will_be_deleted else R.string.will_stay)
    Box(
        modifier.aspectRatio(3f / 4).graphicsLayer { scaleX = 1 - 0.05f * shown; scaleY = scaleX }.clip(DS.Shape.l).background(DS.Palette.surfaceMuted)
            .semantics { contentDescription = label; stateDescription = state; selected = isSelected }
            .combinedClickable(onLongClick = { haptics.play(DSHaptics.Pattern.Save); onLongPress() }) { haptics.play(DSHaptics.Pattern.Tap); onToggle() },
    ) {
        MediaImage(item, 200.dp, Modifier.fillMaxSize())
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = 0.5f * shown }.background(DS.Palette.scrim))
        if (isBest) {
            DSIconText(
                DSGlyph.Sparkle, stringResource(R.string.best), DS.Type.rounded(11),
                Modifier.padding(DS.Space.xs).background(DS.Palette.scrim, CircleShape).padding(start = 7.dp, end = 9.dp, top = 4.dp, bottom = 4.dp), Color.White, 12.dp,
            )
        }
        if (isSelected) {
            DSText(
                dsFormat.bytes(item.bytes), DS.Type.rounded(11, digits = true),
                Modifier.align(Alignment.BottomStart).padding(DS.Space.xs).background(DS.Palette.scrim, CircleShape).padding(horizontal = 7.dp, vertical = 4.dp), Color.White, maxLines = 1,
            )
        }
        DSSelectionCheck(isSelected, Modifier.align(Alignment.BottomEnd).padding(DS.Space.xs), Swatch.Delete, 28.dp)
    }
}

/** What a long press on a photo offers: a large look at it and a few actions. */
@Composable
fun PhotoActionsSheet(item: MediaItem, onDismiss: () -> Unit, actions: List<DSMenuItem>) {
    DSSheet(onDismiss) {
        Column(Modifier.padding(horizontal = DS.Space.screen).padding(bottom = DS.Space.s), Arrangement.spacedBy(DS.Space.s), Alignment.CenterHorizontally) {
            Box(Modifier.heightIn(max = 340.dp).aspectRatio(item.aspectRatio.coerceIn(0.5f, 2f)).clip(DS.Shape.l).background(DS.Palette.surfaceMuted)) {
                MediaImage(item, 340.dp, Modifier.fillMaxSize(), ContentScale.Crop)
            }
            Column(Modifier.fillMaxWidth()) {
                for (action in actions) {
                    Row(
                        Modifier.fillMaxWidth().clip(DS.Shape.m).dsRowClick { onDismiss(); action.onClick() }.padding(DS.Space.s),
                        Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
                    ) {
                        val ink = if (action.isDestructive) Swatch.Delete.ink else DS.Palette.textPrimary
                        DSIcon(action.glyph, size = 22.dp, weight = 0.1f, color = ink)
                        DSText(action.title, DS.Type.headline, color = ink)
                    }
                }
            }
        }
    }
}
