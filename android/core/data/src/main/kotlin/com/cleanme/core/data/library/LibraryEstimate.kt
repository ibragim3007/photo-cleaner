package com.cleanme.core.data.library

import com.cleanme.core.media.LibrarySnapshot
import com.cleanme.core.media.MotionPhoto
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.Picture
import java.time.LocalDateTime
import java.time.ZoneId

/**
 * A first, rough answer to “how much can be freed”, for the onboarding report, Home and the
 * paywall. Read from metadata alone: no pixels. The real modes then find the exact set.
 */
data class LibraryEstimate(
    /** Videos of 100 MB and up: deleted whole. */
    val heavyVideos: Group = Group(),
    /** Videos from 20 MB up to the heavy ones: what compression takes off them. */
    val compressibleVideos: Group = Group(),
    /** Extra frames of a series: photos taken within a couple of seconds of each other. */
    val series: Group = Group(),
    /** The moving part of motion photos that stay (not already counted as extra frames). */
    val motionPhotos: Group = Group(),
    /** Every motion photo and what they all free: Home's row. Not part of [bytes]. */
    val allMotionPhotos: Group = Group(),
    val screenshots: Group = Group(),
    /** Every video, whole size. Not part of [bytes]. */
    val videos: Group = Group(),
    /** The whole library. Not part of [bytes]. */
    val library: Group = Group(),
    val samples: Samples = Samples(),
) {
    data class Group(val count: Int = 0, val bytes: Long = 0)
    data class Sample(val picture: Picture, val bytes: Long = 0)

    /** What stands for each kind of clutter. */
    data class Samples(
        /** Heaviest first. */
        val videos: List<Sample> = emptyList(),
        /** Frames of one series, the one that stays first. */
        val series: List<Sample> = emptyList(),
        /** Ones from months ago: a fresh screenshot is often still needed. */
        val oldScreenshots: List<Sample> = emptyList(),
        val motionPhotos: List<Sample> = emptyList(),
        /** The latest photos, for a library with nothing to clear. */
        val recent: List<Sample> = emptyList(),
        /** Good photos, for the page with the price. Only demos fill it in here. */
        val best: List<Sample> = emptyList(),
    )

    val photoCount: Int get() = library.count - videos.count
    val bytes: Long get() = heavyVideos.bytes + compressibleVideos.bytes + series.bytes + motionPhotos.bytes + screenshots.bytes

    companion object {
        const val HEAVY_VIDEO = 100_000_000L
        const val COMPRESSIBLE_VIDEO = 20_000_000L
        private const val VIDEO_SAVING = 0.5
        private const val SERIES_GAP_MS = 2_000L
        private const val PER_KIND = 4
        private const val OLD_SCREENSHOT_MONTHS = 3L

        /** What one new photo takes, for “room for N new photos”. */
        private const val BYTES_PER_PHOTO = 2_500_000L

        /** How many new photos the space would hold, rounded: 2,600, not 2,613. */
        fun photosWorth(bytes: Long): Int {
            val raw = (bytes / BYTES_PER_PHOTO).toInt()
            val step = if (raw >= 1000) 100 else if (raw >= 100) 10 else 1
            return (raw + step / 2) / step * step
        }

        fun measure(snapshot: LibrarySnapshot, motion: List<MotionPhoto>, now: LocalDateTime, zone: ZoneId): LibraryEstimate {
            fun group(items: Collection<MediaItem>, bytes: (MediaItem) -> Long = { it.bytes }) = Group(items.size, items.sumOf(bytes))
            fun sample(item: MediaItem, bytes: Long = item.bytes) = Sample(Picture.Library(item), bytes)

            val videos = snapshot.videos
            val heavy = videos.filter { it.bytes >= HEAVY_VIDEO }
            val medium = videos.filter { it.bytes in COMPRESSIBLE_VIDEO until HEAVY_VIDEO }
            val (shots, photos) = snapshot.photos.partition { it.isScreenshot }
            val videoBytes = motion.associate { it.item.id to it.videoBytes }

            // A series is a run of photos close in time; the biggest frame stays.
            val runs = mutableListOf<MutableList<MediaItem>>()
            for (photo in photos.asReversed()) {
                val last = runs.lastOrNull()?.last()
                if (last != null && photo.takenAt - last.takenAt <= SERIES_GAP_MS) runs.last() += photo else runs += mutableListOf(photo)
            }
            val extra = mutableListOf<MediaItem>()
            val keptMotion = mutableListOf<MediaItem>()
            var shownSeries = emptyList<MediaItem>()
            for (run in runs) {
                val keeper = run.maxBy { it.bytes }
                extra += run.filter { it.id != keeper.id }
                if (keeper.id in videoBytes) keptMotion += keeper
                // Frames of one size only: photos saved together share a time too, but rarely look alike.
                val alike = run.filter { it.id != keeper.id && it.width == keeper.width && it.height == keeper.height }
                val shown = (listOf(keeper) + alike).take(PER_KIND)
                if (shown.size > 1 && shown.size >= shownSeries.size) shownSeries = shown
            }
            return LibraryEstimate(
                heavyVideos = group(heavy),
                compressibleVideos = group(medium) { (it.bytes * VIDEO_SAVING).toLong() },
                series = group(extra),
                motionPhotos = group(keptMotion) { videoBytes.getValue(it.id) },
                allMotionPhotos = Group(motion.size, motion.sumOf { it.videoBytes }),
                screenshots = group(shots),
                videos = group(videos),
                library = group(snapshot.items),
                samples = Samples(
                    videos = (heavy + medium).sortedByDescending { it.bytes }.take(PER_KIND).map { sample(it) },
                    series = shownSeries.map { sample(it) },
                    oldScreenshots = oldScreenshots(shots, now.minusMonths(OLD_SCREENSHOT_MONTHS).atZone(zone).toInstant().toEpochMilli())
                        .map { sample(it) },
                    motionPhotos = keptMotion.takeLast(PER_KIND).map { sample(it, videoBytes.getValue(it.id)) },
                    recent = photos.take(PER_KIND + 1).map { sample(it) },
                ),
            )
        }

        /** The newest of the old ones, or simply the oldest there are when too few have aged. */
        internal fun oldScreenshots(newestFirst: List<MediaItem>, cutoff: Long): List<MediaItem> {
            val old = newestFirst.filter { it.takenAt < cutoff }
            return if (old.size >= minOf(PER_KIND, newestFirst.size)) old.take(PER_KIND) else newestFirst.takeLast(PER_KIND).reversed()
        }

        /** A full library, for previews and demo launches on a near-empty emulator. */
        val Demo: LibraryEstimate = run {
            fun samples(vararg names: String, bytes: List<Long> = emptyList()) =
                names.mapIndexed { index, name -> Sample(Picture.Bundled(name), bytes.getOrElse(index) { 0 }) }
            LibraryEstimate(
                heavyVideos = Group(14, 6_400_000_000), compressibleVideos = Group(96, 2_300_000_000),
                series = Group(320, 1_100_000_000), motionPhotos = Group(1_480, 2_700_000_000),
                allMotionPhotos = Group(1_610, 2_900_000_000), screenshots = Group(740, 1_900_000_000),
                videos = Group(1_240, 21_400_000_000), library = Group(13_480, 47_600_000_000),
                samples = Samples(
                    videos = samples("story_sea", "story_canoe", "story_waterfall", bytes = listOf(1_240_000_000, 860_000_000, 710_000_000)),
                    series = samples("story_pug", "story_pug_blur", "story_pug_dark"),
                    oldScreenshots = samples("story_alley", "story_fjord", "story_hiker"),
                    motionPhotos = samples("intro_15", "intro_02"),
                    recent = samples("story_fjord", "story_pug", "story_canoe", "story_hiker", "story_sea"),
                    best = samples("story_pug", "story_fjord", "story_hiker", "story_sea", "story_canoe"),
                ),
            )
        }
    }
}

/** What's worth cleaning right now, for reminders and Home's suggestions. */
data class LibraryDigest(
    /** Videos of 100 MB and up the user hasn't kept. */
    val heavyVideos: List<MediaItem> = emptyList(),
    /** Screenshots older than a week that haven't been swiped yet, newest first. */
    val oldScreenshots: List<MediaItem> = emptyList(),
    /** Photos (not screenshots) from the last 3 days: a trip or an event. */
    val recentPhotos: List<MediaItem> = emptyList(),
) {
    val heavyVideoBytes: Long get() = heavyVideos.sumOf { it.bytes }
    val oldScreenshotBytes: Long get() = oldScreenshots.sumOf { it.bytes }

    companion object {
        fun measure(snapshot: LibrarySnapshot, keptVideos: Set<Long>, handledPhotos: Set<Long>, now: Long): LibraryDigest {
            val day = 86_400_000L
            return LibraryDigest(
                heavyVideos = snapshot.videos.filter { it.bytes >= LibraryEstimate.HEAVY_VIDEO && it.id !in keptVideos },
                oldScreenshots = snapshot.photos.filter { it.isScreenshot && it.takenAt < now - 7 * day && it.id !in handledPhotos },
                recentPhotos = snapshot.photos.filter { !it.isScreenshot && it.takenAt > now - 3 * day },
            )
        }
    }
}
