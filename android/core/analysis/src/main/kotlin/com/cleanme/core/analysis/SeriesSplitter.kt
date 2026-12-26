package com.cleanme.core.analysis

import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.media.MediaPixels
import com.cleanme.core.model.MediaItem
import javax.inject.Inject
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/** Splits a run of shots where the picture changes, by the same measures as the similar photos search. */
class SeriesSplitter @Inject constructor(private val pixels: MediaPixels, private val dispatchers: AppDispatchers) {
    /** Neighbors that look alike stay together, [limit] at most. */
    suspend fun split(run: List<MediaItem>, limit: Int): List<List<MediaItem>> = withContext(dispatchers.default) {
        val looks = run.mapNotNull { item ->
            ensureActive()
            pixels.thumbnail(item, SIDE)?.let { item to PixelMath.sceneDescriptor(it.pixels(SIDE)) }
        }
        chain(looks, limit) { a, b -> PixelMath.distance(a.second, b.second) <= SimilarScanner.SIMILAR_DISTANCE }.map { series -> series.map { it.first } }
    }

    companion object {
        private const val SIDE = 256

        fun <T> chain(items: List<T>, limit: Int, isSimilar: (T, T) -> Boolean): List<List<T>> {
            val series = mutableListOf<MutableList<T>>()
            for (item in items) {
                val last = series.lastOrNull()
                if (last != null && last.size < limit && isSimilar(last.last(), item)) last += item else series += mutableListOf(item)
            }
            return series.filter { it.size > 1 }
        }
    }
}
