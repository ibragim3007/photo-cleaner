package com.cleanme.core.ui.video

import android.net.Uri
import androidx.annotation.OptIn
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.ui.compose.ContentFrame
import com.cleanme.core.designsystem.DS
import com.cleanme.core.designsystem.DSHaptics
import com.cleanme.core.designsystem.LocalHaptics
import com.cleanme.core.designsystem.component.DSPhotoButton
import com.cleanme.core.designsystem.component.DSText
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.resources.DSFormat
import com.cleanme.core.resources.R
import kotlin.math.abs
import kotlinx.coroutines.delay

/** A player as the screens see it: position, length, play and pause. */
@Stable
class VideoPlayerState internal constructor(internal val player: ExoPlayer) {
    var isPlaying by mutableStateOf(false)
        internal set

    /** 0…1. */
    var progress by mutableFloatStateOf(0f)
        internal set
    var durationMs by mutableStateOf(0L)
        internal set
    var isReady by mutableStateOf(false)
        internal set
    internal var isScrubbing = false

    fun toggle() {
        if (player.isPlaying) player.pause() else {
            if (player.playbackState == Player.STATE_ENDED) player.seekTo(0)
            player.play()
        }
    }

    /** Follows a finger: quick jumps to the nearest frames, exact once it lets go. */
    @OptIn(UnstableApi::class)
    fun scrub(to: Float, isFinal: Boolean) {
        if (durationMs <= 0) return
        progress = to.coerceIn(0f, 1f)
        player.setSeekParameters(if (isFinal) SeekParameters.EXACT else SeekParameters.CLOSEST_SYNC)
        player.seekTo((progress * durationMs).toLong())
    }
}

/** A player for [uri], alive while the composable is. Plays when [isActive], pauses with the app. */
@Composable
fun rememberVideoPlayer(uri: Uri, isActive: Boolean, isMuted: Boolean, loops: Boolean = true): VideoPlayerState {
    val context = LocalContext.current
    val state = remember(uri) {
        VideoPlayerState(
            ExoPlayer.Builder(context.applicationContext).build().apply {
                setMediaItem(MediaItem.fromUri(uri))
                repeatMode = if (loops) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
                volume = if (isMuted) 0f else 1f
                prepare()
            },
        )
    }
    DisposableEffect(state) {
        val listener = object : Player.Listener {
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                state.isPlaying = isPlaying
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_READY) state.durationMs = state.player.duration.takeIf { it != C.TIME_UNSET } ?: 0
            }

            override fun onRenderedFirstFrame() {
                state.isReady = true
            }
        }
        state.player.addListener(listener)
        onDispose {
            state.player.removeListener(listener)
            state.player.release()
        }
    }
    LaunchedEffect(state, isMuted) { state.player.volume = if (isMuted) 0f else 1f }
    LaunchedEffect(state, isActive) { if (isActive) state.player.play() else state.player.pause() }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) { state.player.pause() }
    val active by rememberUpdatedState(isActive)
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { if (active) state.player.play() }
    LaunchedEffect(state, state.isPlaying) {
        while (state.isPlaying) withFrameMillis {
            if (!state.isScrubbing && state.durationMs > 0) state.progress = state.player.currentPosition.toFloat() / state.durationMs
        }
    }
    return state
}

/**
 * Keeps [follower] on the same moment as [leader]: they start, pause and jump together, and a small
 * drift is caught up by speed rather than a visible jump.
 */
@Composable
fun KeepInStep(leader: VideoPlayerState, follower: VideoPlayerState) {
    LaunchedEffect(leader, follower) {
        while (true) {
            delay(if (leader.isPlaying) 120 else 40)
            val isMoving = leader.isPlaying && !leader.isScrubbing
            if (follower.player.playWhenReady != isMoving) follower.player.playWhenReady = isMoving
            if (follower.player.playbackState != Player.STATE_READY) continue
            val drift = leader.player.currentPosition - follower.player.currentPosition
            when {
                abs(drift) > if (isMoving) 220 else 30 -> follower.player.seekTo(leader.player.currentPosition)
                isMoving -> follower.player.setPlaybackSpeed(1 + (drift / 600f).coerceIn(-0.2f, 0.2f))
            }
        }
    }
}

@OptIn(UnstableApi::class)
@Composable
fun VideoSurface(state: VideoPlayerState, modifier: Modifier = Modifier, scale: ContentScale = ContentScale.Fit, showsControls: Boolean = false) {
    Box(modifier) {
        ContentFrame(state.player, Modifier.fillMaxSize(), contentScale = scale, shutter = {})
        if (showsControls) {
            Row(
                Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(horizontal = DS.Space.screen).padding(bottom = 88.dp),
                Arrangement.spacedBy(DS.Space.s), Alignment.CenterVertically,
            ) {
                DSPhotoButton(if (state.isPlaying) DSGlyph.PauseFill else DSGlyph.PlayFill, stringResource(if (state.isPlaying) R.string.pause else R.string.play), state::toggle)
                VideoTimeline(state, Modifier.weight(1f), tint = DS.Palette.accent)
                DSText(DSFormat.duration((state.progress * state.durationMs).toLong()), DS.Type.rounded(13, digits = true))
            }
        }
    }
}

/** A thin timeline that grows under the finger. Its drags never reach the card or pager below. */
@Composable
fun VideoTimeline(state: VideoPlayerState, modifier: Modifier = Modifier, tint: Color = Color.White, onScrub: (Boolean) -> Unit = {}) {
    val haptics = LocalHaptics.current
    var isHeld by remember { mutableStateOf(false) }
    val scrubbed by rememberUpdatedState(onScrub)
    Canvas(
        modifier.fillMaxWidth().height(36.dp).pointerInput(state) {
            awaitEachGesture {
                val down = awaitFirstDown()
                down.consume()
                val wasPlaying = state.isPlaying
                isHeld = true
                state.isScrubbing = true
                scrubbed(true)
                haptics.play(DSHaptics.Pattern.Scrub)
                state.player.pause()
                state.scrub(down.position.x / size.width, isFinal = false)
                var last = down.position.x
                drag(down.id) {
                    it.consume()
                    last = it.position.x
                    state.scrub(last / size.width, isFinal = false)
                }
                state.scrub(last / size.width, isFinal = true)
                haptics.play(DSHaptics.Pattern.Scrub)
                isHeld = false
                state.isScrubbing = false
                scrubbed(false)
                if (wasPlaying) state.player.play()
            }
        },
    ) {
        val h = (if (isHeld) 8.dp else 4.dp).toPx()
        val y = (size.height - h) / 2
        drawRoundRect(tint.copy(alpha = 0.35f), Offset(0f, y), Size(size.width, h), CornerRadius(h / 2))
        drawRoundRect(tint, Offset(0f, y), Size(maxOf(h, size.width * state.progress), h), CornerRadius(h / 2))
        if (isHeld) drawCircle(tint, 9.dp.toPx(), Offset(size.width * state.progress, size.height / 2))
    }
}
