package com.cleanme.core.data.swipe

import android.content.Context
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppJson
import com.cleanme.core.common.AppLifecycle
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.DelayedWriter
import com.cleanme.core.common.JsonFile
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.model.MediaKind
import com.cleanme.core.model.SwipeAction
import com.cleanme.core.model.SwipeDirection
import com.cleanme.core.model.SwipeGestureMap
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.SetSerializer
import kotlinx.serialization.builtins.serializer

/** Photos or videos the user decided to keep. They don't come back in later swipe sessions. */
class KeptMedia internal constructor(file: File, scope: CoroutineScope, dispatchers: AppDispatchers, lifecycle: AppLifecycle) {
    private val json = JsonFile(file, SetSerializer(Long.serializer()))
    private val state = MutableStateFlow(json.read().orEmpty())
    val ids: StateFlow<Set<Long>> = state.asStateFlow()
    private val writer = DelayedWriter(scope, dispatchers) { json.write(state.value) }

    init {
        lifecycle.onBackground(writer::flush)
    }

    fun insert(id: Long) = change(state.value + id)
    fun remove(id: Long) = change(state.value - id)
    fun removeAll() = change(emptySet())

    private fun change(next: Set<Long>) {
        if (next == state.value) return
        state.value = next
        writer.schedule()
    }
}

/** One swipe undo can still take back. */
@Serializable
data class SwipeStep(
    val id: Long,
    val direction: SwipeDirection,
    /** The swipe changed something undo has to revert. */
    val didChange: Boolean,
    /** Up: the album it went into. */
    val album: String? = null,
)

/** Where a swipe deck stopped: what waits to be deleted or compressed, and the undo steps. */
@Serializable
data class SwipeProgress(
    val delete: List<Long> = emptyList(),
    val compress: List<Long> = emptyList(),
    /** Oldest first, as the deck dealt them. */
    val history: List<SwipeStep> = emptyList(),
) {
    val isEmpty: Boolean get() = delete.isEmpty() && compress.isEmpty() && history.isEmpty()
    val queued: Set<Long> get() = delete.toSet() + compress
}

/** Keeps [SwipeProgress], so the deck picks up exactly where it was after a restart. */
class SwipeProgressStore internal constructor(file: File, scope: CoroutineScope, dispatchers: AppDispatchers, lifecycle: AppLifecycle) {
    private val json = JsonFile(file, SwipeProgress.serializer())
    private val state = MutableStateFlow(json.read() ?: SwipeProgress())
    val progress: StateFlow<SwipeProgress> = state.asStateFlow()
    private val writer = DelayedWriter(scope, dispatchers) { if (state.value.isEmpty) json.delete() else json.write(state.value) }

    init {
        lifecycle.onBackground(writer::flush)
    }

    fun update(next: SwipeProgress) {
        val bounded = next.copy(history = next.history.takeLast(HISTORY_LIMIT))
        if (bounded == state.value) return
        state.value = bounded
        writer.schedule()
    }

    fun clear() = update(SwipeProgress())

    companion object {
        /** Undo reaches back this far after a restart; older steps are simply settled. */
        const val HISTORY_LIMIT = 200
    }
}

/** Both decks' memory: the photo one and the video one. */
@Singleton
class SwipeStores @Inject constructor(
    @ApplicationContext context: Context,
    @ApplicationScope scope: CoroutineScope,
    dispatchers: AppDispatchers,
    lifecycle: AppLifecycle,
) {
    private val folder = context.filesDir
    val keptPhotos = KeptMedia(folder.resolve("kept-photos.json"), scope, dispatchers, lifecycle)
    val keptVideos = KeptMedia(folder.resolve("kept-videos.json"), scope, dispatchers, lifecycle)
    val photoProgress = SwipeProgressStore(folder.resolve("swipe-progress-photos.json"), scope, dispatchers, lifecycle)
    val videoProgress = SwipeProgressStore(folder.resolve("swipe-progress-videos.json"), scope, dispatchers, lifecycle)

    fun kept(kind: MediaKind) = if (kind == MediaKind.Photo) keptPhotos else keptVideos
    fun progress(kind: MediaKind) = if (kind == MediaKind.Photo) photoProgress else videoProgress

    /** Kept photos and the ones waiting to be deleted or compressed. */
    val handledPhotos: Set<Long> get() = keptPhotos.ids.value + photoProgress.progress.value.queued
    val handledVideos: Set<Long> get() = keptVideos.ids.value + videoProgress.progress.value.queued

    fun clear() {
        keptPhotos.removeAll()
        keptVideos.removeAll()
        photoProgress.clear()
        videoProgress.clear()
    }
}

/** The user's swipe layout, set in Settings → Swipes. Shared by the photo and video decks. */
@Singleton
class SwipeGestures @Inject constructor(private val store: KeyValueStore) {
    private val state = MutableStateFlow(
        store.string(KEY)?.let { runCatching { AppJson.decodeFromString(SwipeGestureMap.serializer(), it) }.getOrNull() }
            ?.takeIf { it.isValid } ?: SwipeGestureMap.Standard,
    )
    val map: StateFlow<SwipeGestureMap> = state.asStateFlow()

    fun assign(action: SwipeAction, direction: SwipeDirection) = save(state.value.assigning(action, direction))
    fun reset() = save(SwipeGestureMap.Standard)

    private fun save(map: SwipeGestureMap) {
        state.value = map
        store.put(KEY, if (map.isStandard) null else AppJson.encodeToString(SwipeGestureMap.serializer(), map))
    }

    private companion object {
        const val KEY = "swipeGestures"
    }
}
