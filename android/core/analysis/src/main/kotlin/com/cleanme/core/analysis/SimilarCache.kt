package com.cleanme.core.analysis

import android.util.AtomicFile
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File

/** How good a photo looks, used to pick the keeper among similar shots. */
data class PhotoQuality(
    /** Exposure, contrast and color, 0…1. */
    val look: Float,
    /** Variance of the Laplacian: higher is sharper. */
    val sharpness: Float,
    /** Average face quality 0…1; `null` when there are no faces. */
    val faces: Float?,
)

/**
 * What the scanner learned about each photo, kept between launches so a repeat scan only looks at
 * new or edited photos. A compact binary file in the cache folder: the system may purge it, which
 * only makes the next scan slower.
 */
internal class SimilarCache(private val file: File) {
    class Entry(
        /** `modifiedAt` the entry was computed for; any edit invalidates it. */
        val modified: Long,
        @Volatile var hash: Long? = null,
        @Volatile var descriptor: ByteArray? = null,
        @Volatile var quality: PhotoQuality? = null,
    )

    fun load(): Map<Long, Entry> = runCatching {
        DataInputStream(AtomicFile(file).openRead().buffered()).use { input ->
            check(input.readInt() == VERSION)
            buildMap {
                repeat(input.readInt()) {
                    val id = input.readLong()
                    val modified = input.readLong()
                    val flags = input.readByte().toInt()
                    val hash = if (flags and 1 != 0) input.readLong() else null
                    val descriptor = if (flags and 2 != 0) ByteArray(PixelMath.DESCRIPTOR_SIZE).also(input::readFully) else null
                    val quality = if (flags and 4 != 0) {
                        PhotoQuality(input.readFloat(), input.readFloat(), input.readFloat().takeIf { it >= 0 })
                    } else {
                        null
                    }
                    put(id, Entry(modified, hash, descriptor, quality))
                }
            }
        }
    }.getOrDefault(emptyMap())

    fun save(entries: Map<Long, Entry>) {
        val atomic = AtomicFile(file)
        val stream = runCatching { atomic.startWrite() }.getOrNull() ?: return
        try {
            val output = DataOutputStream(stream.buffered())
            output.writeInt(VERSION)
            output.writeInt(entries.size)
            for ((id, entry) in entries) {
                val hash = entry.hash
                val descriptor = entry.descriptor
                val quality = entry.quality
                output.writeLong(id)
                output.writeLong(entry.modified)
                output.writeByte((if (hash != null) 1 else 0) or (if (descriptor != null) 2 else 0) or (if (quality != null) 4 else 0))
                hash?.let(output::writeLong)
                descriptor?.let(output::write)
                quality?.let {
                    output.writeFloat(it.look)
                    output.writeFloat(it.sharpness)
                    output.writeFloat(it.faces ?: -1f)
                }
            }
            output.flush()
            atomic.finishWrite(stream)
        } catch (_: Exception) {
            atomic.failWrite(stream)
        }
    }

    fun delete() = AtomicFile(file).delete()

    private companion object {
        /** Bump when fingerprints change meaning: old files are then ignored. */
        const val VERSION = 1
    }
}
