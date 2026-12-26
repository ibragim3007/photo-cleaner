package com.cleanme.core.model

/** A photo for tests: only what the test is about needs to be said. */
fun photo(
    id: Long,
    takenAt: Long = id * 3_600_000,
    bytes: Long = 1_000_000,
    folder: String = "DCIM/Camera/",
    width: Int = 4000,
    height: Int = 3000,
    isFavorite: Boolean = false,
) = MediaItem(id, MediaKind.Photo, "IMG_$id.jpg", folder, "image/jpeg", bytes, width, height, takenAt, takenAt, isFavorite = isFavorite)

fun screenshot(id: Long, takenAt: Long = id * 3_600_000) = photo(id, takenAt, folder = "Pictures/Screenshots/", width = 1080, height = 2400)

fun video(id: Long, bytes: Long, takenAt: Long = id * 3_600_000) =
    MediaItem(id, MediaKind.Video, "VID_$id.mp4", "DCIM/Camera/", "video/mp4", bytes, 1920, 1080, takenAt, takenAt, durationMs = 10_000)
