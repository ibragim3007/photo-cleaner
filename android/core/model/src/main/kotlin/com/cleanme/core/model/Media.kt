package com.cleanme.core.model

import kotlinx.serialization.Serializable

enum class MediaKind { Photo, Video }

/**
 * One photo or video of the library, as MediaStore describes it.
 *
 * [id] is the MediaStore row; it's stable for as long as the file stays in the library, and is what
 * every store of the app remembers.
 */
@Serializable
data class MediaItem(
    val id: Long,
    val kind: MediaKind,
    val name: String,
    /** Folder on the device, e.g. `DCIM/Camera/`. */
    val folder: String,
    val mimeType: String,
    val bytes: Long,
    val width: Int,
    val height: Int,
    /** When it was taken (or, without that, added), milliseconds since the epoch. */
    val takenAt: Long,
    /** Last edit, milliseconds. A changed value invalidates everything measured before. */
    val modifiedAt: Long,
    val durationMs: Long = 0,
    val isFavorite: Boolean = false,
    /** Degrees the picture is turned by when shown. */
    val orientation: Int = 0,
) {
    val isVideo: Boolean get() = kind == MediaKind.Video

    /** Sides as seen on screen, rotation applied. */
    val displayWidth: Int get() = if (orientation % 180 == 0) width else height
    val displayHeight: Int get() = if (orientation % 180 == 0) height else width
    val aspectRatio: Float
        get() = if (width > 0 && height > 0) displayWidth.toFloat() / displayHeight else 1f
    val megapixels: Double get() = width.toDouble() * height / 1_000_000

    val isScreenshot: Boolean
        get() = kind == MediaKind.Photo &&
            (folder.contains("screenshot", ignoreCase = true) || name.startsWith("Screenshot", ignoreCase = true))
}

/** What the app may see of the library. */
enum class PhotoAccess {
    NotDetermined, Denied, Limited, Full;

    /** Full or limited access: enough to work with the library. */
    val isGranted: Boolean get() = this == Limited || this == Full
}
