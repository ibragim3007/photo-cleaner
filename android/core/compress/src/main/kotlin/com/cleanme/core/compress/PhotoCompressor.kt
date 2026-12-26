package com.cleanme.core.compress

import android.content.ContentResolver
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.MediaStore
import androidx.exifinterface.media.ExifInterface
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.media.uri
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.max
import kotlin.math.roundToInt

/** A lighter copy, written to a temporary file. */
class CompressedFile(val file: File, val mimeType: String, val extension: String) {
    /** Known for good: the file itself is gone once it's in the library. */
    val bytes: Long = file.length()
}

/**
 * Re-encodes photos to JPEG, keeping EXIF with maker notes, the place, the rotation, the HDR gain
 * map (Android 14 and up) and, if asked, the motion of a motion photo.
 *
 * JPEG rather than HEIC or WebP: every gallery, messenger and computer opens it, and Android can
 * keep all of a photo's metadata in it.
 */
@Singleton
class PhotoCompressor @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val dispatchers: AppDispatchers,
) {
    /** The still alone in memory, for a true preview and size. */
    suspend fun encodeSample(photo: CompressiblePhoto, settings: PhotoSettings): ByteArray =
        withContext(dispatchers.default) { encodeStill(photo.item.uri, photo.format, settings).first }

    /** Writes the lighter copy to [file]. */
    suspend fun compress(photo: CompressiblePhoto, settings: PhotoSettings, file: File): CompressedFile = withContext(dispatchers.io) {
        if (settings.removesMotionOnly) return@withContext removeMotion(photo, file)
        val (still, source) = encodeStill(photo.item.uri, photo.format, settings)
        ensureActive()
        if (photo.isMotion && settings.keepsMotion) {
            writeWithMotion(photo, still, source, file)
        } else {
            file.writeBytes(still)
        }
        if (photo.format != PhotoFormat.Jpeg || source?.exif == null) copyExif(photo, file) else runCatching { keepDate(ExifInterface(file), photo.item.takenAt) }
        // Never hand over a file that can't be opened: the original goes to the trash next.
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        if (bounds.outWidth <= 0) throw CompressException(CompressError.Unsupported)
        CompressedFile(file, "image/jpeg", "jpg")
    }

    /** Re-encodes a plain file, e.g. one from the vault or a share. */
    suspend fun compress(source: File, mimeType: String, settings: PhotoSettings, output: File): CompressedFile = withContext(dispatchers.io) {
        val format = PhotoFormat.of(mimeType)
        output.writeBytes(encodeStill(Uri.fromFile(source), format, settings).first)
        if (format != PhotoFormat.Jpeg) runCatching { copyExif(ExifInterface(source), ExifInterface(output), null) }
        CompressedFile(output, "image/jpeg", "jpg")
    }

    private fun encodeStill(uri: Uri, format: PhotoFormat, settings: PhotoSettings): Pair<ByteArray, JpegSegments.Metadata?> {
        val bitmap = decode(uri, settings.maxLongSide) ?: throw CompressException(CompressError.PhotoUnavailable)
        try {
            val output = ByteArrayOutputStream(bitmap.width * bitmap.height / 6)
            // PNGs with see-through parts would turn black: put them on white.
            val opaque = if (bitmap.hasAlpha()) bitmap.onWhite() else bitmap
            if (!opaque.compress(Bitmap.CompressFormat.JPEG, settings.quality, output)) throw CompressException(CompressError.Unsupported)
            val source = if (format == PhotoFormat.Jpeg) open(uri)?.use(JpegSegments::read) else null
            val xmp = source?.xmp?.takeIf { !MotionXmp.hasGainMap(it) }?.let(MotionXmp::withoutMotion)
            return JpegSegments.write(output.toByteArray(), source?.exif, xmp) to source
        } finally {
            bitmap.recycle()
        }
    }

    /** Without its rotation applied: the copied EXIF still says which way is up. */
    private fun decode(uri: Uri, maxLongSide: Int?): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        open(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        val side = max(bounds.outWidth, bounds.outHeight)
        if (side <= 0) return null
        val target = if (maxLongSide != null && maxLongSide < side) maxLongSide else side
        val options = BitmapFactory.Options().apply {
            inSampleSize = Integer.highestOneBit((side / target).coerceAtLeast(1))
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val decoded = open(uri)?.use { BitmapFactory.decodeStream(it, null, options) } ?: return null
        val decodedSide = max(decoded.width, decoded.height)
        if (decodedSide <= target) return decoded
        val scale = target.toFloat() / decodedSide
        val scaled = Bitmap.createScaledBitmap(decoded, (decoded.width * scale).roundToInt(), (decoded.height * scale).roundToInt(), true)
        if (scaled !== decoded) decoded.recycle()
        return scaled
    }

    private fun Bitmap.onWhite(): Bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also {
        it.eraseColor(android.graphics.Color.WHITE)
        android.graphics.Canvas(it).drawBitmap(this, 0f, 0f, null)
        it.setHasAlpha(false)
    }

    // Motion photos

    /** Copies the still as is and leaves the motion behind. */
    private fun removeMotion(photo: CompressiblePhoto, file: File): CompressedFile {
        val input = open(photo.item.uri) ?: throw CompressException(CompressError.MotionRemoval)
        input.use { source -> file.outputStream().use { source.copyExactly(it, photo.stillBytes) } }
        if (file.length() != photo.stillBytes) throw CompressException(CompressError.MotionRemoval)
        if (photo.format == PhotoFormat.Jpeg) {
            val xmp = file.inputStream().buffered().use(JpegSegments::read)?.xmp
            // The flag flips in place: nothing else in the file moves.
            if (xmp != null) replaceInPlace(file, xmp, MotionXmp.withoutMotion(xmp))
        }
        return CompressedFile(file, photo.item.mimeType, photo.item.name.substringAfterLast('.', "jpg"))
    }

    private fun replaceInPlace(file: File, old: String, new: String) {
        val before = old.encodeToByteArray()
        val after = new.encodeToByteArray()
        if (before.size != after.size) return
        val head = file.inputStream().use { input -> ByteArray(minOf(file.length(), 512 * 1024L).toInt()).also { input.read(it) } }
        val at = (0..head.size - before.size).firstOrNull { start -> before.indices.all { head[start + it] == before[it] } } ?: return
        java.io.RandomAccessFile(file, "rw").use {
            it.seek(at.toLong())
            it.write(after)
        }
    }

    private fun writeWithMotion(photo: CompressiblePhoto, still: ByteArray, source: JpegSegments.Metadata?, file: File) {
        val original = source?.xmp ?: throw CompressException(CompressError.Motion)
        val own = JpegSegments.read(still.inputStream())?.xmp
        val xmp = if (own != null && MotionXmp.hasGainMap(own)) {
            MotionXmp.addingMotion(own, photo.motionBytes, MotionXmp.timestamp(original)) ?: throw CompressException(CompressError.Motion)
        } else if (MotionXmp.hasGainMap(original)) {
            // The gain map is gone with this encoder: describe a plain picture and its video.
            PLAIN_MOTION.format(Locale.ROOT, MotionXmp.timestamp(original) ?: 0, photo.motionBytes)
        } else {
            original
        }
        file.outputStream().use { output ->
            output.write(JpegSegments.write(still, null, xmp))
            open(photo.item.uri)?.use { input ->
                input.skipExactly(photo.stillBytes)
                input.copyTo(output)
            } ?: throw CompressException(CompressError.Motion)
        }
    }

    // EXIF of other formats

    private fun copyExif(photo: CompressiblePhoto, file: File) {
        runCatching {
            val target = ExifInterface(file)
            open(photo.item.uri)?.use { copyExif(ExifInterface(it), target, photo.item.takenAt) }
        }
    }

    private fun copyExif(source: ExifInterface, target: ExifInterface, takenAt: Long?) {
        for (tag in EXIF_TAGS) source.getAttribute(tag)?.let { target.setAttribute(tag, it) }
        if (!keepDate(target, takenAt)) target.saveAttributes()
    }

    /**
     * The date keeps the photo in its place in the gallery, even when the file never had one: the
     * gallery then went by the file's own time, and a copy's is today. True if it was written.
     */
    private fun keepDate(target: ExifInterface, takenAt: Long?): Boolean {
        if (takenAt == null || target.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL) != null) return false
        target.setAttribute(ExifInterface.TAG_DATETIME_ORIGINAL, SimpleDateFormat("yyyy:MM:dd HH:mm:ss", Locale.US).format(Date(takenAt)))
        target.setAttribute(ExifInterface.TAG_OFFSET_TIME_ORIGINAL, SimpleDateFormat("XXX", Locale.US).format(Date(takenAt)))
        target.saveAttributes()
        return true
    }

    /** With the place in it, when the permission allows. */
    private fun open(uri: Uri): InputStream? = runCatching {
        val original = if (uri.scheme == ContentResolver.SCHEME_CONTENT) runCatching { MediaStore.setRequireOriginal(uri) }.getOrDefault(uri) else uri
        try {
            context.contentResolver.openInputStream(original)
        } catch (_: Exception) {
            context.contentResolver.openInputStream(uri)
        }?.buffered()
    }.getOrNull()

    private fun InputStream.copyExactly(output: java.io.OutputStream, count: Long) {
        val buffer = ByteArray(64 * 1024)
        var left = count
        while (left > 0) {
            val read = read(buffer, 0, minOf(left, buffer.size.toLong()).toInt())
            if (read < 0) return
            output.write(buffer, 0, read)
            left -= read
        }
    }

    private fun InputStream.skipExactly(count: Long) {
        var left = count
        while (left > 0) {
            val skipped = skip(left)
            if (skipped <= 0) { if (read() < 0) return else left-- } else left -= skipped
        }
    }

    private companion object {
        const val PLAIN_MOTION = """<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about="" xmlns:GCamera="http://ns.google.com/photos/1.0/camera/" xmlns:Container="http://ns.google.com/photos/1.0/container/" xmlns:Item="http://ns.google.com/photos/1.0/container/item/" GCamera:MotionPhoto="1" GCamera:MotionPhotoVersion="1" GCamera:MotionPhotoPresentationTimestampUs="%d"><Container:Directory><rdf:Seq><rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="image/jpeg" Item:Semantic="Primary" Item:Length="0" Item:Padding="0"/></rdf:li><rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="video/mp4" Item:Semantic="MotionPhoto" Item:Length="%d" Item:Padding="0"/></rdf:li></rdf:Seq></Container:Directory></rdf:Description></rdf:RDF></x:xmpmeta>"""

        /** What's worth carrying over from HEIC, PNG and the like. */
        val EXIF_TAGS = listOf(
            ExifInterface.TAG_ORIENTATION, ExifInterface.TAG_DATETIME, ExifInterface.TAG_DATETIME_ORIGINAL, ExifInterface.TAG_DATETIME_DIGITIZED,
            ExifInterface.TAG_OFFSET_TIME, ExifInterface.TAG_OFFSET_TIME_ORIGINAL, ExifInterface.TAG_OFFSET_TIME_DIGITIZED,
            ExifInterface.TAG_SUBSEC_TIME, ExifInterface.TAG_SUBSEC_TIME_ORIGINAL, ExifInterface.TAG_SUBSEC_TIME_DIGITIZED,
            ExifInterface.TAG_MAKE, ExifInterface.TAG_MODEL, ExifInterface.TAG_SOFTWARE, ExifInterface.TAG_ARTIST, ExifInterface.TAG_COPYRIGHT,
            ExifInterface.TAG_IMAGE_DESCRIPTION, ExifInterface.TAG_USER_COMMENT, ExifInterface.TAG_EXPOSURE_TIME, ExifInterface.TAG_F_NUMBER,
            ExifInterface.TAG_PHOTOGRAPHIC_SENSITIVITY, ExifInterface.TAG_SHUTTER_SPEED_VALUE, ExifInterface.TAG_APERTURE_VALUE,
            ExifInterface.TAG_BRIGHTNESS_VALUE, ExifInterface.TAG_EXPOSURE_BIAS_VALUE, ExifInterface.TAG_METERING_MODE, ExifInterface.TAG_FLASH,
            ExifInterface.TAG_FOCAL_LENGTH, ExifInterface.TAG_FOCAL_LENGTH_IN_35MM_FILM, ExifInterface.TAG_WHITE_BALANCE,
            ExifInterface.TAG_LENS_MAKE, ExifInterface.TAG_LENS_MODEL, ExifInterface.TAG_SCENE_CAPTURE_TYPE,
            ExifInterface.TAG_GPS_LATITUDE, ExifInterface.TAG_GPS_LATITUDE_REF, ExifInterface.TAG_GPS_LONGITUDE, ExifInterface.TAG_GPS_LONGITUDE_REF,
            ExifInterface.TAG_GPS_ALTITUDE, ExifInterface.TAG_GPS_ALTITUDE_REF, ExifInterface.TAG_GPS_TIMESTAMP, ExifInterface.TAG_GPS_DATESTAMP,
            ExifInterface.TAG_GPS_IMG_DIRECTION, ExifInterface.TAG_GPS_IMG_DIRECTION_REF,
        )
    }
}
