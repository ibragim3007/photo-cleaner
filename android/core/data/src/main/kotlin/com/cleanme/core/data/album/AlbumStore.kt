package com.cleanme.core.data.album

import android.content.Context
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppLifecycle
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.DelayedWriter
import com.cleanme.core.common.JsonFile
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import dagger.hilt.android.qualifiers.ApplicationContext
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer

@Serializable
data class Album(
    val id: String,
    val title: String,
    /** The newest addition first. */
    val items: List<Long> = emptyList(),
    val lastUsed: Long = 0,
    /** “Best Moments”: the app's own album, with a gold star. */
    val isMoments: Boolean = false,
)

/** Where a photo goes from the album sheet: an album that exists, or one to create for it. */
sealed interface AlbumChoice {
    data class Existing(val id: String) : AlbumChoice
    data class New(val title: String, val isMoments: Boolean = false) : AlbumChoice
}

enum class AlbumEvent { Added, AlreadyThere, Created }

/**
 * The user's albums, the most recently used first.
 *
 * On Android an album of the gallery is a folder: adding a photo to one means moving the file, with
 * a system prompt for every photo. That would stop a run of swipes at each card, so albums live in
 * the app as lists of photos. The photos stay where they are and take no extra space.
 */
@Singleton
class AlbumStore @Inject constructor(
    @ApplicationContext context: Context,
    private val strings: Strings,
    private val time: AppTime,
    private val activity: ActivityLog,
    @ApplicationScope scope: CoroutineScope,
    dispatchers: AppDispatchers,
    lifecycle: AppLifecycle,
) {
    @Serializable
    private data class Stored(val albums: List<Album>)

    private val file = JsonFile(context.filesDir.resolve("albums.json"), Stored.serializer())
    private val state = MutableStateFlow(file.read()?.albums.orEmpty())
    val albums: StateFlow<List<Album>> = state.asStateFlow()
    private val writer = DelayedWriter(scope, dispatchers) { file.write(Stored(state.value)) }

    init {
        lifecycle.onBackground(writer::flush)
    }

    val momentsTitle: String get() = strings.get(R.string.best_moments)

    fun album(id: String): Album? = state.value.firstOrNull { it.id == id }
    fun containing(item: Long): Set<String> = state.value.filter { item in it.items }.mapTo(HashSet()) { it.id }

    /** Puts the item into the chosen album, creating it first if it's new. It moves to the front. */
    fun file(item: Long, choice: AlbumChoice): Pair<Album, AlbumEvent> {
        val now = time.millis()
        val (album, event) = when (choice) {
            is AlbumChoice.New ->
                Album(UUID.randomUUID().toString(), choice.title, listOf(item), now, choice.isMoments) to AlbumEvent.Created
            is AlbumChoice.Existing -> {
                val old = album(choice.id) ?: return file(item, AlbumChoice.New(momentsTitle, isMoments = true))
                if (item in old.items) old.copy(lastUsed = now) to AlbumEvent.AlreadyThere
                else old.copy(items = listOf(item) + old.items, lastUsed = now) to AlbumEvent.Added
            }
        }
        change(listOf(album) + state.value.filter { it.id != album.id })
        if (event != AlbumEvent.AlreadyThere) activity.filed()
        return album to event
    }

    fun remove(item: Long, albumId: String) =
        change(state.value.map { if (it.id == albumId) it.copy(items = it.items - item) else it })

    /** A swipe into an album taken back. */
    fun unfile(item: Long, albumId: String) {
        remove(item, albumId)
        activity.filed(-1)
    }

    /** Deletes the album itself; its photos stay in the library. */
    fun delete(albumId: String) = change(state.value.filter { it.id != albumId })

    /** A compressed copy joins its original in every album; deleting either leaves the other there. */
    fun addCopy(original: Long, copy: Long) =
        change(state.value.map { album -> album.copy(items = album.items.flatMap { if (it == original) listOf(copy, it) else listOf(it) }) })

    fun forget(items: Collection<Long>) {
        val gone = items.toSet()
        if (state.value.any { album -> album.items.any { it in gone } }) {
            change(state.value.map { it.copy(items = it.items.filter { id -> id !in gone }) })
        }
    }

    fun clear() = change(emptyList())

    private fun change(next: List<Album>) {
        if (next == state.value) return
        state.value = next
        writer.schedule()
    }
}
