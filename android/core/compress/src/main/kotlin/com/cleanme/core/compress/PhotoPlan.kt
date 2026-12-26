package com.cleanme.core.compress

import com.cleanme.core.model.MediaItem
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

enum class PhotoFormat(
    /** Short badge text; JPEG is the phone's default, so it gets none. */
    val badge: String?,
) {
    Jpeg(null), Heic("HEIC"), Png("PNG"), Webp("WEBP"), Raw("RAW"), Other(null);

    companion object {
        fun of(mimeType: String): PhotoFormat = when {
            mimeType == "image/jpeg" -> Jpeg
            mimeType.startsWith("image/hei") -> Heic
            mimeType == "image/png" -> Png
            mimeType == "image/webp" -> Webp
            "dng" in mimeType || "raw" in mimeType || mimeType.startsWith("image/x-") -> Raw
            else -> Other
        }
    }
}

/** A photo that can be replaced by a lighter copy. */
data class CompressiblePhoto(
    val item: MediaItem,
    /** The video of a motion photo at the end of its file; 0 for plain photos. */
    val motionBytes: Long = 0,
) {
    val id: Long get() = item.id
    val bytes: Long get() = item.bytes
    val format: PhotoFormat = PhotoFormat.of(item.mimeType)
    val isMotion: Boolean get() = motionBytes > 0
    val stillBytes: Long get() = bytes - motionBytes
    val longSide: Int get() = max(item.width, item.height)
    val megapixels: Double get() = item.megapixels

    companion object {
        /** Smaller photos can't free anything worth the wait. */
        const val MINIMUM_BYTES = 150_000L

        /** `null` when the photo can't be replaced: an animation, or already tiny. */
        fun of(item: MediaItem, motionBytes: Long = 0): CompressiblePhoto? =
            if (item.isVideo || item.bytes < MINIMUM_BYTES || item.mimeType == "image/gif" || item.width <= 0) null
            else CompressiblePhoto(item, motionBytes)
    }
}

/** Exact encoder settings for one run. */
data class PhotoSettings(
    /** JPEG quality, 0…100. */
    val quality: Int,
    /** Long side cap in pixels; `null` keeps the resolution. */
    val maxLongSide: Int? = null,
    /** Motion photos keep their motion: only the still is re-encoded. */
    val keepsMotion: Boolean = true,
    /** Only drops the motion: the still is copied byte for byte, the rest is ignored. */
    val removesMotionOnly: Boolean = false,
) {
    fun outputLongSide(photo: CompressiblePhoto): Int =
        if (removesMotionOnly) photo.longSide else min(photo.longSide, maxLongSide ?: Int.MAX_VALUE)

    fun outputMegapixels(photo: CompressiblePhoto): Double =
        photo.megapixels * (outputLongSide(photo).toDouble() / max(1, photo.longSide)).pow(2)

    /**
     * Expected size of the replacement. [calibration] corrects it with a real encode of a sample.
     */
    fun estimate(photo: CompressiblePhoto, calibration: Double = 1.0): Long {
        if (removesMotionOnly) return photo.stillBytes
        val pixels = outputMegapixels(photo) / max(0.01, photo.megapixels)
        val ratio = (stillRatio(photo.format, quality) * pixels.pow(0.9) * calibration).coerceIn(0.02, 1.2)
        return (photo.stillBytes * ratio).toLong() + if (keepsMotion) photo.motionBytes else 0
    }

    companion object {
        /** Savings smaller than this share aren't worth replacing the photo. */
        const val MINIMUM_GAIN = 0.1

        fun isWorthReplacing(bytes: Long, newBytes: Long): Boolean =
            newBytes > 0 && newBytes < bytes * (1 - MINIMUM_GAIN)

        /** Expected still size at a quality, as a share of the source still. */
        fun stillRatio(format: PhotoFormat, quality: Int): Double {
            // A camera's own JPEG is about quality 95; the curve is steep near the top.
            val jpeg = 0.19 + 0.81 * ((quality.coerceIn(30, 95) - 30) / 65.0).pow(3.2)
            return when (format) {
                PhotoFormat.Jpeg, PhotoFormat.Other -> jpeg
                PhotoFormat.Heic, PhotoFormat.Webp -> jpeg * 1.9
                PhotoFormat.Png -> jpeg * 0.45
                PhotoFormat.Raw -> jpeg * 0.2
            }
        }
    }
}
