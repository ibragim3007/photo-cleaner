package com.cleanme.core.media

import android.content.Context
import android.provider.MediaStore
import com.cleanme.core.model.MediaItem
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton

/** Moves media to the system trash, where it stays for 30 days. */
interface MediaTrash {
    /** One system confirmation for the whole batch. Returns what really went; empty if declined. */
    suspend fun trash(items: List<MediaItem>): List<MediaItem>
}

@Singleton
class MediaStoreTrash @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val prompts: SystemPrompts,
    private val library: MediaLibrary,
) : MediaTrash {
    override suspend fun trash(items: List<MediaItem>): List<MediaItem> {
        val gone = mutableListOf<MediaItem>()
        // The system refuses a request with too many files.
        for (batch in items.distinctBy { it.id }.chunked(BATCH)) {
            val request = MediaStore.createTrashRequest(context.contentResolver, batch.map { it.uri }, true)
            if (!prompts.confirm(request.intentSender)) break
            gone += batch
        }
        if (gone.isNotEmpty()) library.invalidate()
        return gone
    }

    private companion object {
        const val BATCH = 1000
    }
}
