package com.cleanme.core.data.advice

import com.cleanme.core.analysis.JunkPhoto
import com.cleanme.core.analysis.SimilarDecisions
import com.cleanme.core.analysis.SimilarScanResult
import com.cleanme.core.data.library.LibraryDigest
import com.cleanme.core.data.library.LibraryEstimate
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem

/** A mode worth opening right now, with the figure that makes it worth it. */
data class HomeRecommendation(
    val kind: Kind,
    /** What tapping does, as a verb: “Review large videos”. */
    val title: String,
    /** The emphasized figure: “4.2 GB”, “50 photos”. */
    val value: String,
    /** What the figure is about: “12 videos”. */
    val detail: String,
    val reason: String = "",
    /** Space it frees, or a stand-in weight for what isn't measured yet. */
    val weight: Long = 0,
) {
    enum class Kind(val mode: AppMode, val period: SwipePeriod? = null) {
        HeavyVideos(AppMode.SwipeVideos),
        Similar(AppMode.SimilarPhotos),
        FreshSeries(AppMode.SimilarPhotos),
        Junk(AppMode.JunkPhotos),
        Screenshots(AppMode.SwipePhotos, SwipePeriod.OldScreenshots),
    }

    val mode: AppMode get() = kind.mode

    /** The figure when it is about space: new bursts are counted in photos instead. */
    val frees: String? get() = value.takeIf { kind != Kind.FreshSeries }
}

/** What a mode's last scan found. `null` instead of it: never scanned. */
data class ScanFindings(val count: Int = 0, val bytes: Long = 0, val samples: List<MediaItem> = emptyList())

/** What's waiting in each mode, read from metadata and the last scans. */
data class HomeNumbers(
    val estimate: LibraryEstimate = LibraryEstimate(),
    val digest: LibraryDigest = LibraryDigest(),
    /** Open groups and what their suggested deletions free. */
    val similar: ScanFindings? = null,
    /** Flagged photos, minus the kept ones. */
    val junk: ScanFindings? = null,
) {
    /** What the header says can be freed: never less than what a tile or the card offers. */
    val reclaimable: Long
        get() = maxOf(estimate.bytes, similar?.bytes ?: 0, junk?.bytes ?: 0, estimate.allMotionPhotos.bytes)

    /** The mode that frees the most and roughly how much. Scan results replace rough estimates. */
    fun bestCleanup(unavailable: Set<AppMode>): Pair<AppMode, Long>? = listOf(
        AppMode.SwipePhotos to estimate.screenshots.bytes,
        AppMode.SwipeVideos to digest.heavyVideoBytes,
        AppMode.SimilarPhotos to (similar?.bytes ?: estimate.series.bytes),
        AppMode.JunkPhotos to (junk?.bytes ?: 0),
        AppMode.CompressVideos to estimate.compressibleVideos.bytes,
        AppMode.LivePhotos to estimate.allMotionPhotos.bytes,
    ).filter { (mode, bytes) -> bytes > 0 && mode !in unavailable }.maxByOrNull { it.second }

    companion object {
        /** Mirrors what Similar would suggest deleting: all but the best, minus the user's choices. */
        fun similar(result: SimilarScanResult, decisions: SimilarDecisions): ScanFindings {
            val groups = result.all.mapNotNull { group ->
                val chosen = group.photos.firstOrNull { it.id in decisions.best }
                (if (chosen != null) group.copy(bestId = chosen.id) else group).takeUnless(decisions::isResolved)
            }
            val protected = groups.mapTo(HashSet()) { it.bestId }
            val extras = groups.map { group -> group to group.photos.filter { decisions.suggestsDeleting(it, group, protected) } }.filter { it.second.isNotEmpty() }
            val samples = extras.firstOrNull()?.let { (group, extra) -> listOfNotNull(group.best) + extra.take(2) }.orEmpty()
            return ScanFindings(extras.size, extras.flatMap { it.second }.distinctBy { it.id }.sumOf { it.bytes }, samples)
        }

        fun junk(photos: List<JunkPhoto>) = ScanFindings(photos.size, photos.sumOf { it.item.bytes }, photos.take(3).map { it.item })
    }
}
