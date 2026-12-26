package com.cleanme.core.data.swipe

import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.MediaKind
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow

/**
 * Hands items marked on one screen over to the compression, and its outcome back. The run may end
 * long after the screen that started it.
 */
@Singleton
class CompressHandoff @Inject constructor() {
    data class Outcome(
        /** Replaced or skipped: nothing left to do with them. */
        val handled: Set<Long>,
        /** Originals that left the library. */
        val gone: Set<Long>,
    )

    private var pending: Pair<MediaKind, List<MediaItem>>? = null
    private val results = MutableSharedFlow<Outcome>(extraBufferCapacity = 8)
    val outcomes: SharedFlow<Outcome> = results.asSharedFlow()

    fun offer(kind: MediaKind, items: List<MediaItem>) {
        pending = kind to items
    }

    /** What another screen picked for compressing, handed over once. */
    fun take(kind: MediaKind): List<MediaItem>? = pending?.takeIf { it.first == kind }?.second?.also { pending = null }

    fun report(outcome: Outcome) {
        results.tryEmit(outcome)
    }
}
