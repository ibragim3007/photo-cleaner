package com.cleanme.core.compress

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import com.cleanme.core.model.MediaItem
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** What the encoder needs to know about a source video. */
data class VideoProbe(
    val codec: Codec,
    /** Encoded frame size, before rotation. */
    val width: Int,
    val height: Int,
    val frameRate: Double,
    /** Video track bitrate, bits per second. */
    val bitrate: Double,
    val isHdr: Boolean,
    val durationMs: Long,
) {
    enum class Codec { Hevc, Av1, H264, Other }

    val shortSide: Int get() = min(width, height)
    val seconds: Double get() = durationMs / 1000.0

    companion object {
        /**
         * Best guess from the library's index alone, used until the real probe loads. Assumes an
         * efficient codec, so savings are never overpromised.
         */
        fun estimate(item: MediaItem): VideoProbe = VideoProbe(
            Codec.Hevc, item.width, item.height, 30.0, bitrate(item.bytes, item.durationMs), false, max(100, item.durationMs),
        )

        /** Reads the container's header. Blocks; `null` when the file has no video track. */
        fun load(context: Context, uri: Uri, bytes: Long): VideoProbe? {
            val extractor = MediaExtractor()
            try {
                extractor.setDataSource(context, uri, null)
                val format = (0 until extractor.trackCount).map(extractor::getTrackFormat)
                    .firstOrNull { it.getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true } ?: return null
                val duration = format.long(MediaFormat.KEY_DURATION)?.div(1000) ?: 0
                val transfer = format.int(MediaFormat.KEY_COLOR_TRANSFER)
                return VideoProbe(
                    codec = when (format.getString(MediaFormat.KEY_MIME)) {
                        MediaFormat.MIMETYPE_VIDEO_HEVC, MediaFormat.MIMETYPE_VIDEO_DOLBY_VISION -> Codec.Hevc
                        MediaFormat.MIMETYPE_VIDEO_AV1, MediaFormat.MIMETYPE_VIDEO_VP9 -> Codec.Av1
                        MediaFormat.MIMETYPE_VIDEO_AVC -> Codec.H264
                        else -> Codec.Other
                    },
                    width = format.int(MediaFormat.KEY_WIDTH) ?: 0,
                    height = format.int(MediaFormat.KEY_HEIGHT) ?: 0,
                    frameRate = format.int(MediaFormat.KEY_FRAME_RATE)?.takeIf { it in 1..960 }?.toDouble() ?: 30.0,
                    bitrate = format.int(MediaFormat.KEY_BIT_RATE)?.takeIf { it > 0 }?.toDouble() ?: bitrate(bytes, duration),
                    isHdr = transfer == MediaFormat.COLOR_TRANSFER_HLG || transfer == MediaFormat.COLOR_TRANSFER_ST2084,
                    durationMs = duration,
                )
            } catch (_: Exception) {
                return null
            } finally {
                extractor.release()
            }
        }

        private fun bitrate(bytes: Long, durationMs: Long) = bytes * 8.0 / max(0.1, durationMs / 1000.0) * 0.95
        private fun MediaFormat.int(key: String) = if (containsKey(key)) runCatching { getInteger(key) }.getOrElse { runCatching { getFloat(key).toInt() }.getOrNull() } else null
        private fun MediaFormat.long(key: String) = if (containsKey(key)) runCatching { getLong(key) }.getOrNull() else null
    }
}

sealed interface VideoMode {
    /** Same resolution and frame rate; only a more efficient codec and bitrate. */
    data object Lossless : VideoMode

    /** Cuts this [share] (0.1…0.9) on top of [Lossless]; the resolution drops when needed. */
    data class Reduced(val share: Double) : VideoMode
}

/** The exact encoder settings for one video. */
data class VideoPlan(
    /** Output frame size, before rotation. */
    val width: Int,
    val height: Int,
    val bitrate: Int,
    val estimatedBytes: Long,
) {
    val shortSide: Int get() = min(width, height)

    companion object {
        /** Bits per pixel at which HEVC looks identical to the source. */
        private const val TRANSPARENT = 0.12

        /** Below this HEVC starts to fall apart, so the resolution drops instead. */
        private const val LOWEST = 0.035
        private const val LOWEST_BITRATE = 350_000.0

        /** Gains smaller than this aren't worth a re-encode. */
        const val MINIMUM_GAIN = 0.1

        /** `null` when re-encoding wouldn't help. */
        fun make(probe: VideoProbe, bytes: Long, mode: VideoMode): VideoPlan? {
            val source = probe.bitrate
            if (source <= 0 || probe.durationMs <= 0 || probe.width <= 0) return null
            val ceiling = TRANSPARENT * pixelRate(probe.width, probe.height, probe.frameRate)
            // HEVC needs about 40 % fewer bits than H.264 for the same picture.
            val efficient = when (probe.codec) {
                VideoProbe.Codec.Hevc, VideoProbe.Codec.Av1 -> source
                VideoProbe.Codec.H264, VideoProbe.Codec.Other -> source * 0.6
            }
            val lossless = minOf(efficient, ceiling, source)
            val target = when (mode) {
                VideoMode.Lossless -> lossless
                is VideoMode.Reduced -> min(lossless, max(LOWEST_BITRATE, lossless * (1 - mode.share.coerceIn(0.0, 0.95))))
            }
            if (target >= source * (1 - MINIMUM_GAIN)) return null
            val (width, height) = if (mode == VideoMode.Lossless) probe.width to probe.height else outputSize(probe, target)
            val estimated = max(bytes - (source - target) * probe.seconds / 8, bytes * 0.03)
            return VideoPlan(width, height, target.roundToInt(), estimated.toLong())
        }

        /** Largest standard resolution that still gets enough bits per pixel. */
        internal fun outputSize(probe: VideoProbe, bitrate: Double): Pair<Int, Int> {
            val tiers = listOf(probe.shortSide) + listOf(2160, 1440, 1080, 720, 540, 480, 360).filter { it < probe.shortSide - 1 }
            val sizes = tiers.map { scaled(probe, it) }
            return sizes.firstOrNull { (w, h) -> bitrate / pixelRate(w, h, probe.frameRate) >= LOWEST } ?: sizes.last()
        }

        private fun scaled(probe: VideoProbe, side: Int): Pair<Int, Int> {
            if (side >= probe.shortSide) return probe.width to probe.height
            val scale = side.toDouble() / probe.shortSide
            // Encoders want even dimensions.
            fun even(value: Int) = max(2, (value * scale / 2).roundToInt() * 2)
            return even(probe.width) to even(probe.height)
        }

        private fun pixelRate(width: Int, height: Int, fps: Double) = max(1.0, width.toDouble() * height * max(fps, 1.0))
    }
}
