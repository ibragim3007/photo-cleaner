package com.cleanme.core.vault

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.provider.MediaStore
import android.util.LruCache
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.compress.MediaPublisher
import com.cleanme.core.compress.MediaShrinker
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.cleanup.Cleaner
import com.cleanme.core.data.settings.Erasable
import com.cleanme.core.media.MediaPixels
import com.cleanme.core.media.MotionPhotos
import com.cleanme.core.media.uri
import com.cleanme.core.model.MediaItem
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import dagger.multibindings.IntoSet
import java.io.File
import java.io.InputStream
import java.nio.ByteBuffer
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.max
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The vault as the app sees it: what's inside, moving media in and out, albums, compression. The
 * swipe screens hide into it, the vault screen shows it.
 */
@Singleton
class VaultLibrary @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val store: VaultStore,
    val lock: VaultLock,
    private val cleaner: Cleaner,
    private val pixels: MediaPixels,
    private val motion: MotionPhotos,
    private val publisher: MediaPublisher,
    private val shrinker: MediaShrinker,
    private val activity: ActivityLog,
    private val time: AppTime,
    private val dispatchers: AppDispatchers,
    @ApplicationScope scope: CoroutineScope,
) {
    data class State(
        /** Decrypted only while the vault is open; emptied the moment it locks. */
        val items: List<VaultItem> = emptyList(),
        val albums: List<VaultAlbum> = emptyList(),
        val isLoaded: Boolean = false,
        /** How many things are inside, known while locked. */
        val count: Int = 0,
        /** Files done and all of them, while compressing. */
        val compressing: Pair<Int, Int>? = null,
    )

    enum class HideOutcome { Hidden, Declined, Failed }

    private val state = MutableStateFlow(State(count = store.count()))
    val flow: StateFlow<State> = state.asStateFlow()

    /** The first “Hide” before the vault exists: the app shows the setup and answers. */
    private val setup = MutableStateFlow<CompletableDeferred<Boolean>?>(null)
    val setupRequest: StateFlow<CompletableDeferred<Boolean>?> = setup.asStateFlow()

    private val thumbnails = LruCache<String, Bitmap>(400)

    init {
        store.clearScratch()
        scope.launch {
            var wasUnlocked = false
            lock.flow.collect { if (wasUnlocked && !it.isUnlocked) forgetDecrypted(); wasUnlocked = it.isUnlocked }
        }
    }

    /** Reads everything; only once the vault is open. */
    suspend fun load() {
        if (!lock.current.isUnlocked) return
        val (items, albums) = withContext(dispatchers.io) { store.load() to store.loadAlbums() }
        if (lock.current.isUnlocked) state.value = state.value.copy(items = items, albums = albums, isLoaded = true, count = items.size)
    }

    private fun forgetDecrypted() {
        state.value = State(count = store.count())
        thumbnails.evictAll()
    }

    // Pictures

    suspend fun thumbnail(id: String): Bitmap? = thumbnails[id] ?: withContext(dispatchers.io) { store.thumbnail(id) }
        ?.also { if (lock.current.isUnlocked) thumbnails.put(id, it) }

    /** A screen-sized photo for the viewer. */
    suspend fun picture(item: VaultItem, maxSide: Int): Bitmap? = withContext(dispatchers.io) {
        runCatching {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(store.data(item)))) { decoder, info, _ ->
                val scale = maxSide.toFloat() / max(info.size.width, info.size.height)
                if (scale < 1) decoder.setTargetSize((info.size.width * scale).toInt(), (info.size.height * scale).toInt())
            }
        }.getOrNull()
    }

    /** Plain copies in a scratch folder, for playing and sharing. */
    suspend fun plainFiles(items: List<VaultItem>): List<File> = withContext(dispatchers.io) {
        val folder = store.scratchFolder()
        items.mapNotNull { runCatching { store.export(it, folder) }.getOrNull() }
    }

    // In

    /**
     * Moves library media into the vault: sets it up if needed, encrypts copies, removes the
     * originals with one system prompt. Declined there, the copies are dropped again: nothing ends
     * up in two places.
     */
    suspend fun hide(items: List<MediaItem>): HideOutcome {
        if (items.isEmpty()) return HideOutcome.Declined
        if (!lock.current.isSetUp && !requestSetup()) return HideOutcome.Declined
        val moving = motion.all().mapTo(HashSet()) { it.item.id }
        val added = mutableListOf<VaultItem>()
        try {
            for (item in items) {
                added += add(draft(item, item.id in moving), pixels.thumbnail(item, THUMB)) { open(item) }
            }
            val gone = lock.stayingOpen { cleaner.delete(items, countsAsCleanup = false) }
            if (gone.size < items.size) {
                val stayed = items.map { it.id } - gone.map { it.id }.toSet()
                rollback(added.filterIndexed { index, _ -> items[index].id in stayed })
                if (gone.isEmpty()) return HideOutcome.Declined
            }
        } catch (cancelled: CancellationException) {
            rollback(added)
            throw cancelled
        } catch (_: Exception) {
            rollback(added)
            return HideOutcome.Failed
        }
        activity.hidden(added.size)
        refresh(added)
        return HideOutcome.Hidden
    }

    /** Adds a file that isn't in the library (or whose original is dealt with elsewhere). */
    suspend fun add(draft: VaultDraft, thumbnail: Bitmap?, open: () -> InputStream): VaultItem = withContext(dispatchers.io) {
        open().use { store.add(draft, it, thumbnail, time.millis()) }
    }

    fun rollback(added: List<VaultItem>) {
        added.forEach { store.delete(it.id) }
        state.value = state.value.copy(count = store.count())
    }

    private fun refresh(added: List<VaultItem>) {
        val current = state.value
        val items = if (current.isLoaded) (current.items + added).sortedByDescending { it.sortDate } else current.items
        state.value = current.copy(items = items, count = store.count())
    }

    private suspend fun requestSetup(): Boolean {
        val request = CompletableDeferred<Boolean>()
        setup.value?.complete(false)
        setup.value = request
        try { return request.await() } finally { setup.value = null }
    }

    private fun draft(item: MediaItem, isMotion: Boolean) = VaultDraft(
        kind = item.kind, name = item.name, mimeType = item.mimeType, folder = item.folder, width = item.displayWidth, height = item.displayHeight,
        takenAt = item.takenAt, durationMs = item.durationMs, isFavorite = item.isFavorite, isMotion = isMotion, bytes = item.bytes,
    )

    /** The file as it is on disk, its place included when the permission allows. */
    private fun open(item: MediaItem): InputStream {
        val resolver = context.contentResolver
        val stream = runCatching { resolver.openInputStream(MediaStore.setRequireOriginal(item.uri)) }.getOrNull() ?: resolver.openInputStream(item.uri)
        return checkNotNull(stream) { "Can't read ${item.id}" }.buffered()
    }

    // Out

    /** Puts items back into the photo library, then removes them from the vault. */
    suspend fun restore(items: List<VaultItem>): Int {
        val folder = store.scratchFolder()
        val restored = mutableSetOf<String>()
        for (item in items) {
            try {
                val file = withContext(dispatchers.io) { store.export(item, folder) }
                publisher.publish(file, item.kind, item.mimeType, item.name, item.folder, item.takenAt)
                file.delete()
                restored += item.id
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // It stays in the vault.
            }
        }
        remove(restored)
        return restored.size
    }

    /** Erased for good: there are no copies anywhere. */
    suspend fun delete(items: List<VaultItem>) = remove(items.mapTo(HashSet()) { it.id })

    private suspend fun remove(ids: Set<String>) {
        withContext(dispatchers.io) { ids.forEach(store::delete) }
        ids.forEach(thumbnails::remove)
        state.value = state.value.let { s -> s.copy(items = s.items.filter { it.id !in ids }, count = store.count()) }
    }

    /** The whole vault: files, albums, the key and the code. */
    fun eraseEverything() {
        lock.reset()
        store.wipe()
        forgetDecrypted()
    }

    // Favorites and albums

    suspend fun toggleFavorite(items: List<VaultItem>) {
        val makeFavorite = !items.all { it.isFavorite }
        update(items) { it.copy(isFavorite = makeFavorite) }
    }

    suspend fun createAlbum(title: String): VaultAlbum? {
        val name = title.trim().ifEmpty { return null }
        return VaultAlbum(UUID.randomUUID().toString(), name).also { saveAlbums(state.value.albums + it) }
    }

    suspend fun renameAlbum(id: String, title: String) {
        val name = title.trim().ifEmpty { return }
        saveAlbums(state.value.albums.map { if (it.id == id) it.copy(title = name) else it })
    }

    /** The album goes; its photos stay in the vault. */
    suspend fun deleteAlbum(id: String) {
        saveAlbums(state.value.albums.filter { it.id != id })
        update(state.value.items.filter { id in it.albums }) { it.copy(albums = it.albums - id) }
    }

    /** Adds all to the album, or takes them out if they're all already there. Returns `true` when added. */
    suspend fun toggleAlbum(items: List<VaultItem>, id: String): Boolean {
        val adds = !items.all { id in it.albums }
        update(items) { it.copy(albums = if (adds) it.albums + id else it.albums - id) }
        return adds
    }

    private suspend fun saveAlbums(albums: List<VaultAlbum>) {
        state.value = state.value.copy(albums = albums)
        withContext(dispatchers.io) { store.saveAlbums(albums) }
    }

    private suspend fun update(items: List<VaultItem>, change: (VaultItem) -> VaultItem) {
        val ids = items.mapTo(HashSet()) { it.id }
        val next = state.value.items.map { if (it.id in ids) change(it) else it }
        state.value = state.value.copy(items = next)
        withContext(dispatchers.io) { next.filter { it.id in ids }.forEach(store::update) }
    }

    // Compression

    /** Sizes before and after compressing at [level], roughly. */
    fun estimate(items: List<VaultItem>, level: MediaShrinker.Level): Pair<Long, Long> =
        items.sumOf { it.bytes } to items.sumOf { (it.bytes * level.ratio(it.isVideo, it.mimeType)).toLong() }

    /** Re-encodes inside the vault; returns the bytes saved. */
    suspend fun compress(items: List<VaultItem>, level: MediaShrinker.Level): Long {
        var saved = 0L
        try {
            items.forEachIndexed { index, item ->
                state.value = state.value.copy(compressing = index to items.size)
                // Re-encoding would tear the motion off its picture.
                if (item.isMotion || !lock.current.isUnlocked) return@forEachIndexed
                val updated = runCatching {
                    withContext(dispatchers.io) {
                        val folder = store.scratchFolder()
                        try {
                            val plain = store.export(item, folder)
                            shrinker.shrink(plain, item.mimeType, level, folder, item.sortDate)?.let { store.replace(item, it.file, it.mimeType, it.extension) }
                        } finally {
                            folder.deleteRecursively()
                        }
                    }
                }.getOrNull() ?: return@forEachIndexed
                saved += item.bytes - updated.bytes
                state.value = state.value.let { s -> s.copy(items = s.items.map { if (it.id == item.id) updated else it }) }
            }
        } finally {
            state.value = state.value.copy(compressing = null)
        }
        return saved
    }

    private companion object {
        const val THUMB = 480
    }
}

@Module
@InstallIn(SingletonComponent::class)
internal object VaultModule {
    /** “Delete Account” erases the vault too. */
    @Provides
    @IntoSet
    fun erasable(vault: VaultLibrary): Erasable = Erasable(vault::eraseEverything)
}
