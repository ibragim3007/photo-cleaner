package com.cleanme.core.media

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.os.CancellationSignal
import android.util.Size
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.model.MediaItem
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.coroutines.resume
import kotlin.math.max

/** Bitmaps to look at pixel by pixel: analysis, compression, sharing. Screens show images with `MediaImage`. */
@Singleton
class MediaPixels @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val dispatchers: AppDispatchers,
) {
    /**
     * A small software bitmap of a photo or a video's frame, [side] pixels on the long side at most.
     * Comes from the system's thumbnail cache, so a scan of the whole library stays affordable.
     */
    suspend fun thumbnail(item: MediaItem, side: Int): Bitmap? = withContext(dispatchers.io) {
        suspendCancellableCoroutine { continuation ->
            val signal = CancellationSignal()
            continuation.invokeOnCancellation { signal.cancel() }
            val bitmap = runCatching { context.contentResolver.loadThumbnail(item.uri, Size(side, side), signal) }.getOrNull()
            continuation.resume(bitmap?.software())
        }
    }

    /** The photo decoded from its file, turned upright, [maxSide] pixels on the long side at most. */
    suspend fun decode(item: MediaItem, maxSide: Int = Int.MAX_VALUE): Bitmap? = withContext(dispatchers.io) {
        runCatching {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, item.uri)) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val side = max(info.size.width, info.size.height)
                if (side > maxSide) {
                    val scale = maxSide.toFloat() / side
                    decoder.setTargetSize(
                        (info.size.width * scale).toInt().coerceAtLeast(1),
                        (info.size.height * scale).toInt().coerceAtLeast(1),
                    )
                }
            }
        }.getOrNull()
    }

    private fun Bitmap.software(): Bitmap? =
        if (config == Bitmap.Config.ARGB_8888) this else copy(Bitmap.Config.ARGB_8888, false)
}
