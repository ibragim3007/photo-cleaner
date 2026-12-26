package com.cleanme.core.data.cleanup

import com.cleanme.core.analytics.AppEvents
import com.cleanme.core.data.album.AlbumStore
import com.cleanme.core.data.settings.OnboardingStore
import com.cleanme.core.media.MediaTrash
import com.cleanme.core.model.MediaItem
import javax.inject.Inject
import javax.inject.Singleton

/** The one way the app deletes media. */
@Singleton
class Cleaner @Inject constructor(
    private val trash: MediaTrash,
    private val progress: CleanupProgress,
    private val ledger: TrashLedger,
    private val onboarding: OnboardingStore,
    private val events: AppEvents,
    private val albums: AlbumStore,
) {
    /**
     * Moves [items] to the trash with one system confirmation. Returns what really went: empty when
     * the user declined.
     *
     * [countsAsCleanup] is false for deletions that aren't cleaning (into the vault) or that credit
     * their own saving (compressed originals).
     */
    suspend fun delete(items: List<MediaItem>, countsAsCleanup: Boolean = true): List<MediaItem> {
        if (items.isEmpty()) return emptyList()
        val gone = trash.trash(items)
        if (gone.isEmpty()) return gone
        val bytes = gone.sumOf { it.bytes }
        ledger.record(bytes)
        albums.forget(gone.map { it.id })
        if (countsAsCleanup) {
            progress.record(bytes, gone.size, CleanupProgress.Source.Deletion)
            events.cleanupDone(gone.size, isTour = !onboarding.isCompleted)
        }
        return gone
    }
}
