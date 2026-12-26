package com.cleanme.feature.compress

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.DSTheme
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSIconButton
import com.cleanme.core.designsystem.component.DSIconText
import com.cleanme.core.designsystem.component.DSSpinner
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.media.mediaUri
import com.cleanme.core.media.uri
import com.cleanme.core.model.MediaKind
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import com.cleanme.core.ui.LocalSeenFlags
import com.cleanme.core.ui.compare.CompareDivider
import com.cleanme.core.ui.compare.CompareTag
import com.cleanme.core.ui.media.MediaImage
import com.cleanme.core.ui.media.MediaThumb
import com.cleanme.core.ui.video.KeepInStep
import com.cleanme.core.ui.video.VideoSurface
import com.cleanme.core.ui.video.VideoTimeline
import com.cleanme.core.ui.video.rememberVideoPlayer
import kotlinx.coroutines.launch

/**
 * Full-screen before and after: both videos play in step, the divider wipes between the original and
 * the copy, a double tap zooms into details. Several videos switch from the strip at the bottom.
 */
@Composable
internal fun VideoCompare(jobs: List<CompressJob>, startId: Long, onClose: () -> Unit) {
    val haptics = LocalHaptics.current
    val flags = LocalSeenFlags.current
    var id by remember { mutableLongStateOf(startId) }
    var isMuted by remember { mutableStateOf(true) }
    var showsHint by remember { mutableStateOf(!flags.isSeen(HINT)) }
    val job = jobs.firstOrNull { it.id == id } ?: jobs.firstOrNull() ?: return
    // Always dark, like any full-screen video viewer.
    DSTheme(dark = true) {
        Column(Modifier.fillMaxSize().background(Color.Black).statusBarsPadding().navigationBarsPadding(), Arrangement.spacedBy(DS.Space.m)) {
            Row(Modifier.fillMaxWidth().padding(horizontal = DS.Space.screen).padding(top = DS.Space.xs), verticalAlignment = Alignment.CenterVertically) {
                DSIconButton(DSGlyph.Cross, stringResource(R.string.close), onClose, size = 44.dp, ground = DS.Palette.surfaceMuted)
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    DSText(stringResource(R.string.before_and_after), DS.Type.headline)
                    if (jobs.size > 1) DSText(stringResource(R.string.of_2, jobs.indexOf(job) + 1, jobs.size), DS.Type.caption, color = DS.Palette.textSecondary)
                }
                DSIconButton(
                    if (isMuted) DSGlyph.SoundOff else DSGlyph.SoundOn, stringResource(if (isMuted) R.string.unmute else R.string.mute), { haptics.play(DSHaptics.Pattern.Tap); isMuted = !isMuted },
                    size = 44.dp, ground = DS.Palette.surfaceMuted,
                )
            }
            key(job.id) {
                Comparison(job, isMuted, showsHint) {
                    if (showsHint) flags.markSeen(HINT)
                    showsHint = false
                }
            }
            if (jobs.size > 1) {
                LazyRow(contentPadding = PaddingValues(horizontal = DS.Space.screen), horizontalArrangement = Arrangement.spacedBy(DS.Space.xs)) {
                    items(jobs, key = { it.id }) { other ->
                        val isSelected = other.id == job.id
                        MediaThumb(
                            other.item,
                            Modifier.dsPressable { haptics.play(DSHaptics.Pattern.Tap); id = other.id }.size(48.dp).alpha(if (isSelected) 1f else 0.6f)
                                .border(if (isSelected) 3.dp else 0.dp, if (isSelected) DS.Palette.accent else Color.Transparent, DS.Shape.m),
                            48.dp, showsBadges = false,
                        )
                    }
                }
            }
        }
    }
}

private const val HINT = "videoCompare"

@Composable
private fun ColumnScope.Comparison(job: CompressJob, isMuted: Boolean, showsHint: Boolean, onInteract: () -> Unit) {
    val format = dsFormat
    val haptics = LocalHaptics.current
    val scope = rememberCoroutineScope()
    val item = job.item
    val before = rememberVideoPlayer(item.uri, isActive = true, isMuted = true)
    val after = rememberVideoPlayer(mediaUri(job.copyId ?: item.id, MediaKind.Video), isActive = true, isMuted = isMuted)
    KeepInStep(leader = after, follower = before)
    var split by remember { mutableFloatStateOf(0.5f) }
    var origin by remember { mutableStateOf(TransformOrigin.Center) }
    val zoom = remember { Animatable(1f) }
    Box(Modifier.weight(1f).fillMaxWidth().padding(horizontal = DS.Space.screen), Alignment.Center) {
        Box(
            Modifier.aspectRatio(item.aspectRatio, matchHeightConstraintsFirst = item.aspectRatio < 1).clip(DS.Shape.xl).background(DS.Palette.surfaceMuted)
                .pointerInput(Unit) {
                    detectTapGestures(onDoubleTap = { at ->
                        onInteract()
                        haptics.play(DSHaptics.Pattern.Select)
                        if (zoom.value == 1f) origin = TransformOrigin(at.x / size.width, at.y / size.height)
                        scope.launch { zoom.animateTo(if (zoom.targetValue > 1f) 1f else 2.5f, DS.Motion.standard()) }
                    })
                }
                .pointerInput(Unit) {
                    detectHorizontalDragGestures(onDragStart = { onInteract(); haptics.play(DSHaptics.Pattern.Tap) }) { change, _ ->
                        change.consume()
                        split = (change.position.x / size.width).coerceIn(0.04f, 0.96f)
                    }
                },
            Alignment.Center,
        ) {
            val zoomed = Modifier.fillMaxSize().graphicsLayer { scaleX = zoom.value; scaleY = zoom.value; transformOrigin = origin }
            MediaImage(item, 480.dp, zoomed)
            VideoSurface(after, zoomed, ContentScale.Fit)
            // The original only shows left of the divider.
            Box(Modifier.fillMaxSize().graphicsLayer { clip = true; shape = LeftOf(split) }) { VideoSurface(before, zoomed, ContentScale.Fit) }
            if (!before.isReady || !after.isReady) DSSpinner(size = 32.dp, color = Color.White)
            CompareDivider(split)
            CompareTag(
                stringResource(R.string.before), DSFormat.resolution(minOf(item.width, item.height)), isAccent = false, Modifier.align(Alignment.TopStart).alpha(if (split > 0.22f) 1f else 0f),
            )
            CompareTag(stringResource(R.string.after), job.output ?: "", isAccent = true, Modifier.align(Alignment.TopEnd).alpha(if (split < 0.78f) 1f else 0f))
        }
    }
    if (showsHint) {
        DSIconText(
            DSGlyph.Compare, stringResource(R.string.drag_the_slider_double_tap_to), DS.Type.caption, Modifier.align(Alignment.CenterHorizontally), DS.Palette.textSecondary, gap = DS.Space.xs,
        )
    }
    Column(Modifier.padding(horizontal = DS.Space.screen), Arrangement.spacedBy(DS.Space.s)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                DSText(stringResource(R.string.file_size), DS.Type.overline, color = DS.Palette.textSecondary)
                Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.xs), verticalAlignment = Alignment.CenterVertically) {
                    DSText(format.bytes(item.bytes), DS.Type.cardTitle.copy(textDecoration = TextDecoration.LineThrough, fontFeatureSettings = "tnum"), color = DS.Palette.textSecondary)
                    DSIcon(DSGlyph.ArrowRight, size = 14.dp, weight = 0.14f, color = DS.Palette.textTertiary)
                    DSText(format.bytes(job.newBytes ?: item.bytes), DS.Type.cardTitle.copy(fontFeatureSettings = "tnum"), color = DS.Palette.accentInk)
                }
            }
            DSText(
                DSFormat.reduction(job.savedBytes.toDouble() / item.bytes.coerceAtLeast(1)), DS.Type.headline,
                Modifier.background(Swatch.Keep.soft, CircleShape).padding(horizontal = DS.Space.s, vertical = 6.dp), Swatch.Keep.ink,
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(DS.Space.s), verticalAlignment = Alignment.CenterVertically) {
            DSIconButton(
                if (after.isPlaying) DSGlyph.PauseFill else DSGlyph.PlayFill, stringResource(if (after.isPlaying) R.string.pause else R.string.play),
                { haptics.play(DSHaptics.Pattern.Tap); after.toggle() }, size = 44.dp, ground = DS.Palette.accent, ink = Color.White, iconSize = 18.dp,
            )
            VideoTimeline(after, Modifier.weight(1f), DS.Palette.accent)
            DSText(DSFormat.duration((after.progress * after.durationMs).toLong()), DS.Type.rounded(13, FontWeight.SemiBold, digits = true), color = DS.Palette.textSecondary)
        }
    }
}

/** The part of a box left of [split]. */
private data class LeftOf(private val split: Float) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density) = Outline.Rectangle(Rect(0f, 0f, size.width * split, size.height))
}
