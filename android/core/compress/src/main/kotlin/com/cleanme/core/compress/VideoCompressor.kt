package com.cleanme.core.compress

import android.content.Context
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.container.Mp4TimestampData
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.InAppMp4Muxer
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import com.cleanme.core.common.AppDispatchers
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Re-encodes a video to HEVC at an exact bitrate and size on the phone's hardware encoder. Rotation,
 * the capture date and the place stay; audio is copied untouched. Phones without an HEVC encoder
 * fall back to H.264.
 */
@Singleton
class VideoCompressor @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val dispatchers: AppDispatchers,
) {
    suspend fun probe(uri: Uri, bytes: Long): VideoProbe? = withContext(dispatchers.io) { VideoProbe.load(context, uri, bytes) }

    /** Writes the lighter copy to [output]. Cancelling stops the encoder and deletes the file. */
    @OptIn(UnstableApi::class)
    suspend fun compress(uri: Uri, plan: VideoPlan, probe: VideoProbe, takenAt: Long, output: File, onProgress: (Float) -> Unit): CompressedFile =
        // Media3 wants one thread with a looper for its whole life.
        withContext(dispatchers.main) {
            val done = CompletableDeferred<Unit>()
            val transformer = Transformer.Builder(context)
                .setVideoMimeType(MimeTypes.VIDEO_H265)
                .setEncoderFactory(
                    DefaultEncoderFactory.Builder(context)
                        .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(plan.bitrate).build())
                        .setEnableFallback(true)
                        .build(),
                )
                .setMuxerFactory(
                    InAppMp4Muxer.Factory { entries ->
                        // The date puts the copy in the original's place in the gallery.
                        entries.removeAll { it is Mp4TimestampData }
                        val time = Mp4TimestampData.unixTimeToMp4TimeSeconds(takenAt)
                        entries.add(Mp4TimestampData(time, time))
                    },
                )
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, result: ExportResult) {
                        done.complete(Unit)
                    }

                    override fun onError(composition: Composition, result: ExportResult, exception: ExportException) {
                        done.completeExceptionally(CompressException(CompressError.Unknown, exception))
                    }
                })
                .build()
            val effects = if (plan.width == probe.width && plan.height == probe.height) {
                Effects.EMPTY
            } else {
                Effects(emptyList(), listOf(Presentation.createForShortSide(plan.shortSide)))
            }
            val item = EditedMediaItem.Builder(MediaItem.fromUri(uri)).setEffects(effects).build()
            val progress = launch {
                val holder = ProgressHolder()
                while (true) {
                    delay(250)
                    if (transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) onProgress(holder.progress / 100f)
                }
            }
            try {
                transformer.start(item, output.path)
                done.await()
                onProgress(1f)
                CompressedFile(output, "video/mp4", "mp4")
            } catch (failure: Throwable) {
                transformer.cancel()
                output.delete()
                throw failure
            } finally {
                progress.cancel()
            }
        }
}
