package com.cleanme.core.analysis

import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.media.MediaPixels
import com.cleanme.core.model.MediaItem
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.ConcurrentHashMap
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.abs
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * The user's own good photos for the pages with the price: what the space is freed for. Favorites
 * first, then what is sharp, well lit and colorful; never a page of text. One photo per shoot, from
 * different months while there are enough. Only a sample of the library is looked at.
 */
@Singleton
class BestPhotos @Inject internal constructor(
    private val library: MediaLibrary,
    private val pixels: MediaPixels,
    private val thermals: ScanThermals,
    private val dispatchers: AppDispatchers,
    private val time: AppTime,
    private val store: KeyValueStore,
) {
    data class Shot(val id: Long, val takenAt: Long, val isFavorite: Boolean = false, /** 0…1. */ val score: Float = 0f)

    private val turn = Mutex()
    private var picked: Pair<Int, List<MediaItem>>? = null

    /** [besides]: finds shown as clutter don't come back as the best ones. The pick is kept until the library changes. */
    suspend fun pick(besides: Set<Long> = emptySet()): List<MediaItem> = turn.withLock {
        val snapshot = library.snapshot()
        picked?.let { (revision, items) -> if (revision == snapshot.revision) return items }
        withContext(dispatchers.default) {
            val (favorites, others) = snapshot.photos.filter { isCandidate(it) && it.id !in besides }.partition { it.isFavorite }
            val candidates = spread(onePerShoot(favorites), FAVORITES) + spread(onePerShoot(others.filter { it.megapixels >= CAMERA_MEGAPIXELS }), OTHERS)
            val scores = ConcurrentHashMap<Long, Float>()
            forEachParallel(candidates.size, dispatchers.default, thermals, 12) { index ->
                val item = candidates[index]
                pixels.thumbnail(item, SIDE)?.let { scores[item.id] = score(it.pixels(SIDE)) }
            }
            val shots = candidates.mapNotNull { item -> scores[item.id]?.let { Shot(item.id, item.takenAt, item.isFavorite, it) } }
            snapshot.items(best(shots, time.zone()).map { it.id })
        }.also { items ->
            picked = snapshot.revision to items
            if (items.isNotEmpty()) store.put(REMEMBERED, items.joinToString(",") { it.id.toString() })
        }
    }

    /**
     * The last pick, kept between launches: the paywall that opens by itself on launch has no time for
     * a new one. Only the photos still there; empty when too few are left for a fan.
     */
    suspend fun remembered(besides: Set<Long> = emptySet()): List<MediaItem> {
        val ids = store.string(REMEMBERED)?.split(",")?.mapNotNull { it.toLongOrNull() }.orEmpty().filter { it !in besides }
        if (ids.size < ENOUGH) return emptyList()
        return library.snapshot().items(ids).takeIf { it.size >= ENOUGH }.orEmpty()
    }

    private fun isCandidate(item: MediaItem): Boolean {
        val long = maxOf(item.width, item.height)
        val short = minOf(item.width, item.height)
        return !item.isScreenshot && short > 0 && long <= short * WIDEST
    }

    private fun score(image: PixelImage): Float {
        val gray = image.gray(image.width, image.height)
        if (isPaper(image)) return 0f
        // A soft shot of a pretty place is still a soft shot.
        val sharpness = (PixelMath.peakSharpness(gray) / SHARP_PEAK).coerceIn(0f, 1f)
        return PixelMath.look(image) * (0.4f + 0.6f * sharpness)
    }

    /** Mostly white and almost colorless: a document, a receipt. */
    private fun isPaper(image: PixelImage): Boolean {
        var pale = 0
        image.forEachCell(32, 32) { _, r, g, b -> if (minOf(r, g, b) > 165 && maxOf(r, g, b) - minOf(r, g, b) < 28) pale++ }
        return pale > 32 * 32 * 0.55
    }

    companion object {
        private const val REMEMBERED = "paywall.bestPhotos"

        /** A few more than a fan holds: some may be deleted in the try-out swipes. */
        const val COUNT = 7

        /** Fewer than this don't make a fan, so plainer photos join in. */
        private const val ENOUGH = 3
        private const val FAVORITES = 24
        private const val OTHERS = 40
        private const val GOOD = 0.5f
        private const val POOR = 0.25f
        private const val SHOOT_GAP_MS = 3 * 3_600_000L

        /** Pictures saved from messengers are smaller than what the camera takes. */
        private const val CAMERA_MEGAPIXELS = 3.0
        private const val WIDEST = 2
        private const val SIDE = 384
        private const val SHARP_PEAK = 900f

        /** The photos to show, the best one first. */
        fun best(shots: List<Shot>, zone: ZoneId): List<Shot> {
            val ranked = shots.filter { it.score > POOR }.sortedWith(compareByDescending<Shot> { it.isFavorite }.thenByDescending { it.score })
            val picked = mutableListOf<Shot>()
            fun month(shot: Shot) = Instant.ofEpochMilli(shot.takenAt).atZone(zone).let { it.year * 12 + it.monthValue }
            fun take(limit: Int, fits: (Shot) -> Boolean) {
                for (shot in ranked) {
                    if (picked.size >= limit) return
                    if (fits(shot) && picked.none { abs(it.takenAt - shot.takenAt) <= SHOOT_GAP_MS }) picked += shot
                }
            }
            fun isGood(shot: Shot) = shot.isFavorite || shot.score >= GOOD
            take(COUNT) { shot -> isGood(shot) && picked.none { month(it) == month(shot) } }
            take(COUNT, ::isGood)
            take(ENOUGH) { true }
            return picked
        }

        /** The first photo of every shoot; [items] go in order of time. */
        fun onePerShoot(items: List<MediaItem>): List<MediaItem> {
            var last = Long.MAX_VALUE
            return items.filter { item -> (last == Long.MAX_VALUE || abs(last - item.takenAt) > SHOOT_GAP_MS).also { if (it) last = item.takenAt } }
        }

        /** [count] items evenly from the whole list, both ends included. */
        fun <T> spread(items: List<T>, count: Int): List<T> =
            if (count < 2 || items.size <= count) items else List(count) { items[it * (items.size - 1) / (count - 1)] }
    }
}
