package com.cleanme.core.ui.media

import androidx.annotation.StringRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.component.DSFittingText
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.component.DSTopBar
import com.cleanme.core.designsystem.dsFormat
import com.cleanme.core.designsystem.dsPressable
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.designsystem.illustration.DSIcon
import com.cleanme.core.media.uri
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.R
import com.cleanme.core.ui.video.VideoSurface
import com.cleanme.core.ui.video.rememberVideoPlayer
import kotlinx.coroutines.launch

class MediaViewerAction(
    val glyph: DSGlyph,
    @param:StringRes val title: Int,
    val isDestructive: Boolean = false,
    val onClick: (MediaItem) -> Unit,
)

/** Full-screen pager: pinch or double-tap to zoom, videos play, a tap hides the controls. */
@Composable
fun MediaViewer(items: List<MediaItem>, startId: Long, onClose: () -> Unit, actions: List<MediaViewerAction> = emptyList()) {
    if (items.isEmpty()) {
        LaunchedEffect(Unit) { onClose() }
        return
    }
    val pager = rememberPagerState(items.indexOfFirst { it.id == startId }.coerceAtLeast(0)) { items.size }
    var showsChrome by remember { mutableStateOf(true) }
    val current = items.getOrNull(pager.currentPage) ?: items.last()
    Box(Modifier.fillMaxSize().background(if (showsChrome) DS.Palette.background else Color.Black)) {
        HorizontalPager(pager, Modifier.fillMaxSize(), key = { items.getOrNull(it)?.id ?: it }) { page ->
            val item = items.getOrNull(page) ?: return@HorizontalPager
            if (item.isVideo) {
                val player = rememberVideoPlayer(item.uri, isActive = page == pager.settledPage, isMuted = false, loops = false)
                VideoSurface(player, Modifier.fillMaxSize(), showsControls = true)
            } else {
                val window = LocalWindowInfo.current.containerSize
                val side = with(LocalDensity.current) { maxOf(window.width, window.height).toDp() }
                ZoomBox({ showsChrome = !showsChrome }) { MediaImage(item, side * 1.5f, Modifier.fillMaxSize(), ContentScale.Fit) }
            }
        }
        AnimatedVisibility(showsChrome, enter = fadeIn(), exit = fadeOut()) {
            DSTopBar("", onClose, titleContent = {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    DSText(dsFormat.shortDate(current.takenAt), DS.Type.rounded(16, FontWeight.SemiBold), maxLines = 1)
                    DSText(
                        dsFormat.bytes(current.bytes) + if (items.size > 1) " · " + stringResource(R.string.of_2, pager.currentPage + 1, items.size) else "",
                        DS.Type.caption, color = DS.Palette.textSecondary, maxLines = 1,
                    )
                }
            })
        }
        AnimatedVisibility(showsChrome && actions.isNotEmpty(), Modifier.align(Alignment.BottomCenter), fadeIn(), fadeOut()) {
            ActionCapsule(actions.map { action -> CapsuleAction(action.glyph, stringResource(action.title), action.isDestructive) { action.onClick(current) } })
        }
    }
}

class CapsuleAction(val glyph: DSGlyph, val title: String, val isDestructive: Boolean = false, val onClick: () -> Unit)

/** Actions in one flat capsule at the bottom, with labels under the icons: nothing to guess. */
@Composable
fun ActionCapsule(actions: List<CapsuleAction>, modifier: Modifier = Modifier, enabled: Boolean = true) {
    Row(
        modifier.navigationBarsPadding().padding(horizontal = DS.Space.screen, vertical = DS.Space.xs).fillMaxWidth()
            .graphicsLayer { alpha = if (enabled) 1f else DS.Alpha.disabled }
            .background(DS.Palette.surface, CircleShape).border(1.dp, DS.Palette.hairline, CircleShape).padding(DS.Space.xxs, DS.Space.xs),
    ) {
        for (action in actions) {
            val tint = if (action.isDestructive) Swatch.Delete.ink else DS.Palette.textPrimary
            Column(
                Modifier.weight(1f).heightIn(min = 48.dp).dsPressable(enabled, 0.9f, onClick = action.onClick),
                Arrangement.spacedBy(4.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
            ) {
                DSIcon(action.glyph, size = 22.dp, weight = 0.1f, color = tint)
                DSFittingText(action.title, DS.Type.rounded(11, FontWeight.SemiBold), color = tint, align = TextAlign.Center)
            }
        }
    }
}

/** Pinch and double-tap zoom. Lets a pager have the swipe while nothing is zoomed. */
@Composable
fun ZoomBox(onTap: () -> Unit, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val scope = rememberCoroutineScope()
    val scale = remember { Animatable(1f) }
    val offset = remember { Animatable(Offset.Zero, Offset.VectorConverter) }
    Box(
        modifier.fillMaxSize()
            .pointerInput(Unit) {
                detectTapGestures(
                    onTap = { onTap() },
                    onDoubleTap = { at ->
                        val target = if (scale.value > 1.01f) 1f else 2.5f
                        val center = Offset(size.width / 2f, size.height / 2f)
                        scope.launch { scale.animateTo(target, DS.Motion.standard()) }
                        scope.launch { offset.animateTo(if (target == 1f) Offset.Zero else (center - at) * (target - 1), DS.Motion.standard()) }
                    },
                )
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    do {
                        val event = awaitPointerEvent()
                        val isPinch = event.changes.count { it.pressed } >= 2
                        if (!isPinch && scale.value <= 1.01f) continue
                        val next = (scale.value * event.calculateZoom()).coerceIn(1f, 5f)
                        val center = Offset(size.width / 2f, size.height / 2f)
                        val centroid = event.calculateCentroid().takeIf { it != Offset.Unspecified } ?: center
                        val factor = next / scale.value
                        val moved = (offset.value + event.calculatePan()) * factor + (centroid - center) * (1 - factor)
                        val limit = Offset(size.width * (next - 1) / 2, size.height * (next - 1) / 2)
                        scope.launch {
                            scale.snapTo(next)
                            offset.snapTo(Offset(moved.x.coerceIn(-limit.x, limit.x), moved.y.coerceIn(-limit.y, limit.y)))
                        }
                        event.changes.forEach { it.consume() }
                    } while (event.changes.any { it.pressed })
                }
            }
            .graphicsLayer {
                scaleX = scale.value
                scaleY = scale.value
                translationX = offset.value.x
                translationY = offset.value.y
            },
    ) { content() }
}
