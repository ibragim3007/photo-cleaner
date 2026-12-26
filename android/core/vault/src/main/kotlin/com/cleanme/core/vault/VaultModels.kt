package com.cleanme.core.vault

import com.cleanme.core.model.MediaKind
import kotlinx.serialization.Serializable

/**
 * One photo or video kept in the vault. Everything here is stored encrypted next to its file:
 * nothing about it, not even the capture date, is readable without the vault key.
 */
@Serializable
data class VaultItem(
    val id: String,
    val kind: MediaKind,
    /** Name the file had in the library. */
    val name: String,
    /** Folder it came from, to put it back there. */
    val folder: String? = null,
    val mimeType: String,
    val bytes: Long,
    val width: Int,
    val height: Int,
    val takenAt: Long? = null,
    val addedAt: Long,
    val durationMs: Long = 0,
    val isFavorite: Boolean = false,
    /** A video follows the picture in the same file. */
    val isMotion: Boolean = false,
    val albums: Set<String> = emptySet(),
) {
    val isVideo: Boolean get() = kind == MediaKind.Video

    /** Grid order: capture date, or the day it was added when that's unknown. */
    val sortDate: Long get() = takenAt ?: addedAt
    val aspectRatio: Float get() = if (width > 0 && height > 0) width.toFloat() / height else 1f
}

/** A user album inside the vault. */
@Serializable
data class VaultAlbum(val id: String, val title: String)

/** A plain file ready to go into the vault, with what's known about it. */
data class VaultDraft(
    val kind: MediaKind,
    val name: String,
    val mimeType: String,
    val folder: String? = null,
    val width: Int = 0,
    val height: Int = 0,
    val takenAt: Long? = null,
    val durationMs: Long = 0,
    val isFavorite: Boolean = false,
    val isMotion: Boolean = false,
    val bytes: Long = 0,
)
