package com.cleanme.core.jobs

import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.model.AppMode
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.time.Duration.Companion.seconds

/** What a long job shows in the snackbar and the notification once its own screen is gone. */
data class JobStatus(
    val title: String,
    val detail: String,
    /** 0…1 while it runs, `null` once it's over. */
    val progress: Float?,
    /** The snackbar offers “×” to stop it. */
    val canCancel: Boolean = true,
    /** Still waiting for another job to end. */
    val isQueued: Boolean = false,
) {
    val isFinished: Boolean get() = progress == null
}

/** A long job (compressing, scanning the library) that keeps going after its screen is left. */
interface BackgroundJob {
    /** The mode the job belongs to: its color, and what a tap on the snackbar opens. */
    val mode: AppMode

    /** `null` when there's nothing to show. */
    val status: StateFlow<JobStatus?>

    /** The result waits on its own screen instead of going away once it's been seen. */
    val keepsResult: Boolean get() = false
    fun cancelJob()
}

/**
 * Every job that runs past its screen, and which of them are on screen right now. The app-wide
 * snackbar shows the newest one whose screen is gone, a queued one last. Main thread only.
 */
@Singleton
class BackgroundJobs @Inject constructor(@param:ApplicationScope private val scope: CoroutineScope) {
    private data class State(val jobs: List<BackgroundJob> = emptyList(), val onScreen: List<BackgroundJob> = emptyList())

    private val state = MutableStateFlow(State())

    /** The job to show in the snackbar, with its status. */
    val offScreen: Flow<Pair<BackgroundJob, JobStatus>?> = state.flatMapLatest { (jobs, onScreen) ->
        val hidden = jobs.filter { job -> onScreen.none { it === job } }
        if (hidden.isEmpty()) flowOf(null) else combine(hidden.map { it.status }) { newest(hidden, it) }
    }

    /** The newest job still working, on screen or not: for the notification that keeps the app alive. */
    val active: Flow<Pair<BackgroundJob, JobStatus>?> = state.flatMapLatest { (jobs, _) ->
        if (jobs.isEmpty()) flowOf(null) else combine(jobs.map { it.status }) { newest(jobs, it)?.takeIf { (_, status) -> !status.isFinished } }
    }

    /** The modes with a job at work, for “Searching…” on Home. */
    val busyModes: Flow<Set<AppMode>> = state.flatMapLatest { (jobs, _) ->
        if (jobs.isEmpty()) flowOf(emptySet()) else combine(jobs.map { it.status }) { statuses ->
            jobs.filterIndexed { index, _ -> statuses[index]?.isFinished == false }.mapTo(HashSet()) { it.mode }
        }
    }

    private fun newest(jobs: List<BackgroundJob>, statuses: Array<JobStatus?>): Pair<BackgroundJob, JobStatus>? {
        val shown = jobs.zip(statuses.toList()).mapNotNull { (job, status) -> status?.let { job to it } }
        // A job still in line never hides the one that's running.
        return shown.lastOrNull { !it.second.isQueued } ?: shown.lastOrNull()
    }

    fun track(job: BackgroundJob) = update { if (job in it.jobs) it else it.copy(jobs = it.jobs + job) }
    fun release(job: BackgroundJob) = update { state -> state.copy(jobs = state.jobs.filterNot { it === job }) }

    /** The job is over. Seen on its screen: gone; otherwise the snackbar says so for a while. */
    fun finished(job: BackgroundJob) {
        if (job.keepsResult || state.value.jobs.none { it === job }) return
        if (isOnScreen(job)) return release(job)
        scope.launch {
            delay(8.seconds)
            if (!isOnScreen(job)) release(job)
        }
    }

    fun appeared(job: BackgroundJob) {
        update { it.copy(onScreen = it.onScreen + job) }
        // The finished scan is on screen now: nothing left to tell.
        if (!job.keepsResult && job.status.value?.isFinished == true) release(job)
    }

    fun disappeared(job: BackgroundJob) = update { state ->
        val index = state.onScreen.indexOfFirst { it === job }
        if (index < 0) state else state.copy(onScreen = state.onScreen.filterIndexed { i, _ -> i != index })
    }

    fun cancel(job: BackgroundJob) {
        job.cancelJob()
        release(job)
    }

    private fun isOnScreen(job: BackgroundJob) = state.value.onScreen.any { it === job }

    private inline fun update(change: (State) -> State) {
        state.value = change(state.value)
    }
}
