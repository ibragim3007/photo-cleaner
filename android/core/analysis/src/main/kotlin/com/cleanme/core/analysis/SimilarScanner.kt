package com.cleanme.core.analysis

import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.media.MediaPixels
import com.cleanme.core.model.MediaItem
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.coroutines.coroutineContext
import kotlin.math.abs
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.withContext

/**
 * Finds duplicate and similar photos.
 *
 * Three signals, cheapest first:
 * - **exact copies**: same pixel size and same file size;
 * - **difference hash**, matched library-wide: catches re-saved and resized copies taken on any day;
 * - **scene descriptor** between photos taken close together in time: series and retakes.
 *
 * The first two only *propose* duplicates; every proposal is confirmed pixel by pixel, so two
 * pictures that differ by a QR code or a number stay apart. Screenshots are left out altogether:
 * they look alike without being retakes.
 */
@Singleton
class SimilarScanner @Inject internal constructor(
    private val library: MediaLibrary,
    private val pixels: MediaPixels,
    private val faces: FaceQuality,
    private val thermals: ScanThermals,
    private val dispatchers: AppDispatchers,
    private val files: AnalysisFiles,
    private val pace: ScanPace,
) {
    /**
     * Looks closely at photos taken since [start] (`null`: the whole library) and matches them with
     * everything an earlier scan already fingerprinted. Groups without a photo from the period are
     * left out. Cancelling keeps what was learned so far.
     */
    suspend fun scan(start: Long?, onProgress: (ScanProgress) -> Unit): SimilarScanResult = withContext(dispatchers.default) {
        fun report(phase: ScanProgress.Phase, done: Int = 0, total: Int = 0) =
            onProgress(ScanProgress(phase, done, total, thermals.isHot))

        val began = System.nanoTime()
        report(ScanProgress.Phase.Reading)
        val cache = files.similar
        val saved = cache.load()

        // Every photo in the period, plus older ones the cache already knows. In date order.
        val items = mutableListOf<MediaItem>()
        val entries = mutableListOf<SimilarCache.Entry>()
        val inScope = mutableListOf<Boolean>()
        var fresh = 0
        for (item in library.snapshot().photos.asReversed()) {
            if (item.isScreenshot) continue
            val isInScope = start == null || item.takenAt >= start
            val known = saved[item.id]?.takeIf { it.modified == item.modifiedAt }
            if (known == null && !isInScope) continue
            if (known == null) fresh++
            items += item
            entries += known ?: SimilarCache.Entry(item.modifiedAt)
            inScope += isInScope
        }
        val count = items.size
        if (count < 2 || true !in inScope) return@withContext SimilarScanResult.Empty

        fun checkpoint() = cache.save(saved + items.indices.associate { items[it].id to entries[it] })
        try {
            fingerprint(items, entries, inScope, ::checkpoint) { done, total -> report(ScanProgress.Phase.Fingerprinting, done, total) }
            val duplicates = duplicates(items, entries, inScope) { done, total -> report(ScanProgress.Phase.Comparing, done, total) }
            val keepers = duplicates.map { members -> members to duplicateKeeper(members, items) }
            val extra = keepers.flatMapTo(HashSet()) { (members, keeper) -> members.filter { it != keeper.first } }
            val series = series(items, entries, extra).filter { members -> members.any { inScope[it] } }
            rank(series.flatten(), items, entries) { done, total -> report(ScanProgress.Phase.Ranking, done, total) }

            // Only what's still in the library and up to date.
            cache.save(items.indices.associate { items[it].id to entries[it] })
            pace.record(fresh, (System.nanoTime() - began) / 1e9)
            SimilarScanResult(
                duplicates = keepers.map { (members, keeper) -> group(SimilarGroup.Kind.Duplicate, members, keeper, items) }
                    .sortedByDescending { it.reclaimableBytes },
                similar = series.map { group(SimilarGroup.Kind.Similar, it, similarBest(it, items, entries), items) }
                    .sortedByDescending { it.takenAt },
            )
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            withContext(NonCancellable) { checkpoint() }
            throw cancelled
        }
    }

    // Fingerprinting

    private suspend fun fingerprint(
        items: List<MediaItem>,
        entries: List<SimilarCache.Entry>,
        inScope: List<Boolean>,
        checkpoint: () -> Unit,
        report: (Int, Int) -> Unit,
    ) {
        val todo = items.indices.filter { inScope[it] && (entries[it].hash == null || entries[it].descriptor == null) }
        report(0, todo.size)
        var lastCheckpoint = System.nanoTime()
        forEachParallel(todo.size, dispatchers.default, thermals, onProgress = { done ->
            report(done, todo.size)
            // Fingerprints are the expensive part: keep them safe every so often.
            if (System.nanoTime() - lastCheckpoint > CHECKPOINT_NANOS) {
                checkpoint()
                lastCheckpoint = System.nanoTime()
            }
        }) { k ->
            val index = todo[k]
            val image = pixels.thumbnail(items[index], 256)?.pixels(256) ?: return@forEachParallel
            entries[index].hash = PixelMath.differenceHash(image)
            entries[index].descriptor = PixelMath.sceneDescriptor(image)
        }
    }

    // Duplicates

    private suspend fun duplicates(
        items: List<MediaItem>,
        entries: List<SimilarCache.Entry>,
        inScope: List<Boolean>,
        report: (Int, Int) -> Unit,
    ): List<List<Int>> {
        report(0, 0)
        val candidates = HashSet<Pair<Int, Int>>()
        fun propose(a: Int, b: Int) {
            if (a == b || abs(items[a].aspectRatio / items[b].aspectRatio - 1) > ASPECT_TOLERANCE) return
            if (inScope[a] || inScope[b]) candidates += minOf(a, b) to maxOf(a, b)
        }
        items.indices.filter { items[it].bytes > 0 }
            .groupBy { Triple(items[it].width, items[it].height, items[it].bytes) }.values
            .forEach { forEachPair(it, ::propose) }
        // Four 16-bit buckets: with 3 differing bits at most, one chunk is always identical.
        for (chunk in 0 until 4) {
            items.indices.filter { entries[it].hash != null }
                .groupBy { (entries[it].hash!! ushr (chunk * 16)).toShort() }.values
                .forEach { members ->
                    coroutineContext.ensureActive()
                    forEachPair(members) { a, b ->
                        if (PixelMath.hammingDistance(entries[a].hash!!, entries[b].hash!!) <= HASH_DISTANCE) propose(a, b)
                    }
                }
        }

        val pairs = candidates.sortedWith(compareBy({ it.first }, { it.second }))
        val sets = UnionFind(items.size)
        val signatures = object : LinkedHashMap<Int, GrayImage?>(32, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Int, GrayImage?>) = size > 24
        }
        suspend fun signature(index: Int): GrayImage? = if (index in signatures) signatures[index] else {
            pixels.thumbnail(items[index], PixelMath.SIGNATURE_SIDE)
                ?.let { PixelMath.signature(it.pixels(), it.width.toDouble() / it.height) }
                .also { signatures[index] = it }
        }
        pairs.forEachIndexed { done, (a, b) ->
            coroutineContext.ensureActive()
            // Already in one group through other copies: confirming it couldn't change anything.
            if (sets.find(a) != sets.find(b)) {
                val first = signature(a)
                val second = signature(b)
                if (first != null && second != null && PixelMath.isSamePicture(first, second)) sets.union(a, b)
            }
            if (done % 12 == 0) report(done, pairs.size)
        }
        report(1, 1)
        return sets.clusters().filter { members -> members.any { inScope[it] } }
    }

    private inline fun forEachPair(members: List<Int>, body: (Int, Int) -> Unit) {
        // Bigger buckets are flat images (black frames…): pairing them all costs too much.
        if (members.size !in 2..MAX_BUCKET) return
        for (x in members.indices) for (y in x + 1 until members.size) body(members[x], members[y])
    }

    // Series

    private fun series(items: List<MediaItem>, entries: List<SimilarCache.Entry>, excluded: Set<Int>): List<List<Int>> {
        val result = mutableListOf<List<Int>>()
        var current = mutableListOf<Int>()
        fun flush() {
            if (current.size > 1) result += current
            current = mutableListOf()
        }
        for (index in items.indices) {
            if (index in excluded) continue
            val last = current.lastOrNull()
            if (last == null || current.size >= MAX_GROUP || !isSameMoment(last, index, current.first(), items, entries)) flush()
            current += index
        }
        flush()
        return result
    }

    /** Close to the previous shot, and not drifted too far from where the series started. */
    private fun isSameMoment(last: Int, next: Int, anchor: Int, items: List<MediaItem>, entries: List<SimilarCache.Entry>): Boolean {
        val gap = items[next].takenAt - items[last].takenAt
        if (gap > TIME_WINDOW_MS) return false
        val a = entries[last].descriptor ?: return false
        val b = entries[next].descriptor ?: return false
        val first = entries[anchor].descriptor ?: return false
        // Frames a couple of seconds apart are usually one scene: forgive them more.
        val limit = if (gap <= BURST_MS) SIMILAR_DISTANCE * 1.15f else SIMILAR_DISTANCE
        return PixelMath.distance(a, b) <= limit && PixelMath.distance(first, b) <= limit * 1.25f
    }

    // Ranking

    private suspend fun rank(members: List<Int>, items: List<MediaItem>, entries: List<SimilarCache.Entry>, report: (Int, Int) -> Unit) {
        val todo = members.distinct().filter { entries[it].quality == null }
        report(0, todo.size)
        forEachParallel(todo.size, dispatchers.default, thermals, batch = 12, onProgress = { report(it, todo.size) }) { k ->
            val bitmap = pixels.thumbnail(items[todo[k]], 512) ?: return@forEachParallel
            val image = bitmap.pixels(512)
            entries[todo[k]].quality = PhotoQuality(
                look = PixelMath.look(image),
                sharpness = PixelMath.sharpness(image.gray(image.width, image.height)),
                faces = faces.score(bitmap),
            )
        }
    }

    private fun group(kind: SimilarGroup.Kind, members: List<Int>, best: Pair<Int, BestReason>, items: List<MediaItem>) = SimilarGroup(
        kind, listOf(items[best.first]) + members.filter { it != best.first }.map(items::get), items[best.first].id, best.second,
    )

    companion object {
        /** Photos further apart than this are never “similar” (duplicates have no limit). */
        const val TIME_WINDOW_MS = 90_000L
        private const val BURST_MS = 3_000L

        /** Descriptor distance for two shots of the same moment. */
        const val SIMILAR_DISTANCE = 0.62f

        /** Hash bits that may differ for a duplicate candidate. */
        private const val HASH_DISTANCE = 3
        private const val ASPECT_TOLERANCE = 0.015f
        private const val MAX_BUCKET = 400
        private const val MAX_GROUP = 40
        private const val CHECKPOINT_NANOS = 45_000_000_000L

        /**
         * Duplicates show the same picture, so the best copy is the most complete file: favourite →
         * most pixels → least compressed → oldest.
         */
        internal fun duplicateKeeper(members: List<Int>, items: List<MediaItem>): Pair<Int, BestReason> {
            val sorted = members.sortedWith(
                compareByDescending<Int> { items[it].isFavorite }
                    .thenByDescending { items[it].width.toLong() * items[it].height }
                    .thenByDescending { items[it].bytes }
                    .thenBy { items[it].takenAt },
            )
            val (best, runner) = items[sorted[0]] to items[sorted[1]]
            val reason = when {
                best.isFavorite && !runner.isFavorite -> BestReason.Favorite
                best.width.toLong() * best.height > runner.width.toLong() * runner.height -> BestReason.Resolution
                best.bytes > runner.bytes * 1.02 -> BestReason.LessCompressed
                else -> BestReason.Original
            }
            return sorted[0] to reason
        }

        /**
         * Similar shots differ in content, so the keeper is the best-looking one: a favourite wins
         * outright, otherwise looks, sharpness, faces and resolution are weighed within the group.
         */
        internal fun similarBest(members: List<Int>, items: List<MediaItem>, entries: List<SimilarCache.Entry>): Pair<Int, BestReason> {
            val quality = members.map { entries[it].quality }
            val pixels = members.map { items[it].width.toFloat() * items[it].height }
            val most = pixels.max().coerceAtLeast(1f)
            val weights = listOf(
                Triple(BestReason.Aesthetics, 0.3f, normalized(quality.map { it?.look })),
                Triple(BestReason.Sharper, 0.4f, normalized(quality.map { q -> q?.let { kotlin.math.ln(1 + it.sharpness) } })),
                Triple(BestReason.Faces, 0.35f, normalized(quality.map { it?.faces }, missing = 0.3f)),
                Triple(BestReason.Resolution, 0.3f, pixels.map { it / most }),
            )
            fun score(k: Int) = weights.sumOf { (_, weight, values) -> (weight * values[k]).toDouble() }

            val favorites = members.indices.filter { items[members[it]].isFavorite }
            val pool = favorites.ifEmpty { members.indices.toList() }
            val best = pool.reduce { best, k -> if (score(k) > score(best) + 1e-4) k else best }
            if (favorites.isNotEmpty()) return members[best] to BestReason.Favorite
            val runner = members.indices.filter { it != best }.maxBy(::score)
            val (reason, gain) = weights.map { (reason, weight, values) -> reason to weight * (values[best] - values[runner]) }.maxBy { it.second }
            // Nothing tells the shots apart: keep the first one taken.
            return if (gain > 0.02f) members[best] to reason else members[best] to BestReason.FirstShot
        }

        /** Min–max scaling inside a group; [missing] stands in for photos without a value. */
        private fun normalized(values: List<Float?>, missing: Float = 0.5f): List<Float> {
            val known = values.filterNotNull()
            val low = known.minOrNull()
            val high = known.maxOrNull()
            // Differences of a few percent are noise, not a reason to prefer one shot.
            if (low == null || high == null || high - low <= maxOf(1e-4f, abs(high) * 0.03f)) return values.map { 0.5f }
            return values.map { value -> value?.let { (it - low) / (high - low) } ?: missing }
        }
    }
}
