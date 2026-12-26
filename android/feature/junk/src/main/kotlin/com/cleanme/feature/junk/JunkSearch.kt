package com.cleanme.feature.junk

import com.cleanme.core.analysis.JunkCategory
import com.cleanme.core.analysis.JunkPhoto
import com.cleanme.core.analysis.JunkScanner
import com.cleanme.core.analysis.ScanProgress
import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.data.cleanup.Cleaner
import com.cleanme.core.jobs.BackgroundJob
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.jobs.HeavyWork
import com.cleanme.core.jobs.JobStatus
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.MediaItem
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.ui.scan.detail
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

data class JunkState(
    val phase: Phase = Phase.Loading,
    val progress: ScanProgress = ScanProgress(),
    /** What the scan still waits for, in the genitive. */
    val waitingBehind: String? = null,
    /** New photos are being checked behind the last findings. */
    val isRefreshing: Boolean = false,
    val photos: List<JunkPhoto> = emptyList(),
    val category: JunkCategory = JunkCategory.Blurry,
    /** Everything starts ticked: the user unticks what to keep. */
    private val unticked: Set<Long> = emptySet(),
    val isDeleting: Boolean = false,
) {
    enum class Phase { Loading, Ready }

    val isEmpty: Boolean get() = photos.isEmpty()
    val visible: List<JunkPhoto> get() = photos(category)
    val selected: List<JunkPhoto> get() = visible.filter { isSelected(it.item.id) }
    val selectedBytes: Long get() = selected.sumOf { it.item.bytes }

    /** What cleaning every category as ticked would free. */
    val totalBytes: Long get() = photos.filter { isSelected(it.item.id) }.sumOf { it.item.bytes }
    val allSelected: Boolean get() = visible.isNotEmpty() && visible.all { isSelected(it.item.id) }

    /** The next category with photos left, after the open one. */
    val next: JunkCategory? get() = JunkCategory.entries.firstOrNull { it != category && photos(it).isNotEmpty() }

    fun photos(category: JunkCategory) = photos.filter { it.category == category }
    fun isSelected(id: Long) = id !in unticked
    fun selecting(id: Long, isOn: Boolean) = copy(unticked = if (isOn) unticked - id else unticked + id)

    fun togglingAll(): JunkState {
        val ids = visible.map { it.item.id }
        return copy(unticked = if (allSelected) unticked + ids else unticked - ids.toSet())
    }

    /** Photos gone or kept; an empty category hands over to the next one with photos. */
    fun without(ids: Set<Long>, movesOn: Boolean = true): JunkState {
        val left = copy(photos = photos.filter { it.item.id !in ids })
        return if (movesOn && left.visible.isEmpty()) left.copy(category = left.next ?: category) else left
    }

    fun showing(found: List<JunkPhoto>, opensFirst: Boolean): JunkState {
        val shown = copy(photos = found)
        return if (opensFirst && shown.visible.isEmpty()) shown.copy(category = shown.next ?: category) else shown
    }
}

/**
 * The search for bad shots. One for the app: a scan keeps going after the screen is left and is there
 * on return. Main thread only.
 */
@Singleton
class JunkSearch @Inject constructor(
    private val scanner: JunkScanner,
    private val cleaner: Cleaner,
    private val heavyWork: HeavyWork,
    private val jobs: BackgroundJobs,
    private val library: MediaLibrary,
    private val strings: Strings,
    private val dispatchers: AppDispatchers,
    @param:ApplicationScope private val appScope: CoroutineScope,
) : BackgroundJob {
    private val flow = MutableStateFlow(JunkState())
    val state: StateFlow<JunkState> = flow.asStateFlow()

    private val jobStatus = MutableStateFlow<JobStatus?>(null)
    override val mode = AppMode.JunkPhotos
    override val status: StateFlow<JobStatus?> = jobStatus.asStateFlow()
    private var run: Job? = null

    init {
        appScope.launch(dispatchers.main) {
            heavyWork.revision.collect { flow.update { it.copy(waitingBehind = heavyWork.waitingBehind(this@JunkSearch)) } }
        }
        appScope.launch(dispatchers.main) { flow.collect { jobStatus.value = status(it) } }
    }

    suspend fun load() {
        if (run?.isActive == true) return
        // First visit this launch: the last findings straight away, no progress screen.
        if (flow.value.phase != JunkState.Phase.Ready) {
            scanner.restore()?.let { found -> flow.update { it.showing(found, opensFirst = true).copy(phase = JunkState.Phase.Ready) } }
        } else {
            val snapshot = library.snapshot()
            flow.update { state -> state.without(state.photos.map { it.item.id }.filter { it !in snapshot.byId }.toSet()) }
        }
        if (flow.value.phase == JunkState.Phase.Ready && scanner.isCurrent()) return
        scan()
    }

    /** A scan already in flight is joined, not restarted. */
    suspend fun scan() {
        val current = run?.takeIf { it.isActive } ?: appScope.launch(dispatchers.main) { perform() }.also { run = it }
        current.join()
    }

    private suspend fun perform() {
        val isQuiet = flow.value.phase == JunkState.Phase.Ready
        flow.update { it.copy(isRefreshing = isQuiet, progress = ScanProgress()) }
        // The progress screen's scan carries on in the snackbar if the screen is left.
        if (!isQuiet) jobs.track(this)
        try {
            val found = heavyWork.perform(if (isQuiet) HeavyWork.Kind.Refresh else HeavyWork.Kind.Job, this, strings.get(R.string.the_junk_search)) {
                scanner.scan { progress -> flow.update { it.copy(progress = progress) } }
            }
            flow.update { it.showing(found, opensFirst = !isQuiet).copy(phase = JunkState.Phase.Ready) }
        } finally {
            flow.update { it.copy(isRefreshing = false) }
        }
        jobs.finished(this)
    }

    fun change(action: JunkState.() -> JunkState) = flow.update(action)

    /** This photo stays and is never offered again. */
    fun keep(photo: JunkPhoto) {
        scanner.keep(listOf(photo.item.id))
        change { without(setOf(photo.item.id)) }
    }

    /**
     * Deletes what's ticked in the open category. What the user unticked there was looked at and
     * kept, so it doesn't come back on the next scan. Returns what went.
     */
    suspend fun deleteSelected(): List<MediaItem> {
        val state = flow.value
        val targets = state.selected.map { it.item }
        if (targets.isEmpty() || state.isDeleting) return emptyList()
        change { copy(isDeleting = true) }
        try {
            val gone = cleaner.delete(targets)
            if (gone.isNotEmpty()) {
                val kept = state.visible.filter { !state.isSelected(it.item.id) }.map { it.item.id }
                scanner.keep(kept)
                change { without((gone.map { it.id } + kept).toSet()) }
            }
            return gone
        } finally {
            change { copy(isDeleting = false) }
        }
    }

    override fun cancelJob() {
        run?.cancel()
    }

    private fun status(state: JunkState): JobStatus? = when {
        state.phase == JunkState.Phase.Loading && run?.isActive != true -> null
        state.phase == JunkState.Phase.Loading && state.waitingBehind != null ->
            JobStatus(strings.get(R.string.junk_search_is_queued), strings.get(R.string.starts_after, state.waitingBehind), 0f, isQueued = true)
        state.phase == JunkState.Phase.Loading -> JobStatus(strings.get(R.string.looking_for_junk_photos), state.progress.detail(strings), state.progress.overall)
        state.isEmpty -> JobStatus(strings.get(R.string.no_junk_found), strings.get(R.string.your_library_is_in_good_shape), null)
        else -> JobStatus(
            strings.plural(R.plurals.found_shots, state.photos.size, state.photos.size),
            strings.get(R.string.you_can_free_up_2, strings.format.bytes(state.photos.sumOf { it.item.bytes })), null,
        )
    }
}
