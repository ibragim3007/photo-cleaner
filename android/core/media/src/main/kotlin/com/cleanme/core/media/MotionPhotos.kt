package com.cleanme.core.media

import android.content.Context
import android.provider.MediaStore
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.model.MediaItem
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.withContext
import javax.inject.Inject
import javax.inject.Singleton

/** A photo with a short video glued to the end of its file. [videoBytes] is that video. */
data class MotionPhoto(val item: MediaItem, val videoBytes: Long)

/**
 * Android's Live Photos: a JPEG or HEIC with an MP4 appended to it, described in the photo's XMP.
 * MediaStore keeps that XMP in its index, so the whole library is checked without opening files.
 */
@Singleton
class MotionPhotos @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val library: MediaLibrary,
    private val dispatchers: AppDispatchers,
) {
    private var known: Pair<Int, List<MotionPhoto>>? = null

    /** Every motion photo of the library, newest first. */
    suspend fun all(): List<MotionPhoto> {
        val snapshot = library.snapshot()
        known?.let { (revision, photos) -> if (revision == snapshot.revision) return photos }
        val videos = withContext(dispatchers.io) { runCatching(::query).getOrDefault(emptyMap()) }
        val photos = snapshot.photos.mapNotNull { item -> videos[item.id]?.takeIf { it < item.bytes }?.let { MotionPhoto(item, it) } }
        known = snapshot.revision to photos
        return photos
    }

    private fun query(): Map<Long, Long> {
        val found = mutableMapOf<Long, Long>()
        context.contentResolver.query(
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.XMP),
            "${MediaStore.MediaColumns.XMP} LIKE ? OR ${MediaStore.MediaColumns.XMP} LIKE ?",
            arrayOf("%MotionPhoto=\"1\"%", "%MicroVideo=\"1\"%"), null,
        )?.use { cursor ->
            while (cursor.moveToNext()) {
                val xmp = cursor.getBlob(1)?.decodeToString() ?: continue
                videoLength(xmp)?.let { found[cursor.getLong(0)] = it }
            }
        }
        return found
    }

    companion object {
        private val ITEM = Regex("""<Container:Item\b[^>]*>""")
        private val SEMANTIC = Regex("""Item:Semantic="MotionPhoto"""")
        private val LENGTH = Regex("""Item:Length="(\d+)"""")
        private val OFFSET = Regex("""MicroVideoOffset="(\d+)"""")

        /** Bytes at the end of the file taken by the video; `null` when the XMP doesn't say. */
        fun videoLength(xmp: String): Long? {
            val item = ITEM.findAll(xmp).map { it.value }.firstOrNull(SEMANTIC::containsMatchIn)
            return (item?.let(LENGTH::find) ?: OFFSET.find(xmp))?.groupValues?.get(1)?.toLongOrNull()?.takeIf { it > 0 }
        }
    }
}
