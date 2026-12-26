package com.cleanme.core.compress

import java.io.ByteArrayOutputStream
import java.io.InputStream

/**
 * Metadata segments of a JPEG, moved between files byte for byte.
 *
 * Rewriting EXIF tag by tag loses maker notes and everything a library doesn't know; copying the
 * whole segment keeps it all. The picture is re-encoded without applying its rotation, so the
 * orientation in that segment stays true.
 */
internal object JpegSegments {
    private const val SOI = 0xD8
    private const val SOS = 0xDA
    private const val APP1 = 0xE1
    private val EXIF = "Exif\u0000\u0000".toByteArray(Charsets.ISO_8859_1)
    private val XMP = "http://ns.adobe.com/xap/1.0/\u0000".toByteArray(Charsets.ISO_8859_1)

    class Metadata(
        /** Payload of the EXIF segment, its marker excluded. */
        val exif: ByteArray?,
        /** The XMP packet as text. */
        val xmp: String?,
    )

    /** Reads up to the picture data only. `null` if it isn't a JPEG. */
    fun read(input: InputStream): Metadata? {
        if (input.read() != 0xFF || input.read() != SOI) return null
        var exif: ByteArray? = null
        var xmp: String? = null
        while (true) {
            var marker = input.read()
            while (marker == 0xFF) marker = input.read()
            if (marker < 0 || marker == SOS) break
            val length = (input.read() shl 8 or input.read()) - 2
            if (length < 0) break
            val payload = input.readNBytesCompat(length)
            if (payload.size < length) break
            if (marker == APP1 && exif == null && payload.startsWith(EXIF)) exif = payload
            if (marker == APP1 && xmp == null && payload.startsWith(XMP)) xmp = payload.decodeToString(XMP.size)
        }
        return Metadata(exif, xmp)
    }

    /**
     * [jpeg] with [exif] and [xmp] in place of its own. `null` keeps what the encoder wrote (it adds
     * its own XMP to HDR photos).
     */
    fun write(jpeg: ByteArray, exif: ByteArray?, xmp: String?): ByteArray {
        val output = ByteArrayOutputStream(jpeg.size + (exif?.size ?: 0) + 4096)
        output.write(0xFF)
        output.write(SOI)
        exif?.let { output.segment(it) }
        xmp?.let { output.segment(XMP + it.encodeToByteArray()) }
        var at = 2
        while (at + 4 <= jpeg.size) {
            val marker = jpeg[at + 1].toInt() and 0xFF
            if (jpeg[at].toInt() and 0xFF != 0xFF || marker == SOS) break
            val length = (jpeg[at + 2].toInt() and 0xFF shl 8) or (jpeg[at + 3].toInt() and 0xFF)
            val payload = jpeg.copyOfRange(at + 4, minOf(at + 2 + length, jpeg.size))
            val isReplaced = marker == APP1 &&
                (exif != null && payload.startsWith(EXIF) || xmp != null && payload.startsWith(XMP))
            if (!isReplaced) output.write(jpeg, at, length + 2)
            at += length + 2
        }
        output.write(jpeg, at, jpeg.size - at)
        return output.toByteArray()
    }

    private fun ByteArrayOutputStream.segment(payload: ByteArray) {
        val length = payload.size + 2
        require(length <= 0xFFFF) { "Segment too long" }
        write(0xFF)
        write(APP1)
        write(length shr 8)
        write(length and 0xFF)
        write(payload)
    }

    private fun ByteArray.startsWith(prefix: ByteArray) = size >= prefix.size && prefix.indices.all { this[it] == prefix[it] }

    private fun InputStream.readNBytesCompat(count: Int): ByteArray {
        val buffer = ByteArray(count)
        var read = 0
        while (read < count) {
            val step = read(buffer, read, count - read)
            if (step < 0) return buffer.copyOf(read)
            read += step
        }
        return buffer
    }
}

/** The XMP that tells galleries a video follows the picture. */
internal object MotionXmp {
    private val MOTION = Regex("""((?:GCamera|Camera):(?:MotionPhoto|MicroVideo))="1"""")

    /** The still of a former motion photo: same packet, the flag turned off. Same length, too. */
    fun withoutMotion(xmp: String): String = MOTION.replace(xmp) { "${it.groupValues[1]}=\"0\"" }

    fun hasGainMap(xmp: String): Boolean = "GainMap" in xmp

    /**
     * Adds a motion video of [length] bytes to an HDR photo's own XMP, which already lists the
     * picture and its gain map. `null` when the packet isn't laid out as expected.
     */
    fun addingMotion(xmp: String, length: Long, timestampUs: Long?): String? {
        val end = xmp.indexOf("</rdf:Seq>").takeIf { it >= 0 } ?: return null
        val description = Regex("<rdf:Description\\b").find(xmp) ?: return null
        val item = """<rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="video/mp4" Item:Semantic="MotionPhoto" Item:Length="$length" Item:Padding="0"/></rdf:li>"""
        val flags = buildString {
            append(""" xmlns:GCamera="http://ns.google.com/photos/1.0/camera/" GCamera:MotionPhoto="1" GCamera:MotionPhotoVersion="1"""")
            if (timestampUs != null) append(""" GCamera:MotionPhotoPresentationTimestampUs="$timestampUs"""")
        }
        return xmp.substring(0, description.range.last + 1) + flags + xmp.substring(description.range.last + 1, end) + item + xmp.substring(end)
    }

    fun timestamp(xmp: String): Long? =
        Regex("""PresentationTimestampUs="(-?\d+)"""").find(xmp)?.groupValues?.get(1)?.toLongOrNull()
}
