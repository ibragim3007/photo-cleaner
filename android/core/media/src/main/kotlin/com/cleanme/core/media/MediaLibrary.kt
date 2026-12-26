package com.cleanme.core.media

import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.database.ContentObserver
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.MediaStore.Files.FileColumns
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.PhotoAccess
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.coroutines.coroutineContext

/** Everything in the library at one moment, newest first. */
class LibrarySnapshot(val revision: Int, val items: List<MediaItem>) {
    val byId: Map<Long, MediaItem> by lazy(LazyThreadSafetyMode.PUBLICATION) { items.associateBy { it.id } }
    val photos: List<MediaItem> by lazy(LazyThreadSafetyMode.PUBLICATION) { items.filter { it.kind == MediaKind.Photo } }
    val videos: List<MediaItem> by lazy(LazyThreadSafetyMode.PUBLICATION) { items.filter { it.kind == MediaKind.Video } }

    fun items(ids: Collection<Long>): List<MediaItem> = ids.mapNotNull(byId::get)

    companion object {
        val Empty = LibrarySnapshot(-1, emptyList())
    }
}

/** The photos and videos of the phone. */
interface MediaLibrary {
    /** Goes up with every change of the library; what was measured for an older one is stale. */
    val revision: StateFlow<Int>

    /** The library as it is now. Read once and shared until something changes. */
    suspend fun snapshot(): LibrarySnapshot

    /** The last one read, if it's still true. Never waits. */
    fun cached(): LibrarySnapshot?

    /** The app itself changed the library: don't wait for the system to say so. */
    fun invalidate()
}

/** A library of fixed items, for tests. */
class FixedMediaLibrary(items: List<MediaItem>) : MediaLibrary {
    private val fixed = LibrarySnapshot(0, items)
    override val revision = MutableStateFlow(0)
    override suspend fun snapshot() = fixed
    override fun cached() = fixed
    override fun invalidate() = Unit
}

val MediaItem.uri: Uri get() = mediaUri(id, kind)

fun mediaUri(id: Long, kind: MediaKind): Uri = ContentUris.withAppendedId(
    if (kind == MediaKind.Video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
    id,
)

/**
 * Reads the library from MediaStore.
 *
 * Sizes, dates and dimensions all come from its index, so the whole library takes one query. The
 * list is kept in memory and shared: every mode filters the same snapshot instead of asking again.
 */
@Singleton
class MediaStoreLibrary @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val access: MediaAccess,
    private val dispatchers: AppDispatchers,
    @param:ApplicationScope private val scope: CoroutineScope,
) : MediaLibrary {
    private val revisions = MutableStateFlow(0)
    override val revision: StateFlow<Int> = revisions.asStateFlow()

    private var loading: Pair<Int, Deferred<LibrarySnapshot>>? = null
    private var latest: LibrarySnapshot? = null
    private var isObserving = false

    init {
        scope.launch {
            // Other access shows other photos.
            var known = access.access.value
            access.access.collect { if (it != known) { known = it; invalidate() } }
        }
    }

    override fun cached(): LibrarySnapshot? = latest?.takeIf { it.revision == revisions.value }

    override fun invalidate() {
        revisions.value++
    }

    override suspend fun snapshot(): LibrarySnapshot = withContext(dispatchers.main) {
        observe()
        while (true) {
            val revision = revisions.value
            cached()?.let { return@withContext it }
            val running = loading?.takeIf { it.first == revision }?.second
                ?: scope.async(dispatchers.io) { LibrarySnapshot(revision, query()) }.also { loading = revision to it }
            val result = running.await()
            if (result.revision == revisions.value) {
                latest = result
                loading = null
                return@withContext result
            }
        }
        @Suppress("UNREACHABLE_CODE")
        LibrarySnapshot.Empty
    }

    private fun observe() {
        if (isObserving || !access.current.isGranted) return
        isObserving = true
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) = invalidate()
        }
        context.contentResolver.registerContentObserver(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, true, observer)
        context.contentResolver.registerContentObserver(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, true, observer)
    }

    private suspend fun query(): List<MediaItem> {
        if (!access.current.isGranted) return emptyList()
        val items = mutableListOf<MediaItem>()
        context.contentResolver.query(
            MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL),
            PROJECTION,
            "${FileColumns.MEDIA_TYPE} IN (${FileColumns.MEDIA_TYPE_IMAGE}, ${FileColumns.MEDIA_TYPE_VIDEO})",
            null, null,
        )?.use { cursor ->
            val columns = IntArray(PROJECTION.size) { cursor.getColumnIndexOrThrow(PROJECTION[it]) }
            while (cursor.moveToNext()) {
                coroutineContext.ensureActive()
                val added = cursor.getLong(columns[8]) * 1000
                val modified = cursor.getLong(columns[9]) * 1000
                val taken = cursor.getLong(columns[10])
                items += MediaItem(
                    id = cursor.getLong(columns[0]),
                    kind = if (cursor.getInt(columns[1]) == FileColumns.MEDIA_TYPE_VIDEO) MediaKind.Video else MediaKind.Photo,
                    name = cursor.getString(columns[2]).orEmpty(),
                    folder = cursor.getString(columns[3]).orEmpty(),
                    mimeType = cursor.getString(columns[4]).orEmpty(),
                    bytes = cursor.getLong(columns[5]),
                    width = cursor.getInt(columns[6]),
                    height = cursor.getInt(columns[7]),
                    takenAt = if (taken > 0) taken else minOf(modified, added).takeIf { it > 0 } ?: added,
                    modifiedAt = modified,
                    durationMs = cursor.getLong(columns[11]),
                    isFavorite = cursor.getInt(columns[12]) == 1,
                    orientation = cursor.getInt(columns[13]),
                )
            }
        }
        items.sortByDescending { it.takenAt }
        return items
    }

    private companion object {
        val PROJECTION = arrayOf(
            FileColumns._ID, FileColumns.MEDIA_TYPE, FileColumns.DISPLAY_NAME, FileColumns.RELATIVE_PATH,
            FileColumns.MIME_TYPE, FileColumns.SIZE, FileColumns.WIDTH, FileColumns.HEIGHT, FileColumns.DATE_ADDED,
            FileColumns.DATE_MODIFIED, FileColumns.DATE_TAKEN, FileColumns.DURATION, FileColumns.IS_FAVORITE,
            FileColumns.ORIENTATION,
        )
    }
}

/** Bytes a file really has now, for one read straight after a change. */
fun ContentResolver.sizeOf(uri: Uri): Long =
    runCatching { openAssetFileDescriptor(uri, "r")?.use { it.length } }.getOrNull() ?: 0
