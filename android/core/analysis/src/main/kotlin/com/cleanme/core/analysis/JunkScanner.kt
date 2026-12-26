package com.cleanme.core.analysis

import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.media.LibrarySnapshot
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.media.MediaPixels
import com.cleanme.core.model.MediaItem
import java.util.concurrent.ConcurrentHashMap
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.sqrt
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable

/** Which tab a bad shot lands in. */
enum class JunkCategory {
    /** Motion blur, missed focus. */
    Blurry,

    /** Shot in the dark: almost nothing visible. */
    Dark,

    /** Pocket shots, a covered lens, a blank wall, blown-out white frames. */
    Empty,
}

data class JunkPhoto(val item: MediaItem, val category: JunkCategory)

/** What the scanner measured on one photo, kept between launches. */
@Serializable
data class JunkMetrics(
    /** `modifiedAt` the metrics were computed for; any edit invalidates them. */
    val modified: Long,
    /** Variance of the Laplacian on a 512 px copy, on the whole and in the sharpest area. */
    val sharpness: Float,
    val peak: Float,
    /** Mean luminance 0…255. */
    val mean: Float,
    /** Luminance standard deviation: near zero for a flat frame. */
    val spread: Float,
    val blackShare: Float,
    val whiteShare: Float,
    /** Share of clearly lit pixels: a dark frame with a real light source in it is a night shot. */
    val litShare: Float,
    /** The brightest 1 % of the frame starts at this luminance. */
    val highlight: Float,
    /** Looked at a second time, on the file itself rather than its thumbnail. */
    val isChecked: Boolean = false,
)

@Serializable
internal data class JunkCache(val entries: Map<Long, JunkMetrics> = emptyMap(), val isFinished: Boolean = false)

/**
 * Finds photos that are almost certainly not worth keeping: blurry, too dark or empty.
 *
 * Cheap pixel statistics run on every photo's thumbnail; candidates are then measured again on the
 * file itself, because a thumbnail may be softer than the photo. Nothing is deleted here: the
 * screen pre-selects, the user decides.
 */
@Singleton
class JunkScanner @Inject internal constructor(
    private val library: MediaLibrary,
    private val pixels: MediaPixels,
    private val thermals: ScanThermals,
    private val dispatchers: AppDispatchers,
    private val store: KeyValueStore,
    files: AnalysisFiles,
) {
    private val file = files.junk
    private val revisions = MutableStateFlow(0)

    /** Goes up when findings or the kept list change. */
    val revision: StateFlow<Int> = revisions.asStateFlow()

    /** Photos the user chose to keep: never offered again. */
    var kept: Set<Long>
        get() = store.string(KEPT)?.split(',')?.mapNotNullTo(HashSet()) { it.toLongOrNull() }.orEmpty()
        private set(value) = store.put(KEPT, value.joinToString(","))

    fun keep(ids: Collection<Long>) {
        kept = kept + ids
        revisions.value++
    }

    suspend fun scan(onProgress: (ScanProgress) -> Unit): List<JunkPhoto> = withContext(dispatchers.default) {
        fun report(phase: ScanProgress.Phase, done: Int = 0, total: Int = 0) =
            onProgress(ScanProgress(phase, done, total, thermals.isHot))

        report(ScanProgress.Phase.Reading)
        val items = candidates(library.snapshot())
        val saved = file.read() ?: JunkCache()
        val known = ConcurrentHashMap<Long, JunkMetrics>()
        for (item in items) saved.entries[item.id]?.takeIf { it.modified == item.modifiedAt }?.let { known[item.id] = it }

        val todo = items.filter { !known.containsKey(it.id) }
        report(ScanProgress.Phase.Analyzing, 0, todo.size)
        forEachParallel(todo.size, dispatchers.default, thermals, onProgress = { report(ScanProgress.Phase.Analyzing, it, todo.size) }) {
            val item = todo[it]
            pixels.thumbnail(item, SIDE)?.let { image -> known[item.id] = measure(image.pixels(SIDE), item.modifiedAt) }
        }
        // Measured once is enough, even if the check below never gets to its end.
        if (todo.isNotEmpty()) file.write(JunkCache(known.toMap(), saved.isFinished))

        val doubtful = items.filter { item -> known[item.id]?.let { !it.isChecked && category(it, false) != null } == true }
        report(ScanProgress.Phase.Checking, 0, doubtful.size)
        forEachParallel(doubtful.size, dispatchers.default, thermals, 12, { report(ScanProgress.Phase.Checking, it, doubtful.size) }) {
            val item = doubtful[it]
            val image = pixels.decode(item, SIDE * 2) ?: return@forEachParallel
            known[item.id] = measure(image.pixels(SIDE), item.modifiedAt).copy(isChecked = true)
        }
        file.write(JunkCache(known.toMap(), isFinished = true))
        revisions.value++
        found(items, known)
    }

    /** The findings of the last finished scan, without reading a pixel; `null` when there was none. */
    suspend fun restore(): List<JunkPhoto>? = withContext(dispatchers.io) {
        val saved = file.read()?.takeIf { it.isFinished } ?: return@withContext null
        found(candidates(library.snapshot()), saved.entries)
    }

    /** Whether every photo has been measured: opening the screen needs no new scan. */
    suspend fun isCurrent(): Boolean = withContext(dispatchers.io) {
        val saved = file.read()?.takeIf { it.isFinished } ?: return@withContext false
        candidates(library.snapshot()).all { saved.entries[it.id]?.modified == it.modifiedAt }
    }

    /** Newest first: that's what the user still remembers. */
    private fun found(items: List<MediaItem>, metrics: Map<Long, JunkMetrics>) = items.mapNotNull { item ->
        metrics[item.id]?.takeIf { it.modified == item.modifiedAt }?.let { category(it) }?.let { JunkPhoto(item, it) }
    }

    /** Screenshots are flat by nature, favourites are wanted. */
    private fun candidates(snapshot: LibrarySnapshot): List<MediaItem> {
        val kept = kept
        return snapshot.photos.filter { !it.isFavorite && !it.isScreenshot && it.id !in kept }
    }

    companion object {
        private const val KEPT = "junk.kept"
        private const val SIDE = 512

        /** Luminance spread below which a frame is flat: pocket, lens cap, ceiling. */
        private const val FLAT_SPREAD = 9f
        private const val DARK_MEAN = 35f
        private const val DARK_SHARE = 0.6f
        private const val DARK_SPREAD = 18f

        /** A dark frame keeps any visible light source out: concerts, night streets, a lit screen. */
        private const val LIT_LEVEL = 120
        private const val DARK_LIT_SHARE = 0.01f
        private const val DARK_HIGHLIGHT = 110f

        /** Truly empty bright frames have no edges; a page of text does. */
        private const val EMPTY_SHARPNESS = 40f
        private const val BRIGHT_MEAN = 232f
        private const val WHITE_SHARE = 0.6f

        /** A blur is soft on the whole and has no crisp area anywhere. */
        private const val BLUR_SHARPNESS = 35f
        private const val BLUR_PEAK = 110f

        /** What the measurements say; without the second look ([needsCheck]) they stay quiet. */
        internal fun category(m: JunkMetrics, needsCheck: Boolean = true): JunkCategory? {
            if (needsCheck && !m.isChecked) return null
            val isUnlit = m.litShare < DARK_LIT_SHARE && m.highlight < DARK_HIGHLIGHT
            return when {
                m.spread < FLAT_SPREAD && (isUnlit || m.sharpness < EMPTY_SHARPNESS) -> JunkCategory.Empty
                m.mean >= BRIGHT_MEAN && m.whiteShare >= WHITE_SHARE && m.sharpness < EMPTY_SHARPNESS -> JunkCategory.Empty
                m.mean <= DARK_MEAN && isUnlit && (m.blackShare >= DARK_SHARE || m.spread < DARK_SPREAD) -> JunkCategory.Dark
                m.sharpness < BLUR_SHARPNESS && m.peak < BLUR_PEAK -> JunkCategory.Blurry
                else -> null
            }
        }

        internal fun measure(image: PixelImage, modified: Long): JunkMetrics {
            val gray = image.gray(64, 64).values
            val full = image.gray(image.width, image.height)
            val mean = gray.average().toFloat()
            val spread = sqrt(gray.sumOf { ((it - mean) * (it - mean)).toDouble() } / gray.size).toFloat()
            val count = gray.size.toFloat()
            return JunkMetrics(
                modified = modified,
                sharpness = PixelMath.sharpness(full),
                peak = PixelMath.peakSharpness(full),
                mean = mean,
                spread = spread,
                blackShare = gray.count { it < 24 } / count,
                whiteShare = gray.count { it > 244 } / count,
                litShare = gray.count { it > LIT_LEVEL } / count,
                highlight = gray.sortedArray()[gray.size - 1 - gray.size / 100].toFloat(),
            )
        }
    }
}
