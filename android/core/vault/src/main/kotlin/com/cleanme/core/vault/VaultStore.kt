package com.cleanme.core.vault

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.AtomicFile
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import com.cleanme.core.common.AppJson
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.serialization.KSerializer
import kotlinx.serialization.builtins.ListSerializer

/**
 * Encrypted files on disk, outside backups (the key stays on this phone, so a copy could never be
 * opened anyway):
 *
 *     vault/items/<id>/meta.bin    the VaultItem as JSON
 *     vault/items/<id>/thumb.bin   small JPEG for the grid
 *     vault/items/<id>/media.bin   the file itself
 *     vault/staging/<id>/          an item being written; moved into items/ when complete
 *     vault/albums.bin
 *
 * Each item is its own folder, so a crash mid-import leaves only a stray staging folder behind.
 */
@Singleton
class VaultStore @Inject constructor(@ApplicationContext context: Context, keys: VaultKeys) {
    private val crypto = VaultCrypto(keys::fileKey)
    private val root = context.noBackupFilesDir.resolve("vault")
    private val items = root.resolve("items")
    private val staging = root.resolve("staging")
    private val albums = root.resolve("albums.bin")
    private val scratch = context.cacheDir.resolve(SCRATCH)

    init {
        staging.deleteRecursively()
        createFolders()
    }

    /** How many things are inside, known while the vault is locked. */
    fun count(): Int = items.list()?.size ?: 0

    /** Every item, newest capture first. */
    fun load(): List<VaultItem> = items.listFiles().orEmpty()
        .mapNotNull { read(it.resolve(META), VaultItem.serializer()) }
        .sortedByDescending { it.sortDate }

    fun thumbnail(id: String): Bitmap? = runCatching {
        val data = crypto.open(items.resolve(id).resolve(THUMB).readBytes())
        BitmapFactory.decodeByteArray(data, 0, data.size)
    }.getOrNull()

    /** The whole plain file in memory: photos only. */
    fun data(item: VaultItem): ByteArray = ByteArrayOutputStream(item.bytes.toInt()).also { output ->
        items.resolve(item.id).resolve(MEDIA).inputStream().buffered().use { crypto.open(it, output) }
    }.toByteArray()

    /** Decrypts the item into [folder] under the name it had in the library. */
    fun export(item: VaultItem, folder: File): File {
        folder.mkdirs()
        val file = folder.resolve(item.name.replace('/', '_').ifEmpty { item.id })
        items.resolve(item.id).resolve(MEDIA).inputStream().buffered().use { input ->
            file.outputStream().buffered().use { crypto.open(input, it) }
        }
        return file
    }

    /** Encrypts the file and adds the item. The original is left where it was. */
    fun add(draft: VaultDraft, input: InputStream, thumbnail: Bitmap?, now: Long): VaultItem {
        val id = UUID.randomUUID().toString()
        val stage = staging.resolve(id).apply { mkdirs() }
        try {
            val counting = CountingStream(input)
            stage.resolve(MEDIA).outputStream().buffered().use { crypto.seal(counting, it) }
            thumbnail?.let { stage.resolve(THUMB).writeBytes(crypto.seal(it.jpeg())) }
            val item = VaultItem(
                id = id, kind = draft.kind, name = draft.name, folder = draft.folder, mimeType = draft.mimeType, bytes = counting.count,
                width = draft.width, height = draft.height, takenAt = draft.takenAt, addedAt = now, durationMs = draft.durationMs,
                isFavorite = draft.isFavorite, isMotion = draft.isMotion,
            )
            write(stage.resolve(META), VaultItem.serializer(), item)
            check(stage.renameTo(items.resolve(id)))
            return item
        } finally {
            stage.deleteRecursively()
        }
    }

    /** Saves changed details. */
    fun update(item: VaultItem) = write(items.resolve(item.id).resolve(META), VaultItem.serializer(), item)

    /** Swaps the file for a new plain one, e.g. a compressed copy. */
    fun replace(item: VaultItem, file: File, mimeType: String, extension: String): VaultItem {
        val folder = items.resolve(item.id)
        val temporary = folder.resolve("$MEDIA.new")
        file.inputStream().buffered().use { input -> temporary.outputStream().buffered().use { crypto.seal(input, it) } }
        check(temporary.renameTo(folder.resolve(MEDIA)))
        val next = item.copy(bytes = file.length(), mimeType = mimeType, name = item.name.substringBeforeLast('.') + "." + extension)
        update(next)
        return next
    }

    fun delete(id: String) {
        items.resolve(id).deleteRecursively()
    }

    fun loadAlbums(): List<VaultAlbum> = read(albums, ListSerializer(VaultAlbum.serializer())).orEmpty()
    fun saveAlbums(list: List<VaultAlbum>) = write(albums, ListSerializer(VaultAlbum.serializer()), list)

    fun wipe() {
        root.deleteRecursively()
        clearScratch()
        createFolders()
    }

    /**
     * A fresh folder for plain files that must not outlive their use (share, play, restore).
     * Cleared at every launch and whenever the vault locks.
     */
    fun scratchFolder(): File = scratch.resolve(UUID.randomUUID().toString()).apply { mkdirs() }

    fun clearScratch() {
        scratch.deleteRecursively()
    }

    private fun createFolders() {
        items.mkdirs()
        staging.mkdirs()
    }

    private fun <T> read(file: File, serializer: KSerializer<T>): T? = runCatching {
        AppJson.decodeFromString(serializer, crypto.open(AtomicFile(file).readFully()).decodeToString())
    }.getOrNull()

    private fun <T> write(file: File, serializer: KSerializer<T>, value: T) {
        val atomic = AtomicFile(file)
        val stream = atomic.startWrite()
        try {
            stream.write(crypto.seal(AppJson.encodeToString(serializer, value).encodeToByteArray()))
            atomic.finishWrite(stream)
        } catch (failure: Exception) {
            atomic.failWrite(stream)
            throw failure
        }
    }

    private fun Bitmap.jpeg() = ByteArrayOutputStream().also { compress(Bitmap.CompressFormat.JPEG, 80, it) }.toByteArray()

    private class CountingStream(private val input: InputStream) : InputStream() {
        var count = 0L
        override fun read(): Int = input.read().also { if (it >= 0) count++ }
        override fun read(b: ByteArray, off: Int, len: Int): Int = input.read(b, off, len).also { if (it > 0) count += it }
    }

    companion object {
        /** In the cache folder; the file provider shares from here. */
        const val SCRATCH = "vault-scratch"
        private const val META = "meta.bin"
        private const val THUMB = "thumb.bin"
        private const val MEDIA = "media.bin"
    }
}
