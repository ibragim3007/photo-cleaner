package com.cleanme.core.jobs

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Lets one heavy job at a time work the phone: compressing, scanning the library.
 *
 * Two at once heat the phone, drain the battery and can get the app killed for memory. So:
 * - a job the person started runs strictly after the ones started before it;
 * - a quiet refresh (a rescan behind results already on screen) waits for every job, and one
 *   already running steps aside when a job arrives: it starts over once the job is done.
 *
 * Swipe decks and other screens never wait here. Main thread only.
 */
@Singleton
class HeavyWork @Inject constructor() {
    enum class Kind { Job, Refresh }

    private class Slot(val owner: Any, val kind: Kind, val title: String) {
        val turn = CompletableDeferred<Unit>()
        var work: Job? = null
        var isPreempted = false
    }

    private class SteppedAside : CancellationException("A job needs the phone")

    private var running: Slot? = null
    private val queue = mutableListOf<Slot>()
    private val changes = MutableStateFlow(0)

    /** Goes up whenever the line moves. */
    val revision: StateFlow<Int> = changes.asStateFlow()

    /** While [owner] waits its turn: what it waits for, in the genitive (“video compression”). */
    fun waitingBehind(owner: Any): String? = if (queue.any { it.owner === owner }) running?.title else null

    /**
     * Runs [work] once nothing else heavy is running. A refresh pushed aside by a job runs [work]
     * again from the start once its turn comes back, so [work] must cope with being called anew.
     */
    suspend fun <T> perform(kind: Kind, owner: Any, title: String, work: suspend () -> T): T {
        while (true) {
            val slot = Slot(owner, kind, title)
            takeTurn(slot)
            try {
                return coroutineScope {
                    val task = async { work() }
                    slot.work = task
                    if (slot.isPreempted) task.cancel(SteppedAside())
                    task.await()
                }
            } catch (_: SteppedAside) {
                // Back in line.
            } finally {
                finish(slot)
            }
        }
    }

    private suspend fun takeTurn(slot: Slot) {
        if (running == null && queue.isEmpty()) {
            running = slot
            changes.value++
            return
        }
        val firstRefresh = queue.indexOfFirst { it.kind == Kind.Refresh }
        queue.add(if (slot.kind == Kind.Job && firstRefresh >= 0) firstRefresh else queue.size, slot)
        running?.takeIf { slot.kind == Kind.Job && it.kind == Kind.Refresh && !it.isPreempted }?.let {
            it.isPreempted = true
            it.work?.cancel(SteppedAside())
        }
        changes.value++
        try {
            slot.turn.await()
        } catch (cancelled: CancellationException) {
            // Given the turn and cancelled at the same moment: pass it on.
            if (!queue.remove(slot)) finish(slot)
            changes.value++
            throw cancelled
        }
    }

    private fun finish(slot: Slot) {
        if (running !== slot) return
        running = queue.removeFirstOrNull()?.also { it.turn.complete(Unit) }
        changes.value++
    }
}
