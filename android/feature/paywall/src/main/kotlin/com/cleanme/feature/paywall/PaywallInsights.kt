package com.cleanme.feature.paywall

import com.cleanme.core.data.advice.HomeNumbers
import com.cleanme.core.data.library.LibraryEstimate
import com.cleanme.core.designsystem.Swatch
import com.cleanme.core.designsystem.illustration.DSGlyph
import com.cleanme.core.media.DeviceStorage
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings

/** One kind of clutter, with what clearing it gives back. */
data class ClutterCategory(val kind: Kind, val title: String, /** “12 videos”, “46 groups”. */ val detail: String, val bytes: Long) {
    enum class Kind(val swatch: Swatch, val glyph: DSGlyph) {
        Videos(Swatch.Sunset, DSGlyph.PlayFill), Similar(Swatch.Lagoon, DSGlyph.Copies), Junk(Swatch.Amber, DSGlyph.Trash),
        Screenshots(Swatch.Sky, DSGlyph.Phone), Compress(Swatch.Grape, DSGlyph.Squeeze), Motion(Swatch.Gold, DSGlyph.Live)
    }
}

/** The user's own numbers for the paywall: how full the phone is and what Premium would free. */
data class PaywallInsights(
    val storage: DeviceStorage? = null,
    /** Biggest first; only the ones with something to free. */
    val categories: List<ClutterCategory> = emptyList(),
    val samples: LibraryEstimate.Samples = LibraryEstimate.Samples(),
    /** Things Premium deletes at once: heavy videos, extra shots, screenshots. */
    val extras: Int = 0,
    val compressibleVideos: Int = 0,
    val photoCount: Int = 0,
    val libraryBytes: Long = 0,
) {
    val reclaimable: Long get() = categories.sumOf { it.bytes }

    /** Enough found to lead with the number; otherwise the paywall leads with the full phone. */
    val hasFindings: Boolean get() = reclaimable >= 150_000_000

    /** New photos the freed space would hold: the same count the onboarding report gives. */
    val photosWorth: Int get() = LibraryEstimate.photosWorth(reclaimable)

    /** Free space or the library, now and after. */
    data class Gain(val isFreeSpace: Boolean, val before: Long, val after: Long)

    /** Where the gain can be seen; `null` when it would be two equal bars either way. */
    val visibleGain: Gain?
        get() = when {
            storage != null && reclaimable > 0 && reclaimable >= storage.free * VISIBLE_SHARE -> Gain(true, storage.free, storage.free + reclaimable)
            libraryBytes > reclaimable && reclaimable >= libraryBytes * 0.1 -> Gain(false, libraryBytes, libraryBytes - reclaimable)
            else -> null
        }

    /** The same, always told: by the free space when the gain shows there, by the library otherwise. */
    val gain: Gain
        get() {
            val free = storage?.free
            return if (free != null && (reclaimable >= free * VISIBLE_SHARE || libraryBytes <= reclaimable)) Gain(true, free, free + reclaimable)
            else Gain(false, libraryBytes, (libraryBytes - reclaimable).coerceAtLeast(0))
        }

    /** The user's own finds of one kind, to show next to its figure. */
    fun samples(kind: ClutterCategory.Kind): List<LibraryEstimate.Sample> = when (kind) {
        ClutterCategory.Kind.Videos -> samples.videos.filter { it.bytes >= LibraryEstimate.HEAVY_VIDEO }
        ClutterCategory.Kind.Compress -> samples.videos.filter { it.bytes < LibraryEstimate.HEAVY_VIDEO }
        ClutterCategory.Kind.Similar -> samples.series
        ClutterCategory.Kind.Screenshots -> samples.oldScreenshots
        ClutterCategory.Kind.Motion -> samples.motionPhotos
        ClutterCategory.Kind.Junk -> emptyList()
    }

    companion object {
        private const val VISIBLE_SHARE = 0.2

        /** The library estimate with its parts: the same number and parts as the onboarding report. */
        fun of(estimate: LibraryEstimate, storage: DeviceStorage?, strings: Strings): PaywallInsights {
            fun category(kind: ClutterCategory.Kind, title: Int, detail: Int, group: LibraryEstimate.Group) =
                ClutterCategory(kind, strings.get(title), strings.plural(detail, group.count, group.count), group.bytes)
            return PaywallInsights(
                storage,
                listOf(
                    category(ClutterCategory.Kind.Videos, R.string.large_videos, R.plurals.clips_over_100_mb, estimate.heavyVideos),
                    category(ClutterCategory.Kind.Compress, R.string.video_compression_2, R.plurals.clips_will_get_half_as_heavy, estimate.compressibleVideos),
                    category(ClutterCategory.Kind.Motion, R.string.motion_photos_2, R.plurals.photos_without_motion, estimate.motionPhotos),
                    category(ClutterCategory.Kind.Similar, R.string.bursts_and_duplicates, R.plurals.extra_shots, estimate.series),
                    category(ClutterCategory.Kind.Screenshots, R.string.screenshots_3, R.plurals.screen_captures, estimate.screenshots),
                ).filter { it.bytes > 0 }.sortedByDescending { it.bytes },
                estimate.samples, estimate.heavyVideos.count + estimate.series.count + estimate.screenshots.count, estimate.compressibleVideos.count,
                estimate.photoCount, estimate.library.bytes,
            )
        }

        /** The same figure as Home's header, or a scan that alone found more than all of them. */
        fun home(numbers: HomeNumbers, storage: DeviceStorage?, strings: Strings): PaywallInsights {
            val insights = of(numbers.estimate, storage, strings)
            if (numbers.reclaimable <= insights.reclaimable) return insights
            val scans = listOfNotNull(
                numbers.similar?.let { ClutterCategory(ClutterCategory.Kind.Similar, strings.get(R.string.duplicates_and_similar), strings.plural(R.plurals.groups, it.count, it.count), it.bytes) },
                numbers.junk?.let { ClutterCategory(ClutterCategory.Kind.Junk, strings.get(R.string.junk_photos), strings.plural(R.plurals.photos, it.count, it.count), it.bytes) },
            )
            return scans.maxByOrNull { it.bytes }?.takeIf { it.bytes > insights.reclaimable }?.let { insights.copy(categories = listOf(it)) } ?: insights
        }
    }
}
