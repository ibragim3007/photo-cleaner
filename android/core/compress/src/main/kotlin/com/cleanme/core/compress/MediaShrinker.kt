package com.cleanme.core.compress

import com.cleanme.core.resources.R
import android.net.Uri
import androidx.annotation.StringRes
import com.cleanme.core.common.AppDispatchers
import kotlinx.coroutines.withContext
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton

/** Makes plain photo and video files smaller. Used by the vault and the share screen. */
@Singleton
class MediaShrinker @Inject constructor(
    private val photos: PhotoCompressor,
    private val videos: VideoCompressor,
    private val dispatchers: AppDispatchers,
) {
    enum class Level(@param:StringRes val title: Int, @param:StringRes val detail: Int) {
        Gentle(R.string.gentle, R.string.no_visible_difference),
        Strong(R.string.stronger, R.string.even_lighter_still_fine_on_a);

        internal val photo: PhotoSettings get() = if (this == Gentle) PhotoSettings(80) else PhotoSettings(66, 3024)
        internal val video: VideoMode get() = if (this == Gentle) VideoMode.Lossless else VideoMode.Reduced(0.6)

        /** Rough share of the original size, for the estimate before compressing. */
        fun ratio(isVideo: Boolean, mimeType: String): Double {
            if (isVideo) return if (this == Gentle) 0.6 else 0.35
            val still = PhotoSettings.stillRatio(PhotoFormat.of(mimeType), photo.quality)
            return (still * if (this == Gentle) 1.0 else 0.65).coerceAtMost(1.0)
        }
    }

    /** Writes the smaller copy to [folder]; `null` when it wouldn't be meaningfully smaller. */
    suspend fun shrink(file: File, mimeType: String, level: Level, folder: File, takenAt: Long, onProgress: (Float) -> Unit = {}): CompressedFile? {
        val isVideo = mimeType.startsWith("video/")
        val output = folder.resolve(file.nameWithoutExtension + "_small." + if (isVideo) "mp4" else "jpg")
        val result = if (isVideo) {
            val uri = Uri.fromFile(file)
            val probe = videos.probe(uri, file.length()) ?: return null
            val plan = VideoPlan.make(probe, file.length(), level.video) ?: return null
            videos.compress(uri, plan, probe, takenAt, output, onProgress)
        } else {
            photos.compress(file, mimeType, level.photo, output).also { onProgress(1f) }
        }
        if (PhotoSettings.isWorthReplacing(file.length(), result.bytes)) return result
        withContext(dispatchers.io) { result.file.delete() }
        return null
    }
}
