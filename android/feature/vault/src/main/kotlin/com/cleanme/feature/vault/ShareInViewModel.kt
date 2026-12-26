package com.cleanme.feature.vault

import android.content.Context
import android.net.Uri
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.util.Size
import android.webkit.MimeTypeMap
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.compress.CompressedFile
import com.cleanme.core.compress.MediaPublisher
import com.cleanme.core.compress.MediaShrinker
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.cleanup.Cleaner
import com.cleanme.core.data.cleanup.CleanupProgress
import com.cleanme.core.media.LibrarySnapshot
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.media.SystemPrompts
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import com.cleanme.core.resources.R
import com.cleanme.core.vault.VaultDraft
import com.cleanme.core.vault.VaultLibrary
import com.cleanme.core.vault.VaultLock
import dagger.hilt.android.lifecycle.HiltViewModel
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import java.util.UUID
import javax.inject.Inject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A photo or video another app shared, and the library item it is, when it can be found. */
data class SharedFile(
    val uri: Uri,
    val kind: MediaKind,
    val name: String,
    val mimeType: String,
    val bytes: Long,
    val original: MediaItem?,
    val thumbnail: ImageBitmap?,
) {
    val isVideo: Boolean get() = kind == MediaKind.Video
}

/** The steps after “Share → CleanMe”: hide in the vault or compress. */
sealed interface ShareStep {
    data object Loading : ShareStep
    data object Choose : ShareStep
    data object Setup : ShareStep
    data object Hiding : ShareStep

    /** [stayed]: some originals are still where they were. */
    data class Hidden(val stayed: Boolean) : ShareStep
    data object CompressSetup : ShareStep
    data class Compressing(val progress: Float) : ShareStep
    data class Compressed(val before: Long, val after: Long, val isSaved: Boolean = false) : ShareStep
    data class Failed(val message: Int) : ShareStep
}

@HiltViewModel
class ShareInViewModel @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val library: MediaLibrary,
    private val vault: VaultLibrary,
    private val shrinker: MediaShrinker,
    private val publisher: MediaPublisher,
    private val cleaner: Cleaner,
    private val progress: CleanupProgress,
    private val activity: ActivityLog,
    private val dispatchers: AppDispatchers,
    val prompts: SystemPrompts,
) : ViewModel() {
    var step by mutableStateOf<ShareStep>(ShareStep.Loading)
    var files by mutableStateOf(emptyList<SharedFile>())
        private set
    var level by mutableStateOf(MediaShrinker.Level.Gentle)
    val lock: VaultLock get() = vault.lock
    private val folder = context.cacheDir.resolve("vault-scratch/share-${UUID.randomUUID()}")
    private var results: List<Pair<SharedFile, CompressedFile>> = emptyList()
    val resultFiles: List<File> get() = results.map { it.second.file }
    val canReplace: Boolean get() = results.isNotEmpty() && results.all { it.first.original != null }
    private var hasLoaded = false

    fun load(uris: List<Uri>) {
        if (hasLoaded) return
        hasLoaded = true
        viewModelScope.launch {
            val snapshot = library.snapshot()
            files = withContext(dispatchers.io) { uris.mapNotNull { runCatching { read(it, snapshot) }.getOrNull() } }
            step = if (files.isEmpty()) ShareStep.Failed(R.string.couldnt_open_these_files) else ShareStep.Choose
        }
    }

    private fun read(uri: Uri, snapshot: LibrarySnapshot): SharedFile? {
        val resolver = context.contentResolver
        val type = resolver.getType(uri) ?: return null
        val kind = if (type.startsWith("video/")) MediaKind.Video else if (type.startsWith("image/")) MediaKind.Photo else return null
        val (name, bytes) = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) to cursor.getLong(1) else null
        } ?: return null
        val id = uri.takeIf { it.authority == MediaStore.AUTHORITY }?.lastPathSegment?.toLongOrNull()
        // By its row, or by name and exact size: a gallery may share through an address of its own.
        val original = id?.let(snapshot.byId::get)?.takeIf { it.kind == kind } ?: snapshot.items.firstOrNull { it.name == name && it.bytes == bytes && it.kind == kind }
        val thumbnail = runCatching { resolver.loadThumbnail(uri, Size(480, 480), null).asImageBitmap() }.getOrNull()
        return SharedFile(uri, kind, name ?: "shared", type, bytes, original, thumbnail)
    }

    // Hiding

    fun hide() {
        if (!lock.current.isSetUp) {
            step = ShareStep.Setup
            return
        }
        step = ShareStep.Hiding
        viewModelScope.launch {
            val originals = files.mapNotNull { it.original }
            // With the originals at hand they go right here, with one system prompt.
            val outcome = if (originals.isEmpty()) VaultLibrary.HideOutcome.Hidden else vault.hide(originals)
            val copied = files.filter { it.original == null || outcome != VaultLibrary.HideOutcome.Hidden }
            step = try {
                copied.forEach { copy(it) }
                activity.hidden(copied.size)
                ShareStep.Hidden(stayed = copied.isNotEmpty())
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                ShareStep.Failed(R.string.couldnt_hide_them_try_again)
            }
        }
    }

    private suspend fun copy(file: SharedFile) {
        val resolver = context.contentResolver
        val item = file.original
        vault.add(
            VaultDraft(
                file.kind, file.name, file.mimeType, item?.folder, item?.displayWidth ?: file.thumbnail?.width ?: 0, item?.displayHeight ?: file.thumbnail?.height ?: 0,
                item?.takenAt, item?.durationMs ?: 0, bytes = file.bytes,
            ),
            file.thumbnail?.asAndroidBitmap(),
        ) { checkNotNull(resolver.openInputStream(file.uri)) }
    }

    // Compressing

    fun estimate(level: MediaShrinker.Level): Long = files.sumOf { (it.bytes * level.ratio(it.isVideo, it.mimeType)).toLong() }

    fun compress() {
        step = ShareStep.Compressing(0f)
        viewModelScope.launch {
            folder.mkdirs()
            val done = mutableListOf<Pair<SharedFile, CompressedFile>>()
            files.forEachIndexed { index, file ->
                val result = try {
                    val extension = MimeTypeMap.getSingleton().getExtensionFromMimeType(file.mimeType) ?: "bin"
                    val plain = folder.resolve("$index.$extension")
                    withContext(dispatchers.io) { context.contentResolver.openInputStream(file.uri)?.use { input -> plain.outputStream().use { input.copyTo(it) } } }
                    shrinker.shrink(plain, file.mimeType, level, folder, file.original?.takenAt ?: System.currentTimeMillis()) { step = ShareStep.Compressing((index + it) / files.size) }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                    null
                }
                if (result != null) done += file to result
                step = ShareStep.Compressing((index + 1f) / files.size)
            }
            results = done
            activity.compressedFromShare(done.size)
            step = ShareStep.Compressed(done.sumOf { it.first.bytes }, done.sumOf { it.second.bytes })
        }
    }

    /** Swaps the originals for the copies, or just saves the copies when the originals aren't in the library. */
    fun save() {
        val shown = step as? ShareStep.Compressed ?: return
        viewModelScope.launch {
            val copies = results.map { (file, copy) ->
                val original = file.original
                original to if (original != null) publisher.publish(copy, original)
                else publisher.publish(copy.file, file.kind, copy.mimeType, file.name.substringBeforeLast('.') + "." + copy.extension, null, null)
            }
            val originals = copies.mapNotNull { it.first }
            if (originals.isNotEmpty()) {
                val gone = cleaner.delete(originals, countsAsCleanup = false).mapTo(HashSet()) { it.id }
                publisher.remove(copies.filter { (original, _) -> original != null && original.id !in gone }.map { it.second }, originals.first().kind)
                if (gone.isEmpty()) return@launch
                val saved = results.filter { it.first.original?.id in gone }.sumOf { it.first.bytes - it.second.bytes }
                progress.record(saved, gone.size, CleanupProgress.Source.Compression)
            }
            step = shown.copy(isSaved = true)
        }
    }

    override fun onCleared() {
        folder.deleteRecursively()
    }
}
