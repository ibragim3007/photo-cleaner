package com.cleanme.feature.swipe

import com.cleanme.core.data.swipe.SwipeProgress
import com.cleanme.core.data.swipe.SwipeStep
import com.cleanme.core.model.AppLimits
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.SwipeDirection

/**
 * One pass over a pile: its cards, what the swipes marked, and the steps undo can take back.
 * Immutable, so the rules are tested without a screen.
 */
data class SwipeSession(
    /** Every card of the pass; the first [index] are already swiped. */
    val items: List<MediaItem> = emptyList(),
    val index: Int = 0,
    val deleteQueue: List<MediaItem> = emptyList(),
    val compressQueue: List<MediaItem> = emptyList(),
    val history: List<SwipeStep> = emptyList(),
) {
    val hasMore: Boolean get() = index < items.size
    val canUndo: Boolean get() = history.isNotEmpty()
    val hasQueue: Boolean get() = deleteQueue.isNotEmpty() || compressQueue.isNotEmpty()
    val deleteBytes: Long get() = deleteQueue.sumOf { it.bytes }
    val progress: SwipeProgress get() = SwipeProgress(deleteQueue.map { it.id }, compressQueue.map { it.id }, history)

    fun visible(limit: Int): List<MediaItem> = items.subList(index, minOf(items.size, index + limit))

    /** [album]: where an upward swipe filed it; `null` when it was there before. */
    fun swiped(item: MediaItem, intent: SwipeDirection, album: String? = null): SwipeSession {
        val didChange = when (intent) {
            SwipeDirection.Left -> deleteQueue.none { it.id == item.id }
            SwipeDirection.Down -> compressQueue.none { it.id == item.id }
            SwipeDirection.Up -> album != null
            SwipeDirection.Right -> false
        }
        return copy(
            index = minOf(index + 1, items.size),
            deleteQueue = if (intent == SwipeDirection.Left && didChange) deleteQueue + item else deleteQueue,
            compressQueue = if (intent == SwipeDirection.Down && didChange) compressQueue + item else compressQueue,
            history = history + SwipeStep(item.id, intent, didChange, album),
        )
    }

    /** The session before the last swipe, and that swipe. */
    fun undone(): Pair<SwipeSession, SwipeStep>? {
        val step = history.lastOrNull() ?: return null
        return copy(
            index = maxOf(0, index - 1),
            deleteQueue = if (step.direction == SwipeDirection.Left && step.didChange) deleteQueue.filter { it.id != step.id } else deleteQueue,
            compressQueue = if (step.direction == SwipeDirection.Down && step.didChange) compressQueue.filter { it.id != step.id } else compressQueue,
            history = history.dropLast(1),
        ) to step
    }

    /** Items that left the library. Swiped ones are taken from under the pile, so it doesn't move. */
    fun without(ids: Set<Long>): SwipeSession = copy(
        items = items.filter { it.id !in ids },
        index = index - items.take(index).count { it.id in ids },
        deleteQueue = deleteQueue.filter { it.id !in ids },
        compressQueue = compressQueue.filter { it.id !in ids },
        history = history.filter { it.id !in ids },
    )

    companion object {
        /**
         * Picks up a saved pass: queues and undo steps come back, items that left the library
         * meanwhile don't. Swiped cards go just under the top one, so undo brings them back.
         */
        fun restore(saved: SwipeProgress, find: (Long) -> MediaItem?, keepsHistory: Boolean, fresh: (handled: Set<Long>) -> List<MediaItem>): SwipeSession {
            val steps = if (keepsHistory) saved.history.filter { find(it.id) != null } else emptyList()
            val swiped = steps.mapNotNull { find(it.id) }.distinctBy { it.id }
            val delete = saved.delete.mapNotNull(find)
            val compress = saved.compress.mapNotNull(find)
            val handled = (swiped + delete + compress).mapTo(HashSet()) { it.id }
            return SwipeSession(swiped + fresh(handled), swiped.size, delete, compress, steps)
        }
    }
}

/** The onboarding's try-out: the deck stops after [limit] cards. */
data class SwipeTour(val limit: Int = AppLimits.TOUR_CARDS, val used: Int = 0) {
    val remaining: Int get() = maxOf(0, limit - used)
    val isOver: Boolean get() = used >= limit
}
