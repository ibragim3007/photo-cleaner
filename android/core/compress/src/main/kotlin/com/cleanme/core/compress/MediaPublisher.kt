package com.cleanme.core.compress

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.media.mediaUri
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.withContext
import java.io.File
import java.io.InputStream
import javax.inject.Inject
import javax.inject.Singleton

/** Adds files to the library as new photos and videos. */
@Singleton
class MediaPublisher @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val library: MediaLibrary,
    private val dispatchers: AppDispatchers,
) {
    /** Puts a lighter copy next to [original], in its folder and under its name. Returns the new row. */
    suspend fun publish(copy: CompressedFile, original: MediaItem): Long =
        publish(copy.file, original.kind, copy.mimeType, original.name.substringBeforeLast('.') + "." + copy.extension, original.folder, original.takenAt)

    /** [folder] is only a wish: apps may add media to the camera, picture and movie folders alone. */
    suspend fun publish(file: File, kind: MediaKind, mimeType: String, name: String, folder: String?, takenAt: Long?): Long =
        withContext(dispatchers.io) {
            file.inputStream().use { publish(it, kind, mimeType, name, folder, takenAt) }
        }

    private fun publish(input: InputStream, kind: MediaKind, mimeType: String, name: String, folder: String?, takenAt: Long?): Long {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            put(MediaStore.MediaColumns.RELATIVE_PATH, folder?.takeIf { isAllowed(it, kind) } ?: "${defaultRoot(kind)}/CleanMe/")
            if (takenAt != null) put(MediaStore.MediaColumns.DATE_TAKEN, takenAt)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val collection = if (kind == MediaKind.Video) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val uri = resolver.insert(collection, values) ?: throw CompressException(CompressError.Unknown)
        try {
            resolver.openOutputStream(uri, "w")?.use { input.copyTo(it) } ?: throw CompressException(CompressError.Unknown)
            if (takenAt != null) backdate(uri, takenAt)
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (failure: Exception) {
            resolver.delete(uri, null, null)
            throw failure
        }
        library.invalidate()
        return ContentUris.parseId(uri)
    }

    /**
     * Gives the file itself the original's time. The system reads the date again from the file: one in
     * EXIF without a time zone counts only when the file's time agrees, and a file without any goes by
     * its own time alone.
     */
    private fun backdate(uri: Uri, takenAt: Long) {
        runCatching {
            @Suppress("DEPRECATION")
            val column = MediaStore.MediaColumns.DATA
            context.contentResolver.query(uri, arrayOf(column), null, null, null)?.use { if (it.moveToFirst()) File(it.getString(0)).setLastModified(takenAt) }
        }
    }

    /** Takes back copies this app added: no confirmation needed for its own files. */
    suspend fun remove(ids: Collection<Long>, kind: MediaKind) = withContext(dispatchers.io) {
        for (id in ids) runCatching { context.contentResolver.delete(mediaUri(id, kind), null, null) }
        library.invalidate()
    }

    private fun isAllowed(folder: String, kind: MediaKind): Boolean {
        val root = folder.substringBefore('/')
        return root == Environment.DIRECTORY_DCIM || root == Environment.DIRECTORY_PICTURES ||
            kind == MediaKind.Video && root == Environment.DIRECTORY_MOVIES
    }

    private fun defaultRoot(kind: MediaKind) = if (kind == MediaKind.Video) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
}
